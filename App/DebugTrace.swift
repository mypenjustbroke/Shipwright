import AppKit

/// SHIPWRIGHT_DEBUG_LOG=<file>: append document/window state to a log (for diagnosing save prompts).
@MainActor
enum DebugTrace {
    static let path = ProcessInfo.processInfo.environment["SHIPWRIGHT_DEBUG_LOG"]
    private static var timer: Timer?

    static func log(_ s: String) {
        guard let path else { return }
        let line = "\(String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))) \(s)\n"
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { FileManager.default.createFile(atPath: path, contents: line.data(using: .utf8)) }
    }

    /// SHIPWRIGHT_DEBUG_OPEN=<file>: make a blank document, then open <file> the way the New Ship screen does.
    static func runScript() {
        guard path != nil, let file = ProcessInfo.processInfo.environment["SHIPWRIGHT_DEBUG_OPEN"] else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            log("script: new document")
            NSDocumentController.shared.newDocument(nil)
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            log("script: open \(file)")
            NSDocumentController.shared.openDocument(withContentsOf: URL(fileURLWithPath: file), display: true) { _, _, e in
                MainActor.assumeIsolated { log("script: opened, error=\(e?.localizedDescription ?? "none")") }
            }
        }
    }

    private static var ghost: Timer?

    static func startPolling() {
        guard path != nil, timer == nil else { return }
        if ProcessInfo.processInfo.environment["SHIPWRIGHT_DEBUG_INVISIBLE"] != nil {
            // keep every window (and sheet / alert) transparent and click-through while testing
            ghost = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
                MainActor.assumeIsolated {
                    for w in NSApp.windows where w.alphaValue != 0 { w.alphaValue = 0; w.ignoresMouseEvents = true }
                }
            }
        }
        runScript()
        var last = ""
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated {
                let docs = NSDocumentController.shared.documents.map { d in
                    let w = d.windowControllers.first?.window
                    return "[\(d.displayName) edited=\(d.isDocumentEdited) url=\(d.fileURL?.lastPathComponent ?? "-") wins=\(d.windowControllers.count) sheet=\(w?.attachedSheet.map { String(describing: type(of: $0)) } ?? "none") vis=\(w?.isVisible ?? false) winEdited=\(w?.isDocumentEdited ?? false)]"
                }.joined(separator: " ")
                let s = "docs: \(docs) | windows: \(NSApp.windows.filter(\.isVisible).map { "\($0.title.isEmpty ? String(describing: type(of: $0)) : $0.title)" })"
                if s != last { log(s); last = s }
            }
        }
    }
}
