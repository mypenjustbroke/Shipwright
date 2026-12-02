import SwiftUI
import AppKit

struct InstallerView: View {
    enum Phase: Equatable { case choosing, working(String), failed(String) }

    /// nil = read from disk (snapshots inject these).
    var installed: Installer.Version? = Installer.installedVersion
    var bundled: Installer.Version? = Installer.payload.flatMap { Installer.Version(app: $0) }
    @State var phase: Phase = .choosing
    @State var mode: Installer.Mode = .update
    @State var confirmFresh = false

    private var icon: NSImage {
        if let p = Installer.payload { return NSWorkspace.shared.icon(forFile: p.path) }
        return NSApp.applicationIconImage ?? NSImage()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                Image(nsImage: icon).resizable().frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Shipwright \(bundled?.short ?? "")").font(.title2.weight(.semibold))
                    Text(subtitle).foregroundStyle(.secondary)
                }
            }

            if bundled == nil {
                Label(Installer.Failure.noPayload.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if let installed {
                VStack(spacing: 8) {
                    option(.update,
                           title: updateTitle(installed),
                           detail: "Replaces the app and keeps your settings: your name, game and mods folders, Slipstream setup and hotkeys.",
                           symbol: "arrow.triangle.2.circlepath")
                    option(.fresh,
                           title: "Fresh install",
                           detail: "Replaces the app and erases Shipwright's settings, so it opens to the setup screen like the first time.",
                           symbol: "sparkles")
                }
                .disabled(isWorking)
            } else {
                Text("Shipwright will be copied to your Applications folder and open to its setup screen.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Your .ftlship files and exported mods are never touched.")
                .font(.caption).foregroundStyle(.secondary)

            switch phase {
            case .working(let s):
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(s).foregroundStyle(.secondary) }
            case .failed(let s):
                Label(s, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            case .choosing: EmptyView()
            }

            HStack {
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(primaryTitle) {
                    if installed != nil && mode == .fresh { confirmFresh = true } else { start() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(isWorking || bundled == nil)
            }
        }
        .padding(24)
        .confirmationDialog("Erase Shipwright's settings?", isPresented: $confirmFresh) {
            Button("Erase Settings and Install", role: .destructive) { start() }
        } message: {
            Text("Your name, game and mods folders, Slipstream setup, hotkeys and recent ships list will be cleared, and you'll agree to the Terms again. Ship files and mods stay where they are.")
        }
    }

    // MARK: pieces

    private var isWorking: Bool { if case .working = phase { return true } else { return false } }

    private var subtitle: String {
        guard let installed else { return "Not installed yet" }
        return "Installed: \(installed)  ·  This installer: \(bundled?.description ?? "?")"
    }

    private func updateTitle(_ installed: Installer.Version) -> String {
        guard let bundled else { return "Update" }
        if bundled > installed { return "Update to \(bundled.short)" }
        if bundled == installed { return "Reinstall \(bundled.short)" }
        return "Replace with older version \(bundled.short)"
    }

    private var primaryTitle: String {
        guard installed != nil else { return "Install" }
        return mode == .update ? "Update" : "Fresh Install"
    }

    private func option(_ m: Installer.Mode, title: String, detail: String, symbol: String) -> some View {
        let on = mode == m
        return Button { mode = m } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(on ? Color.accentColor : .secondary)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 3) {
                    Label(title, systemImage: symbol).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(on ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.2)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func start() {
        let m: Installer.Mode = installed == nil ? .fresh : mode
        phase = .working("Starting…")
        Task { @MainActor in
            do {
                try await Installer.install(m) { phase = .working($0) }
                phase = .working("Opening Shipwright…")
                Installer.launchInstalled()
                try? await Task.sleep(nanoseconds: 800_000_000)
                NSApp.terminate(nil)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }
}

extension Installer.Version: Equatable {
    static func == (a: Self, b: Self) -> Bool { a.short.compare(b.short, options: .numeric) == .orderedSame && a.build == b.build }
}

// MARK: - Snapshots (off-screen)

enum InstallerSnapshots {
    @MainActor
    static func render(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let v = { (s: String, b: Int) in Installer.Version(short: s, build: b) }
        let shots: [(String, InstallerView)] = [
            ("installer_fresh", InstallerView(installed: nil, bundled: v("1.1", 2))),
            ("installer_update", InstallerView(installed: v("1.0", 1), bundled: v("1.1", 2))),
            ("installer_update_fresh_selected", InstallerView(installed: v("1.0", 1), bundled: v("1.1", 2), mode: .fresh)),
            ("installer_working", InstallerView(installed: v("1.0", 1), bundled: v("1.1", 2), phase: .working("Copying Shipwright to Applications…"))),
            ("installer_failed", InstallerView(installed: v("1.0", 1), bundled: v("1.1", 2), phase: .failed(Installer.Failure.stillRunning.localizedDescription))),
        ]
        for (name, view) in shots {
            let host = NSHostingView(rootView: view.frame(width: 500).fixedSize(horizontal: false, vertical: true)
                .background(Color(nsColor: .windowBackgroundColor)).preferredColorScheme(.light))
            let size = host.fittingSize
            host.frame = CGRect(origin: .zero, size: size)
            let win = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: size.width, height: size.height),
                               styleMask: [.titled], backing: .buffered, defer: false)
            win.appearance = NSAppearance(named: .aqua)
            win.backgroundColor = .windowBackgroundColor
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            win.contentView = host
            win.orderBack(nil)
            spin(1.0)
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
            }
            win.orderOut(nil)
        }
    }

    @MainActor private static func spin(_ s: Double) {
        let end = Date().addingTimeInterval(s)
        while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
}
