import Foundation

/// In-app legal documents. Replace the placeholder bodies with the final text — both documents share
/// the same layout, and bumping `version` makes everyone agree again on next launch.
enum LegalDocument: String, CaseIterable, Identifiable {
    case terms, privacy
    var id: String { rawValue }

    /// Increase when either document changes in a way users must re-accept.
    static let version = 1

    var title: String { self == .terms ? "Terms of Use" : "Privacy Policy" }

    var lastUpdated: String { "Not yet published" }

    var body: String {
        switch self {
        case .terms:
            return """
            [Placeholder — the Shipwright Terms of Use will go here.]

            This window is part of the app; it does not load anything from the web.
            """
        case .privacy:
            return """
            [Placeholder — the Shipwright Privacy Policy will go here.]

            This window is part of the app; it does not load anything from the web.
            """
        }
    }
}
