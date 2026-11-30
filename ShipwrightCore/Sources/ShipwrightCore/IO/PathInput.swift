import Foundation

/// Normalises a path the user pasted: surrounding quotes, Terminal-style "\ " escapes, ~, file:// URLs, trailing slash.
public enum PathInput {
    public static func clean(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count >= 2, (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            s = String(s.dropFirst().dropLast())
        }
        if s.hasPrefix("file://"), let u = URL(string: s) { s = u.path }
        // Terminal drag-and-drop escapes spaces and parentheses with backslashes
        s = s.replacingOccurrences(of: #"\\([ ()'&])"#, with: "$1", options: .regularExpression)
        s = (s as NSString).expandingTildeInPath
        while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
        return s
    }
}
