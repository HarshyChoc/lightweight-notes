import AppKit

@MainActor
enum NoteImport {
    static func read(_ url: URL) throws -> NSAttributedString {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        switch url.pathExtension.lowercased() {
        case "md", "markdown", "mdown", "mkd":
            return try NoteMarkdown.decode(String(contentsOf: url, encoding: .utf8))
        case "html", "htm":
            // Parse as a document tree instead of rendering it with WebKit.
            // No images, style sheets, scripts or external entities are loaded.
            let html = try XMLDocument(data: Data(contentsOf: url),
                                       options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever])
            guard let root = html.rootElement() else { throw CocoaError(.fileReadCorruptFile) }
            var text = ""
            func collect(_ node: XMLNode) {
                let name = node.name?.lowercased() ?? ""
                if ["head", "script", "style", "noscript", "iframe", "object"].contains(name) { return }
                if node.kind == .text { text += node.stringValue ?? ""; return }
                for child in node.children ?? [] { collect(child) }
                if name == "br" || (["h1", "h2", "h3", "li", "p", "div", "tr"].contains(name) && !text.hasSuffix("\n")) {
                    text += "\n"
                }
            }
            collect(root)
            return NSAttributedString(string: text.trimmingCharacters(in: .whitespacesAndNewlines), attributes: EditorStyle.body.attributes)
        case "rtf", "rtfd":
            let type: NSAttributedString.DocumentType = url.pathExtension.lowercased() == "rtf" ? .rtf : .rtfd
            return try NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil)
        default:
            return NSAttributedString(string: try String(contentsOf: url, encoding: .utf8), attributes: EditorStyle.body.attributes)
        }
    }
}
