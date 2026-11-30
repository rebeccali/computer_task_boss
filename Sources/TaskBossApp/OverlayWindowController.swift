import AppKit
import SwiftUI

/// Borderless full-screen window that fills the display while remaining click-past-able and Esc-dismissible.
final class OverlayWindow: NSWindow {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onEscapePressed?()
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
final class OverlayWindowController {
    private var window: OverlayWindow?
    private var resignObserver: NSObjectProtocol?

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    func show<Content: View>(content: Content, onDismiss: @escaping () -> Void) {
        close()

        let targetScreen = screenForCursor() ?? NSScreen.main ?? NSScreen.screens.first
        let frame = targetScreen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let overlay = OverlayWindow(
            contentRect: frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        overlay.setFrame(frame, display: true)
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.level = .floating
        overlay.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        overlay.isReleasedWhenClosed = false
        overlay.onEscapePressed = onDismiss

        let hosting = NSHostingView(rootView: content)
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        overlay.contentView = hosting

        self.window = overlay

        // Click-past-able: if the user switches to another app (Cmd+Tab, clicking another monitor, Dock, etc.),
        // step aside gracefully rather than blocking them.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.close()
            }
        }

        NSApp.activate(ignoringOtherApps: true)
        overlay.makeKeyAndOrderFront(nil)
    }

    func close() {
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        window?.orderOut(nil)
        window = nil
    }

    private func screenForCursor() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
    }
}
