#ifndef CHIAKI_SHIM_H
#define CHIAKI_SHIM_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// Trả về false nếu chưa giải mã được frame: libchiaki sẽ yêu cầu keyframe mới
typedef bool (*ChiakiShimVideoCallback)(const uint8_t *buf, size_t buf_size, void *user);
typedef void (*ChiakiShimAudioCallback)(const int16_t *buf, size_t samples_count, void *user);
typedef void (*ChiakiShimEventCallback)(int event_type, const char *reason, void *user);
typedef void (*ChiakiShimRumbleCallback)(uint8_t left, uint8_t right, void *user);

// Callback trả về từng máy dò được trong mạng LAN
// state: 1 = READY, 2 = STANDBY
typedef void (*ChiakiShimDiscoveryCallback)(
    const char *host_addr,
    const char *host_name,
    const char *host_id,
    int state,
    bool is_ps5,
    void *user
);

typedef struct ChiakiShimSession ChiakiShimSession;
typedef struct ChiakiShimDiscovery ChiakiShimDiscovery;

bool chiaki_shim_register(
    const char *host,
    const char *psn_account_id_base64,
    const char *pin,
    bool is_ps5,
    char *out_regist_key_hex,
    size_t out_regist_key_size,
    uint8_t *out_morning_16bytes
);

bool chiaki_shim_wakeup(
    const char *host,
    const char *regist_key_hex,
    bool is_ps5
);

// Tự động dò máy PS5/PS4 trong mạng LAN
ChiakiShimDiscovery *chiaki_shim_discovery_start(
    ChiakiShimDiscoveryCallback cb,
    void *user
);
void chiaki_shim_discovery_stop(ChiakiShimDiscovery *disc);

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
);

void chiaki_shim_session_start(ChiakiShimSession *session);
void chiaki_shim_session_stop(ChiakiShimSession *session);
void chiaki_shim_session_destroy(ChiakiShimSession *session);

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
);

#ifdef __cplusplus
}
#endif

#endif // CHIAKI_SHIM_H
