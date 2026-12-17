import AppKit
import UniformTypeIdentifiers

extension NoteEditorController {
    @objc func addLink(_ sender: Any? = nil) {
        guard editor.isEditable, let window = editor.window, let storage = editor.textStorage else { return }
        let token = generation
        var target = editor.selectedRange()
        var currentAddress = ""
        if target.location < storage.length {
            var effective = NSRange()
            if let value = storage.attribute(.link, at: target.location, effectiveRange: &effective) {
                if target.length == 0 { target = effective }
                currentAddress = (value as? URL)?.absoluteString ?? value as? String ?? ""
            }
        }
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
            fitImage(attachment)
            if text.length > 0 { text.append(NSAttributedString(string: "\n", attributes: EditorStyle.body.attributes)) }
            text.append(NSAttributedString(attachment: attachment, attributes: EditorStyle.body.attributes))
        }
        replace(insertion, with: text, name: "Attach Files")
        editor.typingAttributes = EditorStyle.body.attributes
    }

    func fitImage(_ attachment: NSTextAttachment) {
        guard let wrapper = attachment.fileWrapper, wrapper.isRegularFile,
              let name = wrapper.preferredFilename ?? wrapper.filename,
              UTType(filenameExtension: (name as NSString).pathExtension)?.conforms(to: .image) == true,
              let data = wrapper.regularFileContents, let image = NSImage(data: data),
              image.size.width > 0, image.size.height > 0 else { return }
        let width = max(editor.bounds.width - 2 * editor.textContainerInset.width - 4, 120)
        let scale = min(1, width / image.size.width, 480 / image.size.height)
        image.size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        // Changing NSTextAttachment.image directly discards its original data.
        // Size the display cell instead so export retains the full-resolution file.
        attachment.attachmentCell = NSTextAttachmentCell(imageCell: image)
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
