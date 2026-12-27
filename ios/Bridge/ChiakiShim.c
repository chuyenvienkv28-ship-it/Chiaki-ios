#include "ChiakiShim.h"
#include <chiaki/session.h>
#include <chiaki/regist.h>
#include <chiaki/discovery.h>
#include <chiaki/discoveryservice.h>
#include <chiaki/log.h>
#include <chiaki/base64.h>
#include <chiaki/opusdecoder.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <sys/socket.h>

// Mã sự kiện gửi sang Swift (ổn định, không phụ thuộc thứ tự enum ChiakiEventType của libchiaki)
#define SHIM_EVENT_CONNECTED 0
#define SHIM_EVENT_QUIT      1

struct ChiakiShimSession {
    ChiakiLog log;
    ChiakiSession session;
    ChiakiOpusDecoder opus;
    ChiakiShimVideoCallback video_cb;
    ChiakiShimAudioCallback audio_cb;
    ChiakiShimEventCallback event_cb;
    ChiakiShimRumbleCallback rumble_cb;
    void *user;
    ChiakiControllerState state;   // trạng thái tay cầm giữ lâu dài (để touchpad có id ổn định)
    int8_t touch_id;               // id touch đang giữ trong libchiaki, -1 nếu không chạm
};

struct ChiakiShimDiscovery {
    ChiakiLog log;
    ChiakiDiscoveryService service;
    struct sockaddr_storage *broadcast_addrs;
    ChiakiShimDiscoveryCallback cb;
    void *user;
};

static bool shim_video_cb(uint8_t *buf, size_t buf_size, int32_t frames_lost, bool frame_recovered, void *user) {
    (void)frames_lost;
    (void)frame_recovered;
    ChiakiShimSession *s = (ChiakiShimSession *)user;
    if (s && s->video_cb) {
        return s->video_cb(buf, buf_size, s->user);
    }
    return true;
}

// libchiaki đưa audio dạng Opus; ChiakiOpusDecoder giải mã thành PCM int16 xen kẽ.
// samples_count = số mẫu MỖI KÊNH, khớp với AudioOutput.enqueueSamples phía Swift.
static void shim_opus_frame_cb(int16_t *buf, size_t samples_count, void *user) {
    ChiakiShimSession *s = (ChiakiShimSession *)user;
    if (s && s->audio_cb) {
        s->audio_cb(buf, samples_count, s->user);
    }
}

static void shim_opus_settings_cb(uint32_t channels, uint32_t rate, void *user) {
    (void)channels;
    (void)rate;
    (void)user;
}

static void shim_event_cb(ChiakiEvent *event, void *user) {
    ChiakiShimSession *s = (ChiakiShimSession *)user;
    if (!s || !event) return;

    switch (event->type) {
        case CHIAKI_EVENT_RUMBLE:
            if (s->rumble_cb) {
                s->rumble_cb(event->rumble.left, event->rumble.right, s->user);
            }
            break;
        case CHIAKI_EVENT_CONNECTED:
            if (s->event_cb) s->event_cb(SHIM_EVENT_CONNECTED, "", s->user);
            break;
        case CHIAKI_EVENT_QUIT: {
            const char *reason = event->quit.reason_str;
            if (!reason || !reason[0]) {
                reason = chiaki_quit_reason_string(event->quit.reason);
            }
            if (s->event_cb) s->event_cb(SHIM_EVENT_QUIT, reason ? reason : "", s->user);
            break;
        }
        default:
            break;
    }
}

// ---------------- Discovery ----------------
// Các chuỗi trong ChiakiDiscoveryHost là const char * (địa chỉ IP dạng chuỗi), chỉ hợp lệ trong lúc callback;
// phía Swift copy ngay thành String nên an toàn.
static void shim_discovery_hosts_cb(ChiakiDiscoveryHost *hosts, size_t hosts_count, void *user) {
    ChiakiShimDiscovery *d = (ChiakiShimDiscovery *)user;
    if (!d || !d->cb) return;

    for (size_t i = 0; i < hosts_count; i++) {
        ChiakiDiscoveryHost *h = &hosts[i];
        if (!h->host_addr) continue;
        int state = 0;
        if (h->state == CHIAKI_DISCOVERY_HOST_STATE_READY) state = 1;
        else if (h->state == CHIAKI_DISCOVERY_HOST_STATE_STANDBY) state = 2;

        d->cb(
            h->host_addr,
            h->host_name ? h->host_name : "PlayStation",
            h->host_id ? h->host_id : "",
            state,
            chiaki_discovery_host_is_ps5(h),
            d->user
        );
    }
}

ChiakiShimDiscovery *chiaki_shim_discovery_start(ChiakiShimDiscoveryCallback cb, void *user) {
    ChiakiShimDiscovery *d = (ChiakiShimDiscovery *)calloc(1, sizeof(ChiakiShimDiscovery));
    if (!d) return NULL;

    chiaki_log_init(&d->log, CHIAKI_LOG_ERROR | CHIAKI_LOG_WARNING, chiaki_log_cb_print, NULL);
    d->cb = cb;
    d->user = user;

    ChiakiDiscoveryServiceOptions opts;
    memset(&opts, 0, sizeof(opts));
    opts.hosts_max = 16;
    opts.host_drop_pings = 3;
    opts.ping_ms = 500;
    opts.ping_initial_ms = 500;
    opts.cb = shim_discovery_hosts_cb;
    opts.cb_user = d;

    struct sockaddr_in in_addr;
    memset(&in_addr, 0, sizeof(in_addr));
    in_addr.sin_family = AF_INET;
    in_addr.sin_addr.s_addr = htonl(INADDR_BROADCAST);
    struct sockaddr_storage addr;      // send_addr phải là sockaddr_storage*
    memset(&addr, 0, sizeof(addr));
    memcpy(&addr, &in_addr, sizeof(in_addr));
    opts.send_addr = &addr;
    opts.send_addr_size = sizeof(in_addr);
    opts.send_host = NULL;

    // Thêm địa chỉ broadcast của từng giao diện mạng (như bản Qt/Android)
    struct ifaddrs *ifs = NULL;
    if (getifaddrs(&ifs) == 0) {
        size_t n = 0;
        for (struct ifaddrs *i = ifs; i; i = i->ifa_next) {
            if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET && i->ifa_broadaddr &&
                (i->ifa_flags & (IFF_UP | IFF_RUNNING | IFF_LOOPBACK | IFF_BROADCAST)) == (IFF_UP | IFF_RUNNING | IFF_BROADCAST)) n++;
        }
        if (n > 0) {
            d->broadcast_addrs = (struct sockaddr_storage *)calloc(n, sizeof(struct sockaddr_storage));
            if (d->broadcast_addrs) {
                size_t k = 0;
                for (struct ifaddrs *i = ifs; i && k < n; i = i->ifa_next) {
                    if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET && i->ifa_broadaddr &&
                        (i->ifa_flags & (IFF_UP | IFF_RUNNING | IFF_LOOPBACK | IFF_BROADCAST)) == (IFF_UP | IFF_RUNNING | IFF_BROADCAST)) {
                        memcpy(&d->broadcast_addrs[k++], i->ifa_broadaddr, sizeof(struct sockaddr_in));
                    }
                }
                opts.broadcast_addrs = d->broadcast_addrs;
                opts.broadcast_num = k;
            }
        }
        freeifaddrs(ifs);
    }

    if (chiaki_discovery_service_init(&d->service, &opts, &d->log) != CHIAKI_ERR_SUCCESS) {
        free(d->broadcast_addrs);
        free(d);
        return NULL;
    }
    return d;
}

void chiaki_shim_discovery_stop(ChiakiShimDiscovery *disc) {
    if (!disc) return;
    chiaki_discovery_service_fini(&disc->service);
    free(disc->broadcast_addrs);
    free(disc);
}

// ---------------- Register / Wakeup ----------------
typedef struct {
    bool finished;
    bool success;
    char regist_key[CHIAKI_SESSION_AUTH_SIZE + 1];
    uint8_t morning[16];
} RegistContext;

static void shim_regist_cb(ChiakiRegistEvent *event, void *user) {
    RegistContext *ctx = (RegistContext *)user;
    if (!ctx || !event) return;
    if (event->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS && event->registered_host) {
        ctx->success = true;
        // rp_regist_key: chuỗi hex (đệm \0), không chắc kết thúc bằng NUL -> copy rồi tự thêm NUL
        memcpy(ctx->regist_key, event->registered_host->rp_regist_key, CHIAKI_SESSION_AUTH_SIZE);
        ctx->regist_key[CHIAKI_SESSION_AUTH_SIZE] = '\0';
        memcpy(ctx->morning, event->registered_host->rp_key, 16);
        ctx->finished = true;
    } else if (event->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_FAILED ||
               event->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_CANCELED) {
        ctx->success = false;
        ctx->finished = true;
    }
}

bool chiaki_shim_register(
    const char *host,
    const char *psn_account_id_base64,
    const char *pin,
    bool is_ps5,
    char *out_regist_key_hex,
    size_t out_regist_key_size,
    uint8_t *out_morning_16bytes
) {
    if (!host || !psn_account_id_base64 || !pin) return false;

    ChiakiLog log;
    chiaki_log_init(&log, CHIAKI_LOG_ALL & ~CHIAKI_LOG_VERBOSE, chiaki_log_cb_print, NULL);

    ChiakiRegistInfo info;
    memset(&info, 0, sizeof(info));
    info.target = is_ps5 ? CHIAKI_TARGET_PS5_1 : CHIAKI_TARGET_PS4_10;
    info.host = host;
    info.broadcast = false;
    info.pin = (uint32_t)strtoul(pin, NULL, 10);

    size_t account_id_len = sizeof(info.psn_account_id);
    if (chiaki_base64_decode(psn_account_id_base64, strlen(psn_account_id_base64), info.psn_account_id, &account_id_len) != CHIAKI_ERR_SUCCESS
        || account_id_len != CHIAKI_PSN_ACCOUNT_ID_SIZE) {
        return false;
    }

    RegistContext ctx;
    memset(&ctx, 0, sizeof(ctx));

    ChiakiRegist regist;
    if (chiaki_regist_start(&regist, &log, &info, shim_regist_cb, &ctx) != CHIAKI_ERR_SUCCESS) {
        return false;
    }

    // chiaki_regist_fini() tự join thread đăng ký (chặn tới khi xong) rồi giải phóng tài nguyên.
    chiaki_regist_fini(&regist);

    if (ctx.success) {
        if (out_regist_key_hex && out_regist_key_size > 0) {
            strncpy(out_regist_key_hex, ctx.regist_key, out_regist_key_size - 1);
            out_regist_key_hex[out_regist_key_size - 1] = '\0';
        }
        if (out_morning_16bytes) {
            memcpy(out_morning_16bytes, ctx.morning, 16);
        }
    }
    return ctx.success;
}

bool chiaki_shim_wakeup(
    const char *host,
    const char *regist_key_hex,
    bool is_ps5
) {
    if (!host || !regist_key_hex) return false;

    uint64_t user_credential = strtoull(regist_key_hex, NULL, 16);

    ChiakiLog log;
    chiaki_log_init(&log, CHIAKI_LOG_ALL & ~CHIAKI_LOG_VERBOSE, chiaki_log_cb_print, NULL);

    ChiakiErrorCode err = chiaki_discovery_wakeup(&log, NULL, host, user_credential, is_ps5);
    return err == CHIAKI_ERR_SUCCESS;
}

// ---------------- Session ----------------
ChiakiShimSession *chiaki_shim_session_create(
    const char *host,
    const char *regist_key_hex,
    const uint8_t *morning_16bytes,
    bool is_ps5,
    int width,
    int height,
    int fps,
    int bitrate,
    ChiakiShimVideoCallback video_cb,
    ChiakiShimAudioCallback audio_cb,
    ChiakiShimEventCallback event_cb,
    ChiakiShimRumbleCallback rumble_cb,
    void *user
) {
    if (!host || !regist_key_hex || !morning_16bytes) return NULL;

    ChiakiShimSession *s = (ChiakiShimSession *)calloc(1, sizeof(ChiakiShimSession));
    if (!s) return NULL;

    chiaki_log_init(&s->log, CHIAKI_LOG_ALL & ~CHIAKI_LOG_VERBOSE, chiaki_log_cb_print, NULL);
    s->video_cb = video_cb;
    s->audio_cb = audio_cb;
    s->event_cb = event_cb;
    s->rumble_cb = rumble_cb;
    s->user = user;
    chiaki_controller_state_set_idle(&s->state);
    s->touch_id = -1;

    ChiakiConnectInfo connect_info;
    memset(&connect_info, 0, sizeof(connect_info));
    connect_info.ps5 = is_ps5;
    // chiaki_session_init chỉ dùng host để getaddrinfo ngay lúc khởi tạo
    connect_info.host = host;
    strncpy(connect_info.regist_key, regist_key_hex, sizeof(connect_info.regist_key));
    memcpy(connect_info.morning, morning_16bytes, 16);

    connect_info.video_profile.width = (unsigned int)width;
    connect_info.video_profile.height = (unsigned int)height;
    connect_info.video_profile.max_fps = (unsigned int)fps;
    connect_info.video_profile.bitrate = (unsigned int)bitrate;
    connect_info.video_profile.codec = is_ps5 ? CHIAKI_CODEC_H265 : CHIAKI_CODEC_H264;
    connect_info.video_profile_auto_downgrade = true;
    connect_info.audio_video_disabled = CHIAKI_NONE_DISABLED;
    connect_info.packet_loss_max = 0.05;  // 0 sẽ khiến điều khiển tắc nghẽn hạ bitrate liên tục
    connect_info.enable_idr_on_fec_failure = true;

    ChiakiErrorCode err = chiaki_session_init(&s->session, &connect_info, &s->log);
    if (err != CHIAKI_ERR_SUCCESS) {
        free(s);
        return NULL;
    }

    chiaki_opus_decoder_init(&s->opus, &s->log);
    chiaki_opus_decoder_set_cb(&s->opus, shim_opus_settings_cb, shim_opus_frame_cb, s);
    ChiakiAudioSink audio_sink;
    chiaki_opus_decoder_get_sink(&s->opus, &audio_sink);
    chiaki_session_set_audio_sink(&s->session, &audio_sink);

    chiaki_session_set_video_sample_cb(&s->session, shim_video_cb, s);
    chiaki_session_set_event_cb(&s->session, shim_event_cb, s);

    return s;
}

void chiaki_shim_session_start(ChiakiShimSession *session) {
    if (!session) return;
    chiaki_session_start(&session->session);
}

void chiaki_shim_session_stop(ChiakiShimSession *session) {
    if (!session) return;
    chiaki_session_stop(&session->session);
}

void chiaki_shim_session_destroy(ChiakiShimSession *session) {
    if (!session) return;
    chiaki_session_join(&session->session);
    chiaki_session_fini(&session->session);
    chiaki_opus_decoder_fini(&session->opus);
    free(session);
}

void chiaki_shim_session_set_controller(
    ChiakiShimSession *session,
    uint32_t buttons,
    uint8_t l2,
    uint8_t r2,
    int16_t left_x,
    int16_t left_y,
    int16_t right_x,
    int16_t right_y,
    bool touch_active,
    uint16_t touch_x,
    uint16_t touch_y
) {
    if (!session) return;
    ChiakiControllerState *state = &session->state;
    state->buttons = buttons;
    if (l2 > 0) state->buttons |= CHIAKI_CONTROLLER_ANALOG_BUTTON_L2;
    if (r2 > 0) state->buttons |= CHIAKI_CONTROLLER_ANALOG_BUTTON_R2;
    state->l2_state = l2;
    state->r2_state = r2;
    state->left_x = left_x;
    state->left_y = left_y;
    state->right_x = right_x;
    state->right_y = right_y;

    // Touchpad: giữ nguyên một id touch suốt lúc ngón còn chạm (không tạo id mới mỗi lần cập nhật)
    uint16_t tx = touch_x > 1919 ? 1919 : touch_x;
    uint16_t ty = touch_y > 1079 ? 1079 : touch_y;
    if (touch_active) {
        if (session->touch_id < 0) {
            session->touch_id = chiaki_controller_state_start_touch(state, tx, ty);
        }
        if (session->touch_id >= 0) {
            chiaki_controller_state_set_touch_pos(state, (uint8_t)session->touch_id, tx, ty);
        }
    } else if (session->touch_id >= 0) {
        chiaki_controller_state_stop_touch(state, (uint8_t)session->touch_id);
        session->touch_id = -1;
    }

    chiaki_session_set_controller_state(&session->session, state);
}
