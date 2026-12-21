import SwiftUI

struct VirtualPadView: View {
    @ObservedObject var inputMixer: InputMixer

    var body: some View {
        VStack {
            // Hàng nút L1/L2 - Options/Touchpad - R1/R2
            HStack {
                HStack(spacing: 8) {
                    TriggerButton(title: "L2") { pressed in
                        inputMixer.setVirtualTrigger(isL2: true, pressed: pressed)
                    }
                    PadButton(label: "L1", mask: ChiakiButtonMask.l1, inputMixer: inputMixer, width: 52, height: 34)
                }

                Spacer()

                HStack(spacing: 10) {
                    PadButton(label: "Share", mask: ChiakiButtonMask.share, inputMixer: inputMixer, width: 54, height: 30)
                    PadButton(label: "Touchpad", mask: ChiakiButtonMask.touchpad, inputMixer: inputMixer, width: 90, height: 30)
                    PadButton(label: "Options", mask: ChiakiButtonMask.options, inputMixer: inputMixer, width: 58, height: 30)
                }

                Spacer()

                HStack(spacing: 8) {
                    PadButton(label: "R1", mask: ChiakiButtonMask.r1, inputMixer: inputMixer, width: 52, height: 34)
                    TriggerButton(title: "R2") { pressed in
                        inputMixer.setVirtualTrigger(isL2: false, pressed: pressed)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 52)

            Spacer()

            // Cụm D-Pad & Cần gạt trái + Cụm nút mặt & Cần gạt phải
            HStack(alignment: .bottom) {
                VStack(spacing: 14) {
                    // D-Pad
                    VStack(spacing: 4) {
                        PadButton(symbol: "arrowtriangle.up.fill", mask: ChiakiButtonMask.dpadUp, inputMixer: inputMixer, width: 42, height: 42)
                        HStack(spacing: 34) {
                            PadButton(symbol: "arrowtriangle.left.fill", mask: ChiakiButtonMask.dpadLeft, inputMixer: inputMixer, width: 42, height: 42)
                            PadButton(symbol: "arrowtriangle.right.fill", mask: ChiakiButtonMask.dpadRight, inputMixer: inputMixer, width: 42, height: 42)
                        }
                        PadButton(symbol: "arrowtriangle.down.fill", mask: ChiakiButtonMask.dpadDown, inputMixer: inputMixer, width: 42, height: 42)
                    }

                    VirtualStickView { x, y in
                        inputMixer.setVirtualStick(isLeft: true, x: x, y: y)
                    }
                }

                Spacer()

                VStack(spacing: 14) {
                    // Cụm nút Tam giác / Vuông / Tròn / X
                    VStack(spacing: 4) {
                        PadButton(symbol: "triangle", mask: ChiakiButtonMask.pyramid, inputMixer: inputMixer, width: 44, height: 44)
                        HStack(spacing: 36) {
                            PadButton(symbol: "square", mask: ChiakiButtonMask.box, inputMixer: inputMixer, width: 44, height: 44)
                            PadButton(symbol: "circle", mask: ChiakiButtonMask.moon, inputMixer: inputMixer, width: 44, height: 44)
                        }
                        PadButton(symbol: "xmark", mask: ChiakiButtonMask.cross, inputMixer: inputMixer, width: 44, height: 44)
                    }

                    VirtualStickView { x, y in
                        inputMixer.setVirtualStick(isLeft: false, x: x, y: y)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 20)
        }
    }
}

private struct PadButton: View {
    var label: String? = nil
    var symbol: String? = nil
    let mask: UInt32
    @ObservedObject var inputMixer: InputMixer
    var width: CGFloat = 44
    var height: CGFloat = 44
    @State private var isPressed = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: width == height ? width / 2 : 10)
                .fill(isPressed ? Color.blue.opacity(0.6) : Color.white.opacity(0.16))
                .overlay(
                    RoundedRectangle(cornerRadius: width == height ? width / 2 : 10)
                        .stroke(Color.white.opacity(0.3), lineWidth: 1)
                )

            if let symbol = symbol {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
            } else if let label = label {
                Text(label)
                    .font(.caption.bold())
                    .foregroundColor(.white)
            }
        }
        .frame(width: width, height: height)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPressed {
                        isPressed = true
                        inputMixer.setVirtualButton(mask, pressed: true)
                    }
                }
                .onEnded { _ in
                    isPressed = false
                    inputMixer.setVirtualButton(mask, pressed: false)
                }
        )
    }
}

private struct TriggerButton: View {
    let title: String
    let onChange: (Bool) -> Void
    @State private var isPressed = false

    var body: some View {
        Text(title)
            .font(.caption.bold())
            .foregroundColor(.white)
            .frame(width: 52, height: 34)
            .background(isPressed ? Color.blue.opacity(0.6) : Color.white.opacity(0.16))
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.3), lineWidth: 1))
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

private struct VirtualStickView: View {
    let onMove: (Float, Float) -> Void
    @State private var dragOffset: CGSize = .zero
    private let maxRadius: CGFloat = 34

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 88, height: 88)
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))

            Circle()
                .fill(Color.white.opacity(0.45))
                .frame(width: 38, height: 38)
                .offset(dragOffset)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let dist = hypot(dx, dy)
                    if dist > maxRadius {
                        let scale = maxRadius / dist
                        dragOffset = CGSize(width: dx * scale, height: dy * scale)
                    } else {
                        dragOffset = value.translation
                    }
                    onMove(Float(dragOffset.width / maxRadius), Float(dragOffset.height / maxRadius))
                }
                .onEnded { _ in
                    dragOffset = .zero
                    onMove(0, 0)
                }
        )
    }
}
