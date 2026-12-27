import Foundation
import GameController
import Combine
import UIKit

struct ChiakiButtonMask {
    static let cross: UInt32     = 1 << 0
    static let moon: UInt32      = 1 << 1
    static let box: UInt32       = 1 << 2
    static let pyramid: UInt32   = 1 << 3
    static let dpadLeft: UInt32  = 1 << 4
    static let dpadRight: UInt32 = 1 << 5
    static let dpadUp: UInt32    = 1 << 6
    static let dpadDown: UInt32  = 1 << 7
    static let l1: UInt32        = 1 << 8
    static let r1: UInt32        = 1 << 9
    static let l3: UInt32        = 1 << 10
    static let r3: UInt32        = 1 << 11
    static let options: UInt32   = 1 << 12
    static let share: UInt32     = 1 << 13
    static let touchpad: UInt32  = 1 << 14
    static let ps: UInt32        = 1 << 15
}

@MainActor
// Không dùng @Published: các giá trị này đổi hàng chục lần mỗi giây khi chơi, nếu phát tín hiệu thì
// SwiftUI dựng lại giao diện liên tục trên luồng chính và làm khựng cả hình ảnh. Không có view nào đọc chúng để vẽ.
final class InputMixer: ObservableObject {
    var virtualButtons: UInt32 = 0
    var virtualL2: UInt8 = 0
    var virtualR2: UInt8 = 0
    var virtualLeftX: Int16 = 0
    var virtualLeftY: Int16 = 0
    var virtualRightX: Int16 = 0
    var virtualRightY: Int16 = 0
    var touchActive: Bool = false
    var touchX: UInt16 = 0
    var touchY: UInt16 = 0

    weak var sessionManager: StreamSessionManager?
    var buttonHapticEnabled: Bool = true
    var swapCrossMoon: Bool = false

    init() {
        setupHardwareControllerObservers()
    }

    func setVirtualButton(_ mask: UInt32, pressed: Bool) {
        if pressed {
            virtualButtons |= mask
            if buttonHapticEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        } else {
            virtualButtons &= ~mask
        }
        sendCombinedState()
    }

    func setVirtualTrigger(isL2: Bool, pressed: Bool) {
        if pressed && buttonHapticEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        if isL2 {
            virtualL2 = pressed ? 255 : 0
        } else {
            virtualR2 = pressed ? 255 : 0
        }
        sendCombinedState()
    }

    func setVirtualStick(isLeft: Bool, x: Float, y: Float) {
        let clampedX = max(-1.0, min(1.0, x))
        let clampedY = max(-1.0, min(1.0, y))
        let ix = Int16(clampedX * Float(Int16.max))
        let iy = Int16(clampedY * Float(Int16.max))
        if isLeft {
            virtualLeftX = ix
            virtualLeftY = iy
        } else {
            virtualRightX = ix
            virtualRightY = iy
        }
        sendCombinedState()
    }

    // Tọa độ Touchpad chuẩn PS4/PS5: 1920 x 940
    func setTouchpadPoint(active: Bool, normalizedX: CGFloat, normalizedY: CGFloat, clicked: Bool = false) {
        touchActive = active
        let clampedX = max(0, min(1, normalizedX))
        let clampedY = max(0, min(1, normalizedY))
        touchX = UInt16(clampedX * 1920)
        touchY = UInt16(clampedY * 940)
        if clicked {
            virtualButtons |= ChiakiButtonMask.touchpad
        } else if !active {
            virtualButtons &= ~ChiakiButtonMask.touchpad
        }
        sendCombinedState()
    }

    private func setupHardwareControllerObservers() {
        NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.bindConnectedControllers()
        }
        bindConnectedControllers()
    }

    func bindConnectedControllers() {
        for controller in GCController.controllers() {
            controller.extendedGamepad?.valueChangedHandler = { [weak self] _, _ in
                Task { @MainActor in
                    self?.sendCombinedState()
                }
            }
        }
    }

    func sendCombinedState() {
        var buttons = virtualButtons
        var l2 = virtualL2
        var r2 = virtualR2
        var lx = virtualLeftX
        var ly = virtualLeftY
        var rx = virtualRightX
        var ry = virtualRightY

        if let gp = GCController.controllers().first?.extendedGamepad {
            let crossMask = swapCrossMoon ? ChiakiButtonMask.moon : ChiakiButtonMask.cross
            let moonMask  = swapCrossMoon ? ChiakiButtonMask.cross : ChiakiButtonMask.moon
            let boxMask   = swapCrossMoon ? ChiakiButtonMask.pyramid : ChiakiButtonMask.box
            let pyrMask   = swapCrossMoon ? ChiakiButtonMask.box : ChiakiButtonMask.pyramid

            if gp.buttonA.isPressed { buttons |= crossMask }
            if gp.buttonB.isPressed { buttons |= moonMask }
            if gp.buttonX.isPressed { buttons |= boxMask }
            if gp.buttonY.isPressed { buttons |= pyrMask }

            if gp.dpad.up.isPressed { buttons |= ChiakiButtonMask.dpadUp }
            if gp.dpad.down.isPressed { buttons |= ChiakiButtonMask.dpadDown }
            if gp.dpad.left.isPressed { buttons |= ChiakiButtonMask.dpadLeft }
            if gp.dpad.right.isPressed { buttons |= ChiakiButtonMask.dpadRight }

            if gp.leftShoulder.isPressed { buttons |= ChiakiButtonMask.l1 }
            if gp.rightShoulder.isPressed { buttons |= ChiakiButtonMask.r1 }
            if gp.leftThumbstickButton?.isPressed == true { buttons |= ChiakiButtonMask.l3 }
            if gp.rightThumbstickButton?.isPressed == true { buttons |= ChiakiButtonMask.r3 }

            if gp.buttonMenu.isPressed { buttons |= ChiakiButtonMask.options }
            if gp.buttonOptions?.isPressed == true { buttons |= ChiakiButtonMask.share }
            if gp.buttonHome?.isPressed == true { buttons |= ChiakiButtonMask.ps }

            if gp.leftTrigger.value > 0.05 { l2 = UInt8(gp.leftTrigger.value * 255.0) }
            if gp.rightTrigger.value > 0.05 { r2 = UInt8(gp.rightTrigger.value * 255.0) }

            if abs(gp.leftThumbstick.xAxis.value) > 0.05 || abs(gp.leftThumbstick.yAxis.value) > 0.05 {
                lx = Int16(gp.leftThumbstick.xAxis.value * Float(Int16.max))
                ly = Int16(-gp.leftThumbstick.yAxis.value * Float(Int16.max))
            }
            if abs(gp.rightThumbstick.xAxis.value) > 0.05 || abs(gp.rightThumbstick.yAxis.value) > 0.05 {
                rx = Int16(gp.rightThumbstick.xAxis.value * Float(Int16.max))
                ry = Int16(-gp.rightThumbstick.yAxis.value * Float(Int16.max))
            }
        }

        sessionManager?.updateController(
            buttons: buttons,
            l2: l2,
            r2: r2,
            leftX: lx,
            leftY: ly,
            rightX: rx,
            rightY: ry,
            touchActive: touchActive,
            touchX: touchX,
            touchY: touchY
        )
    }
}
