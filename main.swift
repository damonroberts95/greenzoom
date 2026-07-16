import Cocoa
import ApplicationServices

// greenzoom: makes the green traffic-light button toggle maximize instead of
// entering fullscreen.
//
//   plain click   -> window fills the screen's visible frame; clicking again
//                    restores the window's previous size (or shrinks to 65%
//                    centered if the previous size is unknown)
//   option-click  -> native fullscreen (the original plain-click behavior)
//
// How it works: a CGEvent tap inspects every left mouse down/up. If the click
// lands on an element whose AX subrole is AXFullScreenButton, the event is
// swallowed and the window is resized directly through the Accessibility API.

var tapRef: CFMachPort?

// Per-click diagnostics are opt-in so the log file stays small.
let verbose = CommandLine.arguments.contains("--verbose")

let systemWide = AXUIElementCreateSystemWide()

// MARK: - AX helpers

func elementAt(_ point: CGPoint) -> AXUIElement? {
    var element: AXUIElement?
    guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &element) == .success else {
        return nil
    }
    return element
}

func copyAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value
}

func subrole(of element: AXUIElement) -> String? {
    return copyAttribute(element, kAXSubroleAttribute) as? String
}

func windowForElement(_ element: AXUIElement) -> AXUIElement? {
    if let value = copyAttribute(element, kAXWindowAttribute),
       CFGetTypeID(value) == AXUIElementGetTypeID() {
        return (value as! AXUIElement)
    }
    var current = element
    for _ in 0..<10 {
        guard let value = copyAttribute(current, kAXParentAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let parent = value as! AXUIElement
        if (copyAttribute(parent, kAXRoleAttribute) as? String) == kAXWindowRole {
            return parent
        }
        current = parent
    }
    return nil
}

func isNativeFullscreen(_ window: AXUIElement) -> Bool {
    return (copyAttribute(window, "AXFullScreen") as? Bool) ?? false
}

func axFrame(of window: AXUIElement) -> CGRect? {
    guard let posValue = copyAttribute(window, kAXPositionAttribute),
          let sizeValue = copyAttribute(window, kAXSizeAttribute),
          CFGetTypeID(posValue) == AXValueGetTypeID(),
          CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
    var pos = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(posValue as! AXValue, .cgPoint, &pos),
          AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
    return CGRect(origin: pos, size: size)
}

func setAXFrame(_ window: AXUIElement, _ frame: CGRect) {
    var pos = frame.origin
    var size = frame.size
    if let posValue = AXValueCreate(.cgPoint, &pos) {
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posValue)
    }
    if let sizeValue = AXValueCreate(.cgSize, &size) {
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
    }
    // Some apps clamp the position while the old size is still in effect, so
    // re-apply the position after the resize.
    if let posValue = AXValueCreate(.cgPoint, &pos) {
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posValue)
    }
}

// The visible frame (excludes menu bar and Dock) of the screen containing the
// window, converted from Cocoa bottom-left-origin to AX top-left-origin coords.
func axVisibleFrame(for windowFrame: CGRect) -> CGRect? {
    guard let primary = NSScreen.screens.first else { return nil }
    let primaryHeight = primary.frame.maxY
    let centerCocoa = CGPoint(x: windowFrame.midX, y: primaryHeight - windowFrame.midY)
    let screen = NSScreen.screens.first(where: { $0.frame.contains(centerCocoa) }) ?? primary
    let vf = screen.visibleFrame
    return CGRect(x: vf.origin.x,
                  y: primaryHeight - vf.maxY,
                  width: vf.width,
                  height: vf.height)
}

// MARK: - Maximize toggle

struct SavedFrame {
    let window: AXUIElement
    let frame: CGRect
}
var savedFrames: [SavedFrame] = []

func toggleMaximize(_ window: AXUIElement) {
    guard let frame = axFrame(of: window),
          let target = axVisibleFrame(for: frame) else {
        fputs("greenzoom: toggle failed to read window frame\n", stderr)
        return
    }

    // Strict frame equality is unreliable: many apps clamp the size we set
    // (terminals round to the cell grid, some windows have max sizes). Treat
    // the window as filled when it covers nearly all of the visible frame.
    let overlap = frame.intersection(target)
    let coverage = (overlap.width * overlap.height) / (target.width * target.height)
    let isFilled = coverage > 0.88
    if verbose {
        fputs("greenzoom: toggle frame=\(frame) target=\(target) coverage=\(String(format: "%.2f", coverage)) filled=\(isFilled)\n", stderr)
    }

    if isFilled {
        if let idx = savedFrames.firstIndex(where: { CFEqual($0.window, window) }) {
            let restored = savedFrames.remove(at: idx).frame
            setAXFrame(window, restored)
        } else {
            let w = target.width * 0.65
            let h = target.height * 0.65
            setAXFrame(window, CGRect(x: target.midX - w / 2,
                                      y: target.midY - h / 2,
                                      width: w, height: h))
        }
    } else {
        savedFrames.removeAll(where: { CFEqual($0.window, window) })
        savedFrames.append(SavedFrame(window: window, frame: frame))
        if savedFrames.count > 50 { savedFrames.removeFirst() }
        setAXFrame(window, target)
    }
}

// MARK: - Event tap

enum ClickAction {
    case none
    case swallow      // plain click on green button: we handle it
    case stripOption  // option-click: deliver as plain click -> native fullscreen
}
var pending: ClickAction = .none

func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                 refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        if let tap = tapRef { CGEvent.tapEnable(tap: tap, enable: true) }

    case .leftMouseDown:
        pending = .none
        if let element = elementAt(event.location),
           subrole(of: element) == "AXFullScreenButton",
           let window = windowForElement(element),
           !isNativeFullscreen(window) {
            if event.flags.contains(.maskAlternate) {
                pending = .stripOption
                event.flags.remove(.maskAlternate)
            } else {
                pending = .swallow
                DispatchQueue.main.async { toggleMaximize(window) }
                return nil
            }
        }

    case .leftMouseUp:
        switch pending {
        case .swallow:
            pending = .none
            return nil
        case .stripOption:
            event.flags.remove(.maskAlternate)
            pending = .none
        case .none:
            break
        }

    default:
        break
    }
    return Unmanaged.passUnretained(event)
}

// MARK: - Startup

// A hung app must not delay every click while the AX hit-test waits on it.
AXUIElementSetMessagingTimeout(systemWide, 0.2)

// Only show the system permission dialog when run interactively from a
// terminal. Under launchd, KeepAlive relaunches every few seconds and a
// prompting check would spam dialogs — just log and exit instead.
let trusted: Bool
if isatty(fileno(stderr)) != 0 {
    let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    trusted = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
} else {
    trusted = AXIsProcessTrusted()
}
guard trusted else {
    fputs("greenzoom: needs Accessibility permission. Grant it in System Settings > Privacy & Security > Accessibility (toggle greenzoom off and on again after a rebuild), then it will relaunch automatically if running via launchd.\n", stderr)
    exit(1)
}

let mask: CGEventMask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                  place: .headInsertEventTap,
                                  options: .defaultTap,
                                  eventsOfInterest: mask,
                                  callback: tapCallback,
                                  userInfo: nil) else {
    fputs("greenzoom: failed to create event tap (missing Accessibility permission?).\n", stderr)
    exit(1)
}
tapRef = tap

let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)
fputs("greenzoom: active. Green button toggles maximize/restore, Option-click = fullscreen.\n", stderr)
CFRunLoopRun()
