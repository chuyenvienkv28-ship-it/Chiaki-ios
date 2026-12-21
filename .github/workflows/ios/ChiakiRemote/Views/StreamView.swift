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
                if settings.touchpadOnlyEnabled {
                    TouchpadOnlyOverlayView(inputMixer: inputMixer)
                } else {
                    VirtualPadView(inputMixer: inputMixer)
                }
            }

            VStack {
                HStack(spacing: 12) {
                    Button {
                        sessionManager.stop()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(.white.opacity(0.8))
                            .padding(8)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }

                    Button {
                        inputMixer.setVirtualButton(ChiakiButtonMask.ps, pressed: true)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                            inputMixer.setVirtualButton(ChiakiButtonMask.ps, pressed: false)
                        }
                    } label: {
                        Image(systemName: "playstation.logo")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.blue.opacity(0.75))
                            .cornerRadius(16)
                    }

                    Spacer()

                    if settings.onScreenControlsEnabled {
                        Button {
                            withAnimation { settings.touchpadOnlyEnabled.toggle() }
                        } label: {
                            Image(systemName: settings.touchpadOnlyEnabled ? "rectangle.and.hand.point.up.left.filled" : "rectangle.and.hand.point.up.left")
                                .font(.title3)
                                .foregroundColor(settings.touchpadOnlyEnabled ? .cyan : .white.opacity(0.85))
                                .padding(8)
                                .background(Color.black.opacity(0.55))
                                .clipShape(Circle())
                        }
                    }

                    Button {
                        withAnimation { settings.onScreenControlsEnabled.toggle() }
                    } label: {
                        Image(systemName: settings.onScreenControlsEnabled ? "gamecontroller.fill" : "gamecontroller")
                            .font(.title3)
                            .foregroundColor(settings.onScreenControlsEnabled ? .white : .gray)
                            .padding(8)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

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

struct TouchpadOnlyOverlayView: View {
    @ObservedObject var inputMixer: InputMixer

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let nx = value.location.x / max(1, geo.size.width)
                            let ny = value.location.y / max(1, geo.size.height)
                            inputMixer.setTouchpadPoint(active: true, normalizedX: nx, normalizedY: ny, clicked: false)
                        }
                        .onEnded { value in
                            let nx = value.location.x / max(1, geo.size.width)
                            let ny = value.location.y / max(1, geo.size.height)
                            inputMixer.setTouchpadPoint(active: false, normalizedX: nx, normalizedY: ny, clicked: false)
                        }
                )
                .onTapGesture {
                    inputMixer.setVirtualButton(ChiakiButtonMask.touchpad, pressed: true)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.touchpad, pressed: false)
                    }
                }
        }
        .ignoresSafeArea()
    }
}
