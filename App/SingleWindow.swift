import SwiftUI
import AppKit

/// Hands the hosting NSWindow to a callback once the view is in a window.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { onWindow(w) } }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Keeps one ship window open: when a new document window appears (File ▸ New or Open),
/// the previous editor windows close. Unsaved changes are autosaved by the document system,
/// so closing never loses work.
@MainActor
enum SingleDocumentWindow {
    private static var windows = NSHashTable<NSWindow>.weakObjects()

    static func adopt(_ window: NSWindow) {
        guard ProcessInfo.processInfo.environment["SHIPWRIGHT_SNAPSHOT"] == nil else { return }
        guard !windows.contains(window) else { return }
        let previous = windows.allObjects.filter { $0 !== window && $0.isVisible }
        windows.add(window)
        DebugTrace.log("adopt \(window.title); closing \(previous.map(\.title))")
        for w in previous {
            // keep the new window's frame where the old one was, so it feels like a replacement
            window.setFrame(w.frame, display: true)
            let doc = w.windowController?.document as? NSDocument
            if let doc, doc.fileURL == nil, !doc.isDocumentEdited {
                // an untitled ship with no changes: nothing to save, so close it outright — no
                // "Save document?" prompt, and it works even while the New Ship sheet is up
                // (performClose refuses to close a window that has a sheet attached)
                if let sheet = w.attachedSheet { w.endSheet(sheet) }
                doc.close()
            } else {
                w.performClose(nil)
            }
        }
    }
}
