import Foundation

/// In-app legal documents. Bumping `version` makes everyone agree again on next launch.
enum LegalDocument: String, CaseIterable, Identifiable {
    case terms, privacy
    var id: String { rawValue }

    /// Increase when either document changes in a way users must re-accept.
    static let version = 2

    var title: String { self == .terms ? "Terms of Service" : "Privacy Policy" }

    var lastUpdated: String { "December 1, 2026" }

    var body: String {
        switch self {
        case .terms:
            return """
            Section 1. You will not abuse Shipwright.

            Section 2. You will not copy Shipwright or make any derivative works of Shipwright for profit, nor authorize anyone to do the same with any derivative works of Shipwright, unless explicitly authorized in writing by PLTFRM Software LLC, a Texas Limited Liability Company.

            Section 3. You will not use Shipwright for any illicit or illegal purposes in your jurisdiction. If you do, you indemnify and will defend the creator of Shipwright against all liability, claims, and otherwise harms.
            """
        case .privacy:
            return """
            We will not collect any data of yours. If GitHub ever collects data about who downloaded Shipwright and gives it to us for analytics, we'll keep that so we can check it out down the road to see if people like it enough to download it :). If you end up doing anything illegal with Shipwright or by any derivative version of Shipwright (we don't know how you would, but Murphy's Law), then we reserve the right to give anything necessary to assist authorities; your wrongdoing is not our fault.
            """
        }
    }
}
