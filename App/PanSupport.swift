import SwiftUI
import AppKit

/// Lets the user pan the enclosing scroll view by right-dragging (or two-finger click-dragging on a
/// trackpad) and by two-finger swiping / mouse-wheel. Place inside the ScrollView's content.
struct PanHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> PanProbeView { PanProbeView() }
    func updateNSView(_ nsView: PanProbeView, context: Context) {}
}

final class PanProbeView: NSView {
    private var monitor: Any?
    private var panning = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // never steal clicks

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .rightMouseDragged, .rightMouseUp,
                                                              .otherMouseDown, .otherMouseDragged, .otherMouseUp,
                                                              .scrollWheel]) { [weak self] e in
            self?.handle(e) ?? e
        }
    }

    deinit { if let m = monitor { NSEvent.removeMonitor(m) } }

    private var scrollView: NSScrollView? { enclosingScrollView }

    private func inside(_ e: NSEvent) -> Bool {
        guard e.window === window, let sv = scrollView else { return false }
        return sv.bounds.contains(sv.convert(e.locationInWindow, from: nil))
    }

    /// Moves the visible area by (dx, dy) in view points, clamped to the document.
    func pan(dx: CGFloat, dy: CGFloat) {
        guard let sv = scrollView, let doc = sv.documentView else { return }
        let clip = sv.contentView
        var o = clip.bounds.origin
        o.x = min(max(0, o.x + dx), max(0, doc.frame.width - clip.bounds.width))
        let maxY = max(0, doc.frame.height - clip.bounds.height)
        o.y = min(max(0, o.y + (clip.isFlipped ? dy : -dy)), maxY)
        clip.scroll(to: o)
        sv.reflectScrolledClipView(clip)
    }

    private func handle(_ e: NSEvent) -> NSEvent? {
        switch e.type {
        case .rightMouseDown, .otherMouseDown:
            guard inside(e) else { return e }
            panning = true
            NSCursor.closedHand.push()
            return nil
        case .rightMouseDragged, .otherMouseDragged:
            guard panning else { return e }
            pan(dx: -e.deltaX, dy: -e.deltaY)
            return nil
        case .rightMouseUp, .otherMouseUp:
            guard panning else { return e }
            panning = false
            NSCursor.pop()
            return nil
        case .scrollWheel:
            guard inside(e) else { return e }
            let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 10   // mouse wheels report lines
            pan(dx: -e.scrollingDeltaX * k, dy: -e.scrollingDeltaY * k)
            return nil
        default:
            return e
        }
    }
}
