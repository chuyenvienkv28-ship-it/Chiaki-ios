import SwiftUI
import UIKit

// MARK: - Kiểu dáng chung (xám mờ, trong suốt - giống Chiaki-Up)

private enum PadStyle {
    static func fill(_ pressed: Bool) -> Color {
        pressed ? Color(white: 0.85, opacity: 0.55) : Color(white: 0.35, opacity: 0.45)
    }
    static let glyph = Color.white.opacity(0.62)
    static let outline = Color.white.opacity(0.14)
}

/// Vùng cảm ứng giữ-để-nhấn: báo `true` khi chạm xuống, `false` khi nhả.
struct PressableView<Content: View>: View {
    let onChange: (Bool) -> Void
    @ViewBuilder let content: (Bool) -> Content
    @State private var isPressed = false

    var body: some View {
        content(isPressed)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed {
                            isPressed = true
                            onChange(true)
                        }
                    }
                    .onEnded { _ in
                        isPressed = false
                        onChange(false)
                    }
            )
    }
}

// MARK: - Bố cục chính

/// Tay cầm ảo bố trí như Chiaki-Up:
/// L2/L1 và R2/R1 hình thoi ở hai góc trên, D-pad bên trái, 4 nút mặt bên phải,
/// L3/R3 ở hai góc dưới, Share/Touchpad/Options là các nút dẹt phía trên.
/// Cần analog không vẽ cố định: chạm kéo ở nửa trái/phải màn hình để điều khiển (vòng tròn hiện ra khi chạm).
struct VirtualPadView: View {
    @ObservedObject var inputMixer: InputMixer

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                    FloatingSticksLayer(inputMixer: inputMixer)

                    // --- Vai trái / phải ---
                    DiamondKey(label: "L2") { inputMixer.setVirtualTrigger(isL2: true, pressed: $0) }
                        .position(x: 42, y: 40)
                    DiamondKey(label: "L1") { inputMixer.setVirtualButton(ChiakiButtonMask.l1, pressed: $0) }
                        .position(x: 134, y: 40)
                    DiamondKey(label: "R2") { inputMixer.setVirtualTrigger(isL2: false, pressed: $0) }
                        .position(x: w - 42, y: 40)
                    DiamondKey(label: "R1") { inputMixer.setVirtualButton(ChiakiButtonMask.r1, pressed: $0) }
                        .position(x: w - 134, y: 40)

                    // --- Share / Touchpad / Options ---
                    RectKey(label: "Share", width: 66, height: 26, corner: 13, fontSize: 11) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.share, pressed: $0)
                    }
                    .position(x: w * 0.30, y: 66)
                    RectKey(label: "Touchpad", width: 92, height: 26, corner: 13, fontSize: 11) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.touchpad, pressed: $0)
                    }
                    .position(x: w * 0.50, y: 66)
                    RectKey(label: "Options", width: 66, height: 26, corner: 13, fontSize: 11) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.options, pressed: $0)
                    }
                    .position(x: w * 0.70, y: 66)

                    // --- D-pad (hình chữ thập) ---
                    let dx: CGFloat = 104
                    let dy: CGFloat = h * 0.5
                    let reach: CGFloat = 52
                    RectKey(symbol: "arrowtriangle.up.fill", width: 46, height: 54, corner: 10) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.dpadUp, pressed: $0)
                    }
                    .position(x: dx, y: dy - reach)
                    RectKey(symbol: "arrowtriangle.down.fill", width: 46, height: 54, corner: 10) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.dpadDown, pressed: $0)
                    }
                    .position(x: dx, y: dy + reach)
                    RectKey(symbol: "arrowtriangle.left.fill", width: 54, height: 46, corner: 10) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.dpadLeft, pressed: $0)
                    }
                    .position(x: dx - reach, y: dy)
                    RectKey(symbol: "arrowtriangle.right.fill", width: 54, height: 46, corner: 10) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.dpadRight, pressed: $0)
                    }
                    .position(x: dx + reach, y: dy)

                    // --- Cụm 4 nút mặt ---
                    let fx = w - 124
                    let fy: CGFloat = h * 0.5
                    let gap: CGFloat = 56
                    CircleKey(symbol: "triangle", size: 56) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.pyramid, pressed: $0)
                    }
                    .position(x: fx, y: fy - gap)
                    CircleKey(symbol: "square", size: 56) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.box, pressed: $0)
                    }
                    .position(x: fx - gap, y: fy)
                    CircleKey(symbol: "circle", size: 56) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.moon, pressed: $0)
                    }
                    .position(x: fx + gap, y: fy)
                    CircleKey(symbol: "xmark", size: 56) {
                        inputMixer.setVirtualButton(ChiakiButtonMask.cross, pressed: $0)
                    }
                    .position(x: fx, y: fy + gap)

                    // --- L3 / R3 ở hai góc dưới ---
                    CornerKey(label: "L3", isLeft: true) { inputMixer.setVirtualButton(ChiakiButtonMask.l3, pressed: $0) }
                        .position(x: 0, y: h)
                    CornerKey(label: "R3", isLeft: false) { inputMixer.setVirtualButton(ChiakiButtonMask.r3, pressed: $0) }
                        .position(x: w, y: h)
            }
            .frame(width: w, height: h)
        }
    }
}

// MARK: - Các loại nút

/// Nút hình thoi bo góc (L1/L2/R1/R2).
private struct DiamondKey: View {
    let label: String
    let onChange: (Bool) -> Void

    var body: some View {
        PressableView(onChange: onChange) { pressed in
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(PadStyle.fill(pressed))
                    .frame(width: 60, height: 60)
                    .rotationEffect(.degrees(45))
                Text(label)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(PadStyle.glyph)
            }
            .frame(width: 78, height: 78)
            .contentShape(Circle())
        }
    }
}

/// Nút chữ nhật bo góc: các nhánh D-pad, Share/Touchpad/Options.
private struct RectKey: View {
    var label: String? = nil
    var symbol: String? = nil
    let width: CGFloat
    let height: CGFloat
    var corner: CGFloat = 10
    var fontSize: CGFloat = 12
    let onChange: (Bool) -> Void

    init(label: String? = nil, symbol: String? = nil, width: CGFloat, height: CGFloat,
         corner: CGFloat = 10, fontSize: CGFloat = 12, onChange: @escaping (Bool) -> Void) {
        self.label = label
        self.symbol = symbol
        self.width = width
        self.height = height
        self.corner = corner
        self.fontSize = fontSize
        self.onChange = onChange
    }

    var body: some View {
        PressableView(onChange: onChange) { pressed in
            ZStack {
                RoundedRectangle(cornerRadius: corner)
                    .fill(PadStyle.fill(pressed))
                RoundedRectangle(cornerRadius: corner)
                    .stroke(PadStyle.outline, lineWidth: 1)
                if let symbol = symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(PadStyle.glyph.opacity(0.7))
                } else if let label = label {
                    Text(label)
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundColor(PadStyle.glyph)
                }
            }
            .frame(width: width, height: height)
            .contentShape(RoundedRectangle(cornerRadius: corner))
        }
    }
}

/// Nút tròn với biểu tượng (4 nút mặt).
private struct CircleKey: View {
    let symbol: String
    let size: CGFloat
    let onChange: (Bool) -> Void

    var body: some View {
        PressableView(onChange: onChange) { pressed in
            ZStack {
                Circle().fill(PadStyle.fill(pressed))
                Circle().stroke(PadStyle.outline, lineWidth: 1)
                Image(systemName: symbol)
                    .font(.system(size: size * 0.42, weight: .regular))
                    .foregroundColor(PadStyle.glyph)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
    }
}

/// Nút L3/R3: hình tròn lớn đặt tâm đúng góc dưới nên chỉ lộ một phần tư.
private struct CornerKey: View {
    let label: String
    let isLeft: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        PressableView(onChange: onChange) { pressed in
            ZStack {
                Circle().fill(PadStyle.fill(pressed))
                Text(label)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(PadStyle.glyph)
                    .offset(x: isLeft ? 36 : -36, y: -36)
            }
            .frame(width: 130, height: 130)
            .contentShape(Circle())
        }
    }
}

// MARK: - Cần analog nổi (chạm kéo ở nửa màn hình)

private struct FloatingSticksLayer: View {
    @ObservedObject var inputMixer: InputMixer

    var body: some View {
        HStack(spacing: 0) {
            StickZone(isLeft: true, inputMixer: inputMixer)
            StickZone(isLeft: false, inputMixer: inputMixer)
        }
    }
}

private struct StickZone: View {
    let isLeft: Bool
    @ObservedObject var inputMixer: InputMixer
    @State private var origin: CGPoint? = nil
    @State private var offset: CGSize = .zero
    private let radius: CGFloat = 60

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
            if let o = origin {
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: 2)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(o)
                Circle()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 46, height: 46)
                    .position(x: o.x + offset.width, y: o.y + offset.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if origin == nil { origin = value.startLocation }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let dist = hypot(dx, dy)
                    let scale: CGFloat = dist > radius ? radius / dist : 1
                    offset = CGSize(width: dx * scale, height: dy * scale)
                    inputMixer.setVirtualStick(isLeft: isLeft,
                                               x: Float(offset.width / radius),
                                               y: Float(offset.height / radius))
                }
                .onEnded { _ in
                    origin = nil
                    offset = .zero
                    inputMixer.setVirtualStick(isLeft: isLeft, x: 0, y: 0)
                }
        )
    }
}


// MARK: - Touchpad toàn màn hình (giống touchpad của DualSense)

/// Vùng touchpad nằm đúng trong khung hình game đang stream (tỉ lệ `aspect`, căn giữa), không rộng hơn:
/// - Vuốt/chạm giữ: gửi vị trí ngón tay lên touchpad của PS (như vuốt trên touchpad DS5).
/// - Chạm nhanh (không di chuyển): gửi thêm một lần nhấn nút Touchpad (click), như bấm vào touchpad DS5.
/// Ẩn hoàn toàn khi không chạm; chỉ hiện viền mờ và chấm theo ngón tay khi đang chạm.
struct TouchpadSurface: View {
    @ObservedObject var inputMixer: InputMixer
    var aspect: CGFloat = 16.0 / 9.0
    @State private var touchPoint: CGPoint? = nil
    @State private var startTime: Date? = nil
    @State private var startPoint: CGPoint = .zero
    @State private var moved = false
    @State private var generation = 0

    var body: some View {
        GeometryReader { geo in
            // Khung hình video: vừa khít (aspect-fit) trong màn hình, căn giữa
            let containerAspect = geo.size.width / max(1, geo.size.height)
            let vw: CGFloat = containerAspect > aspect ? geo.size.height * aspect : geo.size.width
            let vh: CGFloat = containerAspect > aspect ? geo.size.height : geo.size.width / aspect

            ZStack {
                Color.white.opacity(0.001)
                if let p = touchPoint {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    Circle()
                        .fill(Color.white.opacity(0.25))
                        .frame(width: 54, height: 54)
                        .position(p)
                }
            }
            .frame(width: vw, height: vh)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let p = value.location
                        if startTime == nil {
                            startTime = Date()
                            startPoint = value.startLocation
                            moved = false
                            generation += 1
                        }
                        if hypot(p.x - startPoint.x, p.y - startPoint.y) > 12 { moved = true }
                        touchPoint = p
                        inputMixer.setTouchpadPoint(
                            active: true,
                            normalizedX: p.x / max(1, vw),
                            normalizedY: p.y / max(1, vh)
                        )
                    }
                    .onEnded { value in
                        let nx = value.location.x / max(1, vw)
                        let ny = value.location.y / max(1, vh)
                        let elapsed = Date().timeIntervalSince(startTime ?? Date())
                        let isTap = !moved && elapsed < 0.35
                        startTime = nil
                        touchPoint = nil

                        if isTap {
                            // Click touchpad khi ngón vẫn đang chạm, rồi nhả sau một nhịp ngắn
                            inputMixer.setTouchpadPoint(active: true, normalizedX: nx, normalizedY: ny, clicked: true)
                            if inputMixer.buttonHapticEnabled {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            let g = generation
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                                // Bỏ qua nếu đã có lần chạm mới trong lúc chờ
                                if g == generation {
                                    inputMixer.setTouchpadPoint(active: false, normalizedX: nx, normalizedY: ny)
                                }
                            }
                        } else {
                            inputMixer.setTouchpadPoint(active: false, normalizedX: nx, normalizedY: ny)
                        }
                    }
            )
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}
