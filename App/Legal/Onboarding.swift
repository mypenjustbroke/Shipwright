import SwiftUI
import ShipwrightCore
import AppKit

// MARK: - Legal document windows (in-app, never the web)

struct LegalDocumentView: View {
    let doc: LegalDocument
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(doc.title).font(.largeTitle.bold())
            Text("Last updated: \(doc.lastUpdated)").font(.caption).foregroundStyle(.secondary)
            Divider()
            ScrollView {
                Text(doc.body)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(24)
        .frame(minWidth: 520, minHeight: 460)
    }
}

@MainActor
enum LegalWindows {
    private static var open: [LegalDocument: NSWindow] = [:]

    static func show(_ doc: LegalDocument) {
        if let w = open[doc] { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
                         styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = doc.title
        w.contentViewController = NSHostingController(rootView: LegalDocumentView(doc: doc))
        w.isReleasedWhenClosed = false
        w.center()
        w.level = .floating          // stays above the setup window
        open[doc] = w
        w.makeKeyAndOrderFront(nil)
    }
}

// MARK: - First-launch setup

struct OnboardingView: View {
    @EnvironmentObject var app: AppModel
    var onDone: () -> Void = {}
    @State private var name = ""
    @State private var agreed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading) {
                    Text("Welcome to Shipwright").font(.title.bold())
                    Text("A ship editor for FTL: Faster Than Light").foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Your name").font(.headline)
                TextField("Name or username", text: $name)
                    .textFieldStyle(.roundedBorder)
                Label("This name is used for attribution. Ships you create are credited to you, and exported mods say “A custom ship built by \(name.isEmpty ? "[your name]" : name) with Shipwright\(Ship.appVersion.isEmpty ? "" : " " + Ship.appVersion).” If you edit someone else's ship, you're credited as its customizer. The name is saved inside each ship file you make or edit.",
                      systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Terms & privacy").font(.headline)
                HStack(spacing: 16) {
                    Button("Terms of Service") { LegalWindows.show(.terms) }.buttonStyle(.link)
                    Button("Privacy Policy") { LegalWindows.show(.privacy) }.buttonStyle(.link)
                }
                Toggle("I have read and agree to the Terms of Service and Privacy Policy", isOn: $agreed)
                    .toggleStyle(.checkbox)
            }

            HStack {
                Button("Decline") { decline() }
                Spacer()
                Button("Agree and Continue") {
                    app.acceptTerms(username: name)
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!agreed || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(28)
        .frame(width: 520)
        .onAppear { if name.isEmpty { name = app.username } }
    }

    private func decline() {
        let a = NSAlert()
        a.messageText = "You can't use Shipwright yet"
        a.informativeText = "Shipwright can't be used until you agree to the Terms of Service and Privacy Policy. You can come back and agree at any time — just reopen Shipwright."
        a.alertStyle = .warning
        a.addButton(withTitle: "Review Again")
        a.addButton(withTitle: "Quit Shipwright")
        if a.runModal() == .alertSecondButtonReturn { NSApp.terminate(nil) }
        agreed = false
    }
}

/// Shows the setup window at launch until the user has agreed.
@MainActor
final class OnboardingController {
    static let shared = OnboardingController()
    private var window: NSWindow?

    func showIfNeeded() {
        guard !AppModel.shared.hasAgreed else { return }
        // keep the document Open panel out of the way until the user has agreed
        for w in NSApp.windows where w is NSOpenPanel { (w as? NSOpenPanel)?.cancel(nil) }
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        let view = OnboardingView(onDone: { [weak self] in self?.finish() }).environmentObject(AppModel.shared)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                         styleMask: [.titled], backing: .buffered, defer: false)
        w.title = "Welcome to Shipwright"
        w.contentViewController = NSHostingController(rootView: view)
        w.isReleasedWhenClosed = false
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private func finish() {
        window?.close()
        window = nil
        // start them off with a fresh ship if nothing is open
        let hasDocs = !NSDocumentController.shared.documents.isEmpty
        if !hasDocs { NSDocumentController.shared.newDocument(nil) }
    }
}

final class ShipwrightAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["SHIPWRIGHT_SNAPSHOT"] == nil else { return }
        Task { @MainActor in
            DebugTrace.startPolling()
            OnboardingController.shared.showIfNeeded()
            // the document system may put up its Open panel a moment later — dismiss it while gated
            try? await Task.sleep(nanoseconds: 400_000_000)
            if !AppModel.shared.hasAgreed { OnboardingController.shared.showIfNeeded() }
        }
    }
}
