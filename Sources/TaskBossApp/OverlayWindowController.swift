import AppKit
import SwiftUI

enum OverlayMode: Equatable {
    case taskPrompt
    case timeUp
}

/// Borderless full-screen window that fills a display while remaining click-past-able and Esc-dismissible.
final class OverlayWindow: NSWindow {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // Tiling window managers such as AeroSpace tile every window whose accessibility
    // subrole is AXStandardWindow. Reporting this overlay as a floating window keeps
    // them from tiling it (which squeezed the user's other windows) or adding it to a workspace.
    override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        .floatingWindow
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && event.keyCode == 53 { // Escape — intercept even when a TextField has focus
            onEscapePressed?()
            return
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

/// Lightweight frosted click-past-able backdrop displayed on secondary monitors.
private struct SecondaryBackdropView: View {
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .fullScreenUI, blendingMode: .behindWindow)
                .ignoresSafeArea()
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    onDismiss()
                }
        }
    }
}

/// Manages full-screen overlay windows across all connected displays and adapts to live display changes.
@MainActor
final class OverlayWindowController {
    private var primaryWindow: OverlayWindow?
    private var secondaryWindows: [OverlayWindow] = []
    private var resignObserver: NSObjectProtocol?
    private var screenChangeObserver: NSObjectProtocol?
    private var shownAt: Date?
    private var currentContentBuilder: (() -> AnyView)?
    private var currentDismissHandler: (() -> Void)?
    private var currentCloseOnResignActive: Bool = true
    /// App that was frontmost before the overlay took focus; focus goes back to it on close.
    private var previousFrontmostApp: NSRunningApplication?

    private(set) var activeMode: OverlayMode?

    var isVisible: Bool {
        primaryWindow?.isVisible ?? false
    }

    func show<Content: View>(
        mode: OverlayMode,
        closeOnResignActive: Bool,
        content: @escaping () -> Content,
        onDismiss: @escaping () -> Void
    ) {
        close()

        self.activeMode = mode
        self.currentCloseOnResignActive = closeOnResignActive
        self.currentContentBuilder = { AnyView(content()) }
        self.currentDismissHandler = onDismiss
        self.shownAt = Date()
        let frontmost = NSWorkspace.shared.frontmostApplication
        self.previousFrontmostApp = frontmost == NSRunningApplication.current ? nil : frontmost

        presentWindowsAcrossScreens()

        if closeOnResignActive {
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // Grace period prevents spurious dismissal while macOS finishes activating the overlay
                    if let shownAt = self.shownAt, Date().timeIntervalSince(shownAt) < 0.6 {
                        return
                    }
                    self.close()
                }
            }
        }

        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible else { return }
                self.rebuiltWindowsForScreenChange()
            }
        }
    }

    func close() {
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        if let screenChangeObserver {
            NotificationCenter.default.removeObserver(screenChangeObserver)
            self.screenChangeObserver = nil
        }
        let wasVisible = primaryWindow != nil
        tearDownWindows()
        activeMode = nil
        currentContentBuilder = nil
        currentDismissHandler = nil
        shownAt = nil

        // Hand focus back to the app the user was in, so window managers (AeroSpace)
        // keep focus on the right window and workspace instead of an empty Task Boss.
        let previous = previousFrontmostApp
        previousFrontmostApp = nil
        if wasVisible, let previous, !previous.isTerminated, NSApp.isActive {
            previous.activate(options: [])
        }
    }

    /// Closes (not just hides) every overlay window. Hidden-but-alive windows stay in the
    /// accessibility tree, and AeroSpace keeps a blank tile for them.
    private func tearDownWindows() {
        for win in [primaryWindow].compactMap({ $0 }) + secondaryWindows {
            win.onEscapePressed = nil
            win.orderOut(nil)
            win.close()
        }
        primaryWindow = nil
        secondaryWindows.removeAll()
    }

    private func rebuiltWindowsForScreenChange() {
        tearDownWindows()
        presentWindowsAcrossScreens()
    }

    private func presentWindowsAcrossScreens() {
        guard let contentBuilder = currentContentBuilder,
              let onDismiss = currentDismissHandler
        else { return }

        let screens = NSScreen.screens
        let primaryScreen = screenForCursor(in: screens) ?? NSScreen.main ?? screens.first
        let primaryFrame = primaryScreen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        // Cover secondary displays with matching click-past-able frosted backdrops
        for screen in screens where screen != primaryScreen {
            let backdropWindow = makeOverlayWindow(frame: screen.frame, onDismiss: onDismiss)
            let hosting = NSHostingView(rootView: SecondaryBackdropView(onDismiss: onDismiss))
            hosting.frame = NSRect(origin: .zero, size: screen.frame.size)
            hosting.autoresizingMask = [.width, .height]
            backdropWindow.contentView = hosting
            backdropWindow.orderFrontRegardless()
            secondaryWindows.append(backdropWindow)
        }

        // Present interactive card on primary active display
        let mainOverlay = makeOverlayWindow(frame: primaryFrame, onDismiss: onDismiss)
        let hosting = NSHostingView(rootView: contentBuilder())
        hosting.frame = NSRect(origin: .zero, size: primaryFrame.size)
        hosting.autoresizingMask = [.width, .height]
        mainOverlay.contentView = hosting
        primaryWindow = mainOverlay

        NSApp.activate(ignoringOtherApps: true)
        mainOverlay.makeKeyAndOrderFront(nil)
    }

    private func makeOverlayWindow(frame: NSRect, onDismiss: @escaping () -> Void) -> OverlayWindow {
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
        return overlay
    }

    private func screenForCursor(in screens: [NSScreen]) -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
    }
}
