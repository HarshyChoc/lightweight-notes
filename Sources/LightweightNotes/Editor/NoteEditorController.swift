import AppKit

/// A single text system for the current note. Each note switch starts a fresh
/// undo boundary, including when a note is locked or sent to Recently Deleted.
@MainActor
final class NoteEditorController: NSViewController, NSTextViewDelegate {
    var onChange: ((NSAttributedString) -> Void)?
    var linkableNotes: (() -> [Note])?
    var openLinkedNote: ((UUID) -> Void)?
    // TextKit 1 lays out native NSTextTable cells, including empty ones.
    let editor = NoteTextView(usingTextLayoutManager: false)
    var textView: NSTextView { editor }
    let scrollView = NSScrollView()
    let history = UndoManager()
    let mathHint = NSButton()
    var mathPosition: Int?
    let formattingPopover = NSPopover()
    var highlightColor: NSColor = .systemPurple
    var generation = UUID()
    private let timestamp = NSButton()
    private var createdAt: Date?
    private var modifiedAt = Date()
    private var showingCreated = false
    private var query = ""
    private var loading = false

    override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nil, bundle: nil)
    }

    convenience init() { self.init(nibName: nil, bundle: nil) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        editor.frame = NSRect(x: 0, y: 0, width: 480, height: 500)
        let container = NSView(frame: editor.bounds)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        scrollView.frame = container.bounds
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.findBarPosition = .aboveContent
        container.addSubview(scrollView)
        editor.autoresizingMask = [.width]
        editor.minSize = NSSize(width: 0, height: scrollView.contentSize.height)
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainerInset = NSSize(width: 24, height: 32)
        editor.backgroundColor = .textBackgroundColor
        editor.isRichText = true
        editor.importsGraphics = true
        editor.allowsUndo = true
        editor.usesFindBar = true
        editor.isIncrementalSearchingEnabled = true
        editor.isAutomaticLinkDetectionEnabled = true
        editor.isAutomaticDataDetectionEnabled = true
        editor.isContinuousSpellCheckingEnabled = true
        editor.isAutomaticTextReplacementEnabled = true
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.usesFontPanel = true
        editor.usesRuler = false
        editor.insertionPointColor = .systemYellow
        editor.linkTextAttributes = [.foregroundColor: NSColor.systemYellow, .underlineStyle: NSUnderlineStyle.single.rawValue]
        editor.selectedTextAttributes = [.backgroundColor: NSColor.systemYellow.withAlphaComponent(0.32)]
        editor.delegate = self
        editor.textStorage?.delegate = self
        editor.owner = self
        editor.setAccessibilityLabel("Note")
        scrollView.documentView = editor
        timestamp.frame = NSRect(x: 8, y: 6, width: max(editor.bounds.width - 16, 0), height: 18)
        timestamp.autoresizingMask = [.width]
        timestamp.isBordered = false
        timestamp.setButtonType(.momentaryChange)
        timestamp.focusRingType = .none
        timestamp.refusesFirstResponder = true
        timestamp.target = self
        timestamp.action = #selector(toggleDate)
        editor.addSubview(timestamp)
        view = container
        history.levelsOfUndo = 200
        editor.typingAttributes = EditorStyle.title.attributes
    }

    func display(_ content: NSAttributedString, modified: Date, editable: Bool = true, created: Date? = nil) {
        _ = view
        loading = true
        defer { loading = false }
        formattingPopover.close()
        dismissMathHint()
        generation = UUID()
        editor.breakUndoCoalescing()
        editor.unmarkText()
        editor.isEditable = editable
        editor.textStorage?.setAttributedString(content)
        editor.setSelectedRange(NSRange(location: content.length, length: 0))
        history.removeAllActions()
        if content.length == 0 {
            editor.typingAttributes = EditorStyle.title.attributes
        } else if content.string.hasSuffix("\n") {
            editor.typingAttributes = EditorStyle.body.attributes
        } else if content.attribute(.font, at: content.length - 1, effectiveRange: nil) == nil {
            editor.typingAttributes = EditorStyle.body.attributes
        }
        createdAt = created
        showingCreated = false
        updateDate(modified)
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        highlight(query)
    }

    func updateDate(_ date: Date) {
        modifiedAt = date
        let value = showingCreated ? createdAt ?? date : date
        let prefix = showingCreated ? "Created " : ""
        let string = prefix + DateFormatter.localizedString(from: value, dateStyle: .long, timeStyle: .short)
        timestamp.attributedTitle = NSAttributedString(string: string, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor
        ])
        timestamp.setAccessibilityLabel((showingCreated ? "" : "Last edited ") + string)
        timestamp.toolTip = showingCreated ? "Show date edited" : "Show date created"
    }

    @objc private func toggleDate() {
        guard createdAt != nil else { return }
        showingCreated.toggle()
        updateDate(modifiedAt)
    }

    func focus() {
        _ = view
        if editor.window?.firstResponder !== editor {
            editor.window?.makeFirstResponder(editor)
        }
    }

    func highlight(_ search: String) {
        let previous = query
        query = search
        guard !previous.isEmpty || !search.isEmpty, let manager = editor.layoutManager else { return }
        let string = editor.string as NSString
        var remaining = NSRange(location: 0, length: string.length)
        manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: remaining)
        guard !search.isEmpty else { return }
        while remaining.length > 0 {
            let match = string.range(of: search, options: [.caseInsensitive, .diacriticInsensitive], range: remaining)
            guard match.location != NSNotFound, match.length > 0 else { break }
            manager.addTemporaryAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.37), forCharacterRange: match)
            remaining = NSRange(location: NSMaxRange(match), length: string.length - NSMaxRange(match))
        }
    }

    func undoManager(for view: NSTextView) -> UndoManager? { history }

    func textDidChange(_ notification: Notification) {
        guard !loading, let storage = editor.textStorage else { return }
        if mathPosition != nil { dismissMathHint() }
        if storage.length == 0, !editor.hasMarkedText() {
            editor.typingAttributes = EditorStyle.title.attributes
        }
        updateDate(Date())
        if !query.isEmpty { highlight(query) }
        onChange?(NSAttributedString(attributedString: storage))
    }

    @objc func findInNote(_ sender: Any? = nil) {
        focus()
        let command = NSMenuItem()
        command.tag = NSTextFinder.Action.showFindInterface.rawValue
        editor.performTextFinderAction(command)
    }

    /// Use AppKit's change protocol for programmatic edits so they follow the
    /// same undo, spell-checking, accessibility and save path as keyboard input.
    func replace(_ range: NSRange, with replacement: NSAttributedString, selection: NSRange? = nil, name: String) {
        guard editor.isEditable, let storage = editor.textStorage, NSMaxRange(range) <= storage.length else { return }
        editor.breakUndoCoalescing()
        guard editor.shouldChangeText(in: range, replacementString: replacement.string) else { return }
        storage.replaceCharacters(in: range, with: replacement)
        let next = selection ?? NSRange(location: range.location + replacement.length, length: 0)
        editor.setSelectedRange(next)
        editor.didChangeText()
        editor.breakUndoCoalescing()
        history.setActionName(name)
        editor.scrollRangeToVisible(next)
    }
}

@MainActor
final class NoteTextView: NSTextView {
    weak var owner: NoteEditorController?

    override func insertNewline(_ sender: Any?) {
        if NSApp.currentEvent?.type == .keyDown, NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
            insertLineBreak(sender)
            return
        }
        if owner?.handleReturn() != true { super.insertNewline(sender) }
    }

    override func deleteBackward(_ sender: Any?) {
        if owner?.removeListPrefix() != true { super.deleteBackward(sender) }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if string as? String == " ", !hasMarkedText(),
           (replacementRange.location == NSNotFound || replacementRange == selectedRange()),
           owner?.typeListPrefix() == true { return }
        if string as? String == "=", !hasMarkedText(), selectedRange().length == 0,
           replacementRange.location == NSNotFound || replacementRange == selectedRange(),
           let owner, owner.mathMode != .off, let result = owner.calculation(), !result.equals {
            if owner.mathMode == .insert {
                super.insertText("= " + result.answer, replacementRange: replacementRange)
            } else {
                super.insertText(string, replacementRange: replacementRange)
                if selectedRange().location == result.end + 1 { owner.showMathHint(result.answer) }
            }
            return
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func cancelOperation(_ sender: Any?) {
        if let owner, owner.mathPosition != nil { owner.dismissMathHint() }
        else { super.cancelOperation(sender) }
    }

    override func insertTab(_ sender: Any?) {
        if let owner, owner.mathPosition != nil {
            owner.acceptMathHint()
            return
        }
        if owner?.handleTab(backwards: false) != true { super.insertTab(sender) }
    }

    override func insertBacktab(_ sender: Any?) {
        if owner?.handleTab(backwards: true) != true { super.insertBacktab(sender) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        if isEditable, let owner {
            menu.addItem(.separator())
            owner.option("Add Link…", #selector(owner.addLink(_:)), "link", in: menu)
            owner.option("Link to Note…", #selector(owner.linkToNote(_:)), "note.text", in: menu)
        }
        return menu
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isEditable, event.clickCount == 1, let manager = layoutManager,
           let container = textContainer, let storage = textStorage, storage.length > 0 {
            let location = min(characterIndexForInsertion(at: point), storage.length - 1)
            let range = (string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
            if range.length >= 2,
               ListMarker.parse((string as NSString).substring(with: range))?.kind.isChecklist == true {
                let marker = NSRange(location: range.location, length: 1)
                let glyphs = manager.glyphRange(forCharacterRange: marker, actualCharacterRange: nil)
                let box = manager.boundingRect(forGlyphRange: glyphs, in: container)
                    .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
                    .insetBy(dx: -3, dy: -2)
                if box.contains(point) {
                    owner?.flipCheckmark(at: range.location)
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }
}
