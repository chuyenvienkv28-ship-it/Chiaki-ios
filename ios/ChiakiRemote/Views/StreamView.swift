import SwiftUI

struct StreamView: View {
    @Environment(\.dismiss) private var dismiss
    let console: SavedConsole
    @Binding var settings: StreamSettings

    @StateObject private var videoRenderer = VideoRenderer()
    @StateObject private var sessionManager: StreamSessionManager
    @StateObject private var inputMixer = InputMixer()

    init(console: SavedConsole, settings: Binding<StreamSettings>) {
        self.console = console
        self._settings = settings
        let renderer = VideoRenderer()
        let audio = AudioOutput()
        _videoRenderer = StateObject(wrappedValue: renderer)
        _sessionManager = StateObject(wrappedValue: StreamSessionManager(videoRenderer: renderer, audioOutput: audio))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoLayerView(layer: videoRenderer.displayLayer)
                .ignoresSafeArea()

            if settings.onScreenControlsEnabled {
                VirtualPadView(inputMixer: inputMixer, touchpadOnly: settings.touchpadOnlyEnabled)
            }

            // Nút PS: mờ, giữ-để-nhấn, có thể tắt (nút mắt ở thanh trên hoặc trong Cài đặt)
            if settings.psButtonVisible {
                VStack {
                    Spacer()
                    PressableView(onChange: { pressed in
                        inputMixer.setVirtualButton(ChiakiButtonMask.ps, pressed: pressed)
                    }) { pressed in
                        Image(systemName: "playstation.logo")
                            .font(.system(size: 20))
                            .foregroundColor(.white.opacity(pressed ? 0.9 : 0.6))
                            .frame(width: 48, height: 48)
                            .background(Color(white: pressed ? 0.8 : 0.35, opacity: pressed ? 0.55 : 0.4))
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }
                    .padding(.bottom, 12)
                }
            }

            // Thanh điều khiển nhỏ ở giữa phía trên
            VStack {
                HStack(spacing: 14) {
                    TopBarButton(symbol: "xmark", active: true) {
                        sessionManager.stop()
                        dismiss()
                    }
                    TopBarButton(symbol: settings.psButtonVisible ? "eye" : "eye.slash", active: settings.psButtonVisible) {
                        withAnimation { settings.psButtonVisible.toggle() }
                    }
                    if settings.onScreenControlsEnabled {
                        TopBarButton(symbol: "hand.tap", active: settings.touchpadOnlyEnabled) {
                            withAnimation { settings.touchpadOnlyEnabled.toggle() }
                        }
                    }
                    TopBarButton(symbol: settings.onScreenControlsEnabled ? "gamecontroller.fill" : "gamecontroller",
                                 active: settings.onScreenControlsEnabled) {
                        withAnimation { settings.onScreenControlsEnabled.toggle() }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.35))
                .clipShape(Capsule())
                .padding(.top, 8)

                Spacer()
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
        .statusBarHidden(true)
        .onAppear {
            inputMixer.sessionManager = sessionManager
            inputMixer.buttonHapticEnabled = settings.buttonHapticEnabled
            inputMixer.swapCrossMoon = settings.swapCrossMoon
            sessionManager.start(console: console, settings: settings)
        }
        .onDisappear {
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
