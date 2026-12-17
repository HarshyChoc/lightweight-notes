import AppKit
import UniformTypeIdentifiers

extension NotesViewController {
    @objc func shareNote(_ sender: Any?) {
        guard let note = library.selectedNote, library.isReadable(note.id) else { return }
        let picker = NSSharingServicePicker(items: [library.content(for: note.id)])
        let anchor = gallery ? listPane.view : detail.view
        let box = NSRect(x: max(0, anchor.bounds.width - 110), y: anchor.bounds.height - 48, width: 1, height: 1)
        picker.show(relativeTo: box, of: anchor, preferredEdge: .minY)
    }

    @objc func printNote(_ sender: Any?) {
        guard let note = library.selectedNote, library.isReadable(note.id), let window = view.window else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        let operation = printOperation(for: note, info: info)
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    private func printOperation(for note: Note, info: NSPrintInfo) -> NSPrintOperation {
        let width = max(200, info.paperSize.width - info.leftMargin - info.rightMargin)
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        text.textStorage?.setAttributedString(library.content(for: note.id))
        text.drawsBackground = false
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.maxSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        text.sizeToFit()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        return NSPrintOperation(view: text, printInfo: info)
    }

    @objc func exportPDF(_ sender: Any?) { export(asPDF: true) }
    @objc func exportNote(_ sender: Any?) { export(asPDF: false) }

    private func export(asPDF pdf: Bool) {
        guard let note = library.selectedNote, library.isReadable(note.id), let window = view.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [pdf ? .pdf : UTType(filenameExtension: "md") ?? .plainText]
        let filename = String(note.title.prefix(115)).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = filename + (pdf ? ".pdf" : ".md")
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url, library.isReadable(note.id) else { return }
            if pdf {
                let info = NSPrintInfo.shared.copy() as! NSPrintInfo
                info.jobDisposition = .save
                info.dictionary().setObject(url, forKey: NSPrintInfo.AttributeKey.jobSavingURL as NSCopying)
                let operation = printOperation(for: note, info: info)
                operation.showsPrintPanel = false
                operation.showsProgressPanel = false
                if !operation.run() { presentProblem("Couldn’t export this note as PDF.") }
            } else {
                do { try markdown(library.content(for: note.id)).write(to: url, atomically: true, encoding: .utf8) }
                catch { presentProblem(error.localizedDescription) }
            }
        }
    }

    private func markdown(_ content: NSAttributedString) -> String {
        var result = ""
        let raw = content.string as NSString
        var offset = 0
        while offset < raw.length {
            let range = raw.paragraphRange(for: NSRange(location: offset, length: 0))
            var text = raw.substring(with: range)
            if let font = content.attribute(.font, at: offset, effectiveRange: nil) as? NSFont,
               NSFontManager.shared.traits(of: font).contains(.boldFontMask) {
                if font.pointSize >= 19 { text = "# " + text }
                else if font.pointSize >= 16 { text = "## " + text }
                else if font.pointSize >= 14 { text = "### " + text }
            }
            for (prefix, replacement) in [("• ", "- "), ("✓ ", "- [x] "), ("– ", "- "), ("│  ", "> "), ("☑ ", "- [x] "), ("☐ ", "- [ ] "), ("◯ ", "- [ ] ")] where text.hasPrefix(prefix) {
                text = replacement + text.dropFirst(prefix.count)
            }
            result += text.replacingOccurrences(of: "\u{fffc}", with: "[Attachment]")
            offset = NSMaxRange(range)
        }
        return result
    }

    @objc func importNotes(_ sender: Any?) {
        guard let window = view.window else { return }
        let panel = NSOpenPanel()
        panel.title = "Import to Notes"
        panel.prompt = "Import"
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.plainText, .rtf, .rtfd, .html, UTType(filenameExtension: "md") ?? .plainText]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK else { return }
            var failures: [String] = []
            for url in panel.urls {
                do {
                    let content: NSAttributedString
                    if ["txt", "md", "markdown"].contains(url.pathExtension.lowercased()) {
                        let string = try String(contentsOf: url, encoding: .utf8)
                        content = NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: 13)])
                    } else {
                        content = try NSAttributedString(url: url, options: [.timeout: 5], documentAttributes: nil)
                    }
                    let note = library.createNote()
                    invalidateRenderedNote()
                    library.updateContent(content, for: note.id)
                } catch { failures.append(url.lastPathComponent) }
            }
            if !failures.isEmpty { presentProblem("Couldn’t import " + failures.joined(separator: ", ")) }
        }
    }
}
