import SwiftUI
import AppKit

/// Shipwright ▸ About Shipwright: replaces the stock About panel.
struct AboutView: View {
    static let repoURL = URL(string: "https://github.com/mypenjustbroke/Shipwright")!

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let v = info["CFBundleShortVersionString"] as? String ?? "—"
        let b = info["CFBundleVersion"] as? String
        return b.map { "Version \(v) (\($0))" } ?? "Version \(v)"
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 104, height: 104)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                .padding(.top, 34)

            Text("Shipwright")
                .font(.system(size: 26, weight: .semibold))
                .padding(.top, 14)
            Text("Ship editor for FTL: Faster Than Light")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            Text(version)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 10)

            HStack(spacing: 10) {
                linkButton("Terms of Service") { LegalWindows.show(.terms) }
                dot
                linkButton("Privacy Policy") { LegalWindows.show(.privacy) }
                dot
                linkButton("GitHub") { NSWorkspace.shared.open(Self.repoURL) }
            }
            .font(.callout)
            .padding(.top, 22)

            Divider().padding(.top, 22)

            VStack(spacing: 6) {
                Text("© 2026 PLTFRM Software LLC. All rights reserved.")
                Text("FTL: Faster Than Light is a trademark of Subset Games. Shipwright is an independent tool and is not affiliated with or endorsed by Subset Games.")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .frame(width: 400)
    }

    private var dot: some View { Text("·").foregroundStyle(.tertiary) }

    private func linkButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.link)
            .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
    }
}

@MainActor
enum AboutWindow {
    private static var window: NSWindow?

    static func show() {
        if let w = window { w.makeKeyAndOrderFront(nil); NSApp.activate(); return }
        let host = NSHostingController(rootView: AboutView())
        host.sizingOptions = [.preferredContentSize]
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.title = "About Shipwright"
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
