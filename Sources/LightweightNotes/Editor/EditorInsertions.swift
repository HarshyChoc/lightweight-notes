import AppKit
import ImageIO

extension NoteEditorController {
    @objc func addLink(_ sender: Any? = nil) {
        guard editor.isEditable, let window = editor.window, let storage = editor.textStorage else { return }
        let token = generation
        let (target, currentAddress) = linkTarget()
        let original = (storage.string as NSString).substring(with: target)
        let alert = NSAlert()
        alert.messageText = currentAddress.isEmpty ? "Add Link" : "Edit Link"
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        if !currentAddress.isEmpty { alert.addButton(withTitle: "Remove Link") }
        let fields = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 62))
        let address = NSTextField(frame: NSRect(x: 0, y: 34, width: 340, height: 24))
        address.placeholderString = "URL"
        address.setAccessibilityLabel("URL")
        address.stringValue = currentAddress
        if currentAddress.isEmpty, original.contains("://") { address.stringValue = original }
        let label = NSTextField(frame: NSRect(x: 0, y: 4, width: 340, height: 24))
        label.placeholderString = "Name (optional)"
        label.setAccessibilityLabel("Name")
        label.stringValue = original
        fields.addSubview(address)
        fields.addSubview(label)
        address.nextKeyView = label
        alert.accessoryView = fields
        alert.window.initialFirstResponder = address
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, self.generation == token, self.editor.isEditable else { return }
            if response == .alertThirdButtonReturn {
                self.editor.setSelectedRange(target)
                self.changeInline(.link) { _ in nil }
            } else if response == .alertFirstButtonReturn {
                guard let url = Self.linkURL(address.stringValue) else {
                    let warning = NSAlert()
                    warning.messageText = "Enter a valid web or email address."
                    warning.beginSheetModal(for: window)
                    return
                }
                self.insertLink(url, label: label.stringValue, replacing: target)
            }
            self.focus()
        }
    }

    static func linkURL(_ input: String) -> URL? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let address = value.contains(":") ? value : value.contains("@") ? "mailto:" + value : "https://" + value
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "mailto" { return url.path.contains("@") ? url : nil }
        guard ["http", "https"].contains(scheme), let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    func insertLink(_ url: URL, label: String, replacing target: NSRange) {
        guard editor.isEditable, let storage = editor.textStorage, NSMaxRange(target) <= storage.length else { return }
        var attributes = attributesAtSelection
        attributes.removeValue(forKey: .attachment)
        attributes.removeValue(forKey: .link)
        let text = label.isEmpty ? url.absoluteString : label
        let result: NSMutableAttributedString
        if text == (storage.string as NSString).substring(with: target) {
            result = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: target))
        } else {
            result = NSMutableAttributedString(string: text, attributes: attributes)
        }
        result.addAttribute(.link, value: url, range: NSRange(location: 0, length: result.length))
        replace(target, with: result, name: "Link")
        editor.typingAttributes = attributes
    }

    @objc func addAttachment(_ sender: Any? = nil) {
        guard editor.isEditable, let window = editor.window else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Attach"
        let token = generation
        panel.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .OK, self.generation == token, self.editor.isEditable else { return }
            do {
                try self.attach(panel.urls)
                self.focus()
            } catch {
                NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }

    func attach(_ urls: [URL]) throws {
        guard editor.isEditable, !urls.isEmpty else { return }
        let text = NSMutableAttributedString()
        let insertion = editor.selectedRange()
        for url in urls {
            guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            let wrapper = FileWrapper(regularFileWithContents: try Data(contentsOf: url))
            wrapper.preferredFilename = url.lastPathComponent
            let attachment = NSTextAttachment(fileWrapper: wrapper)
            if text.length > 0 { text.append(NSAttributedString(string: "\n", attributes: EditorStyle.body.attributes)) }
            text.append(NSAttributedString(attachment: attachment, attributes: EditorStyle.body.attributes))
        }
        replace(insertion, with: text, name: "Attach Files")
        editor.typingAttributes = EditorStyle.body.attributes
    }

    func textView(_ textView: NSTextView, doubleClickedOn cell: NSTextAttachmentCellProtocol, in cellFrame: NSRect, at charIndex: Int) {
        guard let window = textView.window, let file = cell.attachment?.fileWrapper,
              file.isRegularFile, let bytes = file.regularFileContents else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ((file.preferredFilename ?? file.filename ?? "Attachment") as NSString).lastPathComponent
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let target = panel.url else { return }
            do { try bytes.write(to: target, options: .atomic) }
            catch { NSAlert(error: error).beginSheetModal(for: window) }
        }
    }
}

extension NoteEditorController: @MainActor NSTextStorageDelegate {
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        guard editedRange.location != NSNotFound, editedRange.length > 0,
              NSMaxRange(editedRange) <= textStorage.length else { return }
        textStorage.enumerateAttribute(.attachment, in: editedRange) { value, _, _ in
            guard let attachment = value as? NSTextAttachment, !(attachment.attachmentCell is InlineImageCell),
                  let wrapper = attachment.fileWrapper, wrapper.isRegularFile,
                  let data = wrapper.regularFileContents,
                  CGImageSourceCreateWithData(data as CFData, nil) != nil, let image = NSImage(data: data),
                  image.size.width > 0, image.size.height > 0 else { return }
            // Keep full-resolution data in the file wrapper through reopen,
            // paste and resize. Assigning attachment.image would discard it.
            attachment.attachmentCell = InlineImageCell(inlineImage: image)
        }
    }
}

private final class InlineImageCell: NSTextAttachmentCell {
    private nonisolated let original: NSSize

    init(inlineImage image: NSImage) {
        original = image.size
        super.init(imageCell: image)
    }

    required init(coder: NSCoder) {
        original = coder.decodeSize(forKey: "originalSize")
        super.init(coder: coder)
    }

    override func encode(with coder: NSCoder) {
        super.encode(with: coder)
        coder.encode(original, forKey: "originalSize")
    }

    nonisolated override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                                         glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        guard original.width > 0, original.height > 0 else { return .zero }
        let factor = min(1, max(1, lineFrag.width - 4) / original.width, 480 / original.height)
        return NSRect(x: 0, y: 0, width: floor(original.width * factor), height: floor(original.height * factor))
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        image?.draw(in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
