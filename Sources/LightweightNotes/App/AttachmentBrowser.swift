import AppKit

extension AppDelegate {
    @objc func attachments(_ sender: Any?) {
        let library = notes.library
        let attachments = library.notes.filter { $0.hasAttachments && !$0.isDeleted && !$0.isLocked }
        let items = NSMenu(title: "Attachments")
        if attachments.isEmpty {
            items.addItem(withTitle: "No Attachments", action: nil, keyEquivalent: "")
        }
        for note in attachments.sorted(by: { $0.modifiedAt > $1.modifiedAt }) {
            let content = library.content(for: note.id)
            content.enumerateAttribute(.attachment, in: NSRange(location: 0, length: content.length)) { value, range, _ in
                guard let file = value as? NSTextAttachment else { return }
                let name = file.fileWrapper?.preferredFilename ?? file.fileWrapper?.filename ?? "Attachment"
                let option = items.command(name + "  —  " + note.title, #selector(goToAttachment(_:)), self)
                option.representedObject = AttachmentLocation(note: note.id, range: range)
                let icon = NSImage(systemSymbolName: "paperclip", accessibilityDescription: nil)
                option.image = icon
            }
        }
        items.popUp(positioning: nil, at: NSPoint(x: 16, y: notes.view.bounds.height - 48), in: notes.view)
    }

    @objc private func goToAttachment(_ sender: NSMenuItem) {
        guard let location = sender.representedObject as? AttachmentLocation,
              let note = notes.library.notes.first(where: { $0.id == location.note }),
              !note.isLocked, !note.isDeleted else { return }
        notes.select(.folder(note.folderID))
        notes.library.selectNote(note.id)
        notes.openSelection(nil)
        let view = notes.editor.textView
        if NSMaxRange(location.range) <= view.string.utf16.count {
            view.setSelectedRange(location.range)
            view.scrollRangeToVisible(location.range)
        }
    }
}

private struct AttachmentLocation {
    let note: UUID
    let range: NSRange
}
