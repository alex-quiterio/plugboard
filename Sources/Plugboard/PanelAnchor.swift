import AppKit
import SwiftUI

/// Keeps the panel's top edge just under the menu bar.
/// SwiftUI places the window once, by its bottom-left corner, using the size it had at that moment.
/// When the content then changes height (a banner goes away, a plug is added), the top edge moves
/// instead of the bottom one, and the panel ends up floating below the menu bar.
struct PanelAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { AnchorView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class AnchorView: NSView {
        /// Where SwiftUI itself puts the panel when it opens.
        private static let gap: CGFloat = 3
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }

            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didMoveNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in self?.pin() })
            }
            pin()
        }

        private func pin() {
            guard let window, let screen = window.screen ?? NSScreen.main else { return }

            let top = screen.visibleFrame.maxY - Self.gap
            guard abs(window.frame.maxY - top) > 0.5 else { return }

            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
