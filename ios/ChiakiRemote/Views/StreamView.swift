import SwiftUI
import UIKit

struct StreamView: View {
    @Environment(\.dismiss) private var dismiss
    let console: SavedConsole
    @Binding var settings: StreamSettings

    @StateObject private var videoRenderer = VideoRenderer()
    @StateObject private var sessionManager: StreamSessionManager
    @StateObject private var inputMixer = InputMixer()

    // Thanh công cụ ẩn mặc định, vuốt từ mép trái sang phải để hiện, tự ẩn sau vài giây
    @State private var toolbarVisible = false
    @State private var hideTask: Task<Void, Never>? = nil

    init(console: SavedConsole, settings: Binding<StreamSettings>) {
        self.console = console
        self._settings = settings
        let renderer = VideoRenderer()
        let audio = AudioOutput()
        _videoRenderer = StateObject(wrappedValue: renderer)
        _sessionManager = StateObject(wrappedValue: StreamSessionManager(videoRenderer: renderer, audioOutput: audio))
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled {
                withAnimation { toolbarVisible = false }
            }
        }
    }

    private func showToolbar() {
        withAnimation { toolbarVisible = true }
        scheduleHide()
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoLayerView(layer: videoRenderer.displayLayer)
                .ignoresSafeArea()

            if settings.onScreenControlsEnabled {
                if settings.touchpadOnlyEnabled {
                    // Touchpad nằm trong khung hình game: vuốt = di chuyển trên touchpad, chạm nhanh = bấm touchpad
                    TouchpadSurface(
                        inputMixer: inputMixer,
                        aspect: CGFloat(max(1, settings.resolutionWidth)) / CGFloat(max(1, settings.resolutionHeight))
                    )
                    .ignoresSafeArea()
                } else {
                    VirtualPadView(inputMixer: inputMixer)
                }
            }

            // Nút PS: mờ, giữ-để-nhấn, có thể tắt (nút mắt ở thanh trên hoặc trong Cài đặt)
            if settings.psButtonVisible {
                VStack {
                    Spacer()
                    PressableView(onChange: { pressed in
                        inputMixer.setVirtualButton(ChiakiButtonMask.ps, pressed: pressed)
                    }) { pressed in
                        // Nút nhỏ (24pt) và rất mờ; vùng chạm 40pt để vẫn dễ bấm
                        Image(systemName: "playstation.logo")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(pressed ? 0.85 : 0.35))
                            .frame(width: 24, height: 24)
                            .background(Color(white: pressed ? 0.8 : 0.35, opacity: pressed ? 0.45 : 0.2))
                            .clipShape(Circle())
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                    }
                    .padding(.bottom, 12)
                }
            }

            // Vạch gợi ý ở mép trái (chỉ để nhìn, không chặn cảm ứng bên dưới)
            HStack(spacing: 0) {
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 4, height: 44)
                    .padding(.leading, 4)
                Spacer()
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            if toolbarVisible {
                VStack {
                    HStack(spacing: 14) {
                        TopBarButton(symbol: "xmark", active: true) {
                            sessionManager.stop()
                            dismiss()
                        }
                        TopBarButton(symbol: settings.psButtonVisible ? "eye" : "eye.slash", active: settings.psButtonVisible) {
                            withAnimation { settings.psButtonVisible.toggle() }
                            scheduleHide()
                        }
                        if settings.onScreenControlsEnabled {
                            TopBarButton(symbol: "hand.tap", active: settings.touchpadOnlyEnabled) {
                                withAnimation { settings.touchpadOnlyEnabled.toggle() }
                                scheduleHide()
                            }
                        }
                        TopBarButton(symbol: settings.onScreenControlsEnabled ? "gamecontroller.fill" : "gamecontroller",
                                     active: settings.onScreenControlsEnabled) {
                            withAnimation { settings.onScreenControlsEnabled.toggle() }
                            scheduleHide()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.55))
                    .clipShape(Capsule())
                    .padding(.top, 8)

                    Spacer()
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            if let error = sessionManager.errorMessage {
                VStack(spacing: 12) {
                    Text(error)
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    Button("Quit") {
                        sessionManager.stop()
                        dismiss()
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(Color.red)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                }
                .padding(20)
                .background(Color.black.opacity(0.85))
                .cornerRadius(14)
                .padding()
            }
        }
        // Vuốt từ sát mép trái sang phải để hiện thanh công cụ. Dùng cử chỉ song song trên toàn màn hình,
        // tọa độ toàn cục, nên hoạt động ở mọi chế độ (kể cả touchpad toàn màn hình) mà không chặn các nút.
        .simultaneousGesture(
            DragGesture(minimumDistance: 20, coordinateSpace: .global)
                .onEnded { value in
                    let horizontal = value.translation.width
                    if value.startLocation.x < 48,
                       horizontal > 60,
                       abs(value.translation.height) < horizontal {
                        showToolbar()
                    }
                }
        )
        .statusBarHidden(true)
        .onAppear {
            inputMixer.sessionManager = sessionManager
            inputMixer.buttonHapticEnabled = settings.buttonHapticEnabled
            inputMixer.swapCrossMoon = settings.swapCrossMoon
            UIApplication.shared.isIdleTimerDisabled = true   // không tắt màn hình khi đang stream
            sessionManager.start(console: console, settings: settings)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            sessionManager.stop()
        }
    }
}

/// Nút nhỏ trên thanh điều khiển phía trên.
private struct TopBarButton: View {
    let symbol: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(active ? .white.opacity(0.85) : .white.opacity(0.4))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
    }
}
