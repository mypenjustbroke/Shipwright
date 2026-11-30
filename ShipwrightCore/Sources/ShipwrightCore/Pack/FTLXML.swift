import Foundation

/// FTL's data files are "XML-ish": multiple root elements, stray `--` in comments,
/// bare ampersands, an occasional mismatched tag. This normalises them and parses
/// with Foundation's XMLDocument, falling back to its tidy mode.
public enum FTLXML {
    public static func parse(_ text: String) throws -> XMLElement {
        var s = text
        // Byte-order mark and XML declarations.
        s = s.replacingOccurrences(of: "\u{FEFF}", with: "")
        s = s.replacingOccurrences(of: #"<\?xml[^>]*\?>"#, with: "", options: .regularExpression)
        // Comments (FTL's often contain "--", which is illegal).
        s = s.replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: "", options: .regularExpression)
        // Bare ampersands.
        s = s.replacingOccurrences(of: #"&(?!(amp|lt|gt|quot|apos|#[0-9]+|#x[0-9a-fA-F]+);)"#,
                                   with: "&amp;", options: .regularExpression)
        // Namespaced Slipstream tags (mod:findName etc.) — make them parseable.
        s = s.replacingOccurrences(of: "<mod:", with: "<mod_").replacingOccurrences(of: "</mod:", with: "</mod_")
        let wrapped = "<shipwright_root>" + s + "</shipwright_root>"
        let doc: XMLDocument
        do {
            doc = try XMLDocument(xmlString: wrapped, options: [])
        } catch {
            doc = try XMLDocument(xmlString: wrapped, options: [.documentTidyXML])
        }
        guard let root = doc.rootElement() else { throw PackError.truncated }
        return root
    }
}

public extension XMLElement {
    /// All descendant elements with the given tag name, in document order.
    func descendants(named name: String) -> [XMLElement] {
        var out: [XMLElement] = []
        func walk(_ e: XMLElement) {
            for case let c as XMLElement in e.children ?? [] {
                if c.name == name { out.append(c) }
                walk(c)
            }
        }
        walk(self)
        return out
    }

    func child(_ name: String) -> XMLElement? { elements(forName: name).first }
    func attr(_ name: String) -> String? { attribute(forName: name)?.stringValue }
    func intAttr(_ name: String) -> Int? { attr(name).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } }
    func childText(_ name: String) -> String? {
        child(name)?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func childInt(_ name: String) -> Int? { childText(name).flatMap { Int($0) ?? Double($0).map { Int($0) } } }
}

public enum XMLEscape {
    public static func text(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
    public static func attr(_ s: String) -> String { text(s).replacingOccurrences(of: "\"", with: "&quot;") }
}
