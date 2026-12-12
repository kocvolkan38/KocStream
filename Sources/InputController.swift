import Foundation
import CoreGraphics
import ApplicationServices

enum TouchInputEvent {
    case tap(nx: Double, ny: Double)
    case doubleTap(nx: Double, ny: Double)
    case rightClick(nx: Double, ny: Double)
    case dragStart(nx: Double, ny: Double)
    case dragMove(nx: Double, ny: Double)
    case dragEnd(nx: Double, ny: Double)
    case scroll(nx: Double, ny: Double, dx: Double, dy: Double)
    case zoom(nx: Double, ny: Double, direction: Int)
}

final class InputController: @unchecked Sendable {
    static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    static func promptAccessibilityIfNeeded() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func handle(_ event: TouchInputEvent, on displayID: CGDirectDisplayID) -> Bool {
        guard AXIsProcessTrusted() else {
            return false
        }

        let bounds = CGDisplayBounds(displayID)
        guard bounds.width > 0, bounds.height > 0 else { return true }

        func point(_ nx: Double, _ ny: Double) -> CGPoint {
            let cx = min(max(nx, 0.0), 1.0)
            let cy = min(max(ny, 0.0), 1.0)
            return CGPoint(
                x: bounds.minX + cx * bounds.width,
                y: bounds.minY + cy * bounds.height
            )
        }

        switch event {
        case .tap(let nx, let ny):
            let pt = point(nx, ny)
            postMouse(.mouseMoved, at: pt, button: .left, clickCount: 0)
            postMouse(.leftMouseDown, at: pt, button: .left, clickCount: 1)
            postMouse(.leftMouseUp, at: pt, button: .left, clickCount: 1)

        case .doubleTap(let nx, let ny):
            let pt = point(nx, ny)
            postMouse(.mouseMoved, at: pt, button: .left, clickCount: 0)
            postMouse(.leftMouseDown, at: pt, button: .left, clickCount: 1)
            postMouse(.leftMouseUp, at: pt, button: .left, clickCount: 1)
            postMouse(.leftMouseDown, at: pt, button: .left, clickCount: 2)
            postMouse(.leftMouseUp, at: pt, button: .left, clickCount: 2)

        case .rightClick(let nx, let ny):
            let pt = point(nx, ny)
            postMouse(.mouseMoved, at: pt, button: .right, clickCount: 0)
            postMouse(.rightMouseDown, at: pt, button: .right, clickCount: 1)
            postMouse(.rightMouseUp, at: pt, button: .right, clickCount: 1)

        case .dragStart(let nx, let ny):
            let pt = point(nx, ny)
            postMouse(.mouseMoved, at: pt, button: .left, clickCount: 0)
            postMouse(.leftMouseDown, at: pt, button: .left, clickCount: 1)

        case .dragMove(let nx, let ny):
            let pt = point(nx, ny)
            postMouse(.leftMouseDragged, at: pt, button: .left, clickCount: 1)

        case .dragEnd(let nx, let ny):
            let pt = point(nx, ny)
            postMouse(.leftMouseUp, at: pt, button: .left, clickCount: 1)

        case .scroll(let nx, let ny, let dx, let dy):
            let pt = point(nx, ny)
            postMouse(.mouseMoved, at: pt, button: .left, clickCount: 0)
            let scrollY = Int32(clamping: Int(dy.rounded()))
            let scrollX = Int32(clamping: Int(dx.rounded()))
            if let scrollEvent = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: scrollY,
                wheel2: scrollX,
                wheel3: 0
            ) {
                scrollEvent.location = pt
                scrollEvent.post(tap: .cghidEventTap)
            }

        case .zoom(let nx, let ny, let direction):
            let pt = point(nx, ny)
            postMouse(.mouseMoved, at: pt, button: .left, clickCount: 0)
            // Cmd + '=' (keyCode 24) to zoom in, Cmd + '-' (keyCode 27) to zoom out
            let keyCode: CGKeyCode = direction > 0 ? 24 : 27
            if let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
               let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) {
                keyDown.flags = .maskCommand
                keyUp.flags = .maskCommand
                keyDown.post(tap: .cghidEventTap)
                keyUp.post(tap: .cghidEventTap)
            }
        }
        return true
    }

    private func postMouse(_ type: CGEventType, at point: CGPoint, button: CGMouseButton, clickCount: Int64) {
        if let ev = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button) {
            if clickCount > 0 {
                ev.setIntegerValueField(.mouseEventClickState, value: clickCount)
            }
            ev.post(tap: .cghidEventTap)
        }
    }
}
