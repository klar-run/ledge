import AppKit
import SwiftUI

/// A borderless, transparent, always-on-top panel that sits *over* the menu bar.
///
/// The window never changes size. It is a fixed transparent canvas; SwiftUI animates the
/// black island shape inside it. Resizing an NSWindow per frame stutters; animating a
/// SwiftUI shape runs on Core Animation and stays smooth.
final class IslandPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            // .nonactivatingPanel: the panel can become key (receive Esc and typing) without
            // activating the app, so the app the user is in stays frontmost.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false                 // the shadow is drawn in SwiftUI, only while open
        isFloatingPanel = true
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true         // clicks pass through until the cursor is over the island

        // Above the menu bar (mainMenu = 24) so the island can cover it.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)

        // Show on every Space, including next to full-screen apps, and stay out of Cmd-` cycling.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // AppKit normally pushes windows below the menu bar. Turn that off.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Hosting view that takes the first click, so a button works even when the panel isn't key.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSScreen {
    /// Size of the hardware camera notch, or nil on displays without one.
    var notchSize: CGSize? {
        guard safeAreaInsets.top > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else { return nil }
        return CGSize(width: frame.width - left.width - right.width, height: safeAreaInsets.top)
    }

    var menuBarHeight: CGFloat { frame.maxY - visibleFrame.maxY }

    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// The laptop's own panel (false for external displays, and absent when the lid is closed).
    var isBuiltIn: Bool { CGDisplayIsBuiltin(displayID) != 0 }
}
