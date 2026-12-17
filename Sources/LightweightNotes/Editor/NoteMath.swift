import AppKit

/// Numeric expressions only. No names, calls, string interpolation, network
/// resolution or script evaluation. Bound both input length and nesting depth.
private struct Arithmetic {
    private let input: [Character]
    private var index = 0
    private var operation = false

    static func answer(_ expression: String) -> String? {
        guard expression.utf16.count <= 512 else { return nil }
        var parser = Arithmetic(input: Array(expression))
        guard let result = parser.sum(depth: 0), result.isFinite, parser.operation else { return nil }
        parser.skipSpaces()
        guard parser.index == parser.input.count else { return nil }
        return result == 0 ? "0" : String(format: "%.12g", locale: Locale(identifier: "en_US_POSIX"), result)
    }

    private mutating func skipSpaces() {
        while index < input.count && (input[index] == " " || input[index] == "\t") { index += 1 }
    }

    private mutating func take(_ symbols: String) -> Character? {
        skipSpaces()
        guard index < input.count, symbols.contains(input[index]) else { return nil }
        defer { index += 1 }
        return input[index]
    }

    private mutating func sum(depth: Int) -> Double? {
        guard depth < 32, var value = product(depth: depth) else { return nil }
        while let op = take("+-−") {
            operation = true
            guard var right = product(depth: depth) else { return nil }
            // As on a calculator, 100 + 10% applies 10% to the running total.
            if input[..<index].last(where: { !$0.isWhitespace }) == "%" { right *= value }
            value = op == "+" ? value + right : value - right
            guard value.isFinite else { return nil }
        }
        return value
    }

    private mutating func product(depth: Int) -> Double? {
        guard var value = factor(depth: depth) else { return nil }
        while let op = take("*×/÷") {
            operation = true
            guard let right = factor(depth: depth) else { return nil }
            if op == "*" || op == "×" { value *= right }
            else {
                guard right != 0 else { return nil }
                value /= right
            }
            guard value.isFinite else { return nil }
        }
        return value
    }

    private mutating func factor(depth: Int) -> Double? {
        let sign = take("+-−")
        var value: Double
        if take("(") != nil {
            guard let inner = sum(depth: depth + 1), take(")") != nil else { return nil }
            value = inner
        } else {
            let start = index
            while index < input.count, input[index].isASCII, input[index].isNumber || input[index] == "." {
                index += 1
            }
            guard index > start, let number = Double(String(input[start..<index])), number.isFinite else { return nil }
            value = number
        }
        if take("%") != nil {
            operation = true
            value /= 100
        }
        return sign == "-" || sign == "−" ? -value : value
    }
}

enum MathResults: String {
    case insert, suggest, off
}

extension NoteEditorController: NSMenuItemValidation {
    var mathMode: MathResults {
        get { UserDefaults.standard.string(forKey: "MathResults").flatMap(MathResults.init(rawValue:)) ?? .suggest }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "MathResults")
            dismissMathHint()
        }
    }

    @objc func insertMathResults(_ sender: Any? = nil) { mathMode = .insert }
    @objc func suggestMathResults(_ sender: Any? = nil) { mathMode = .suggest }
    @objc func disableMathResults(_ sender: Any? = nil) { mathMode = .off }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let modes: [Selector: MathResults] = [#selector(insertMathResults(_:)): .insert,
                                             #selector(suggestMathResults(_:)): .suggest,
                                             #selector(disableMathResults(_:)): .off]
        if let action = item.action, let mode = modes[action] {
            item.state = mode == mathMode ? .on : .off
            return true
        }
        guard !editor.isHiddenOrHasHiddenAncestor else { return false }
        if item.action == #selector(findInNote(_:)) { return true }
        guard editor.isEditable else { return false }
        if item.action == #selector(calculateResult(_:)) { return calculation() != nil }
        if item.action == #selector(convertTableToText(_:)) {
            return !paragraph(at: editor.selectedRange().location).textBlocks.isEmpty
        }
        return true
    }

    /// Use either a selection or the current line up to the insertion point.
    func calculation() -> (answer: String, end: Int, equals: Bool)? {
        let selection = editor.selectedRange()
        let start = selection.length == 0 ? paragraphRange.location : selection.location
        let end = NSMaxRange(selection)
        guard end >= start, end - start <= 512 else { return nil }
        var source = (editor.string as NSString).substring(with: NSRange(location: start, length: end - start))
        if let list = ListMarker.parse(source), !source.hasPrefix("- ") { source.removeFirst(list.length) }
        source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let equals = source.hasSuffix("=")
        if equals { source.removeLast() }
        guard let answer = Arithmetic.answer(source) else { return nil }
        return (answer, end, equals)
    }

    @objc func calculateResult(_ sender: Any? = nil) {
        guard editor.isEditable, let result = calculation() else { return }
        let value = (result.equals ? " " : " = ") + result.answer
        let text = NSAttributedString(string: value, attributes: attributesAtSelection)
        replace(NSRange(location: result.end, length: 0), with: text, name: "Calculate Result")
    }

    func showMathHint(_ result: String) {
        guard let manager = editor.layoutManager, let container = editor.textContainer else { return }
        let caret = editor.selectedRange().location
        guard caret > 0, caret <= (editor.string as NSString).length else { return }
        let previous = NSRange(location: caret - 1, length: 1)
        let glyphs = manager.glyphRange(forCharacterRange: previous, actualCharacterRange: nil)
        let frame = manager.boundingRect(forGlyphRange: glyphs, in: container)
            .offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y)
        mathHint.title = result + "  ⇥"
        mathHint.bezelStyle = .rounded
        mathHint.controlSize = .small
        mathHint.refusesFirstResponder = true
        mathHint.setAccessibilityLabel("Insert result " + result)
        mathHint.toolTip = "Press Tab to insert " + result
        mathHint.target = self
        mathHint.action = #selector(acceptMathHint(_:))
        mathHint.sizeToFit()
        let fits = frame.maxX + mathHint.frame.width + 10 < editor.bounds.width
        let x = fits ? frame.maxX + 5 : max(4, editor.bounds.width - mathHint.frame.width - 8)
        let y = fits ? frame.midY - mathHint.frame.height / 2 : frame.maxY
        mathHint.setFrameOrigin(NSPoint(x: x, y: y))
        mathPosition = caret
        editor.addSubview(mathHint)
    }

    @objc func acceptMathHint(_ sender: Any? = nil) {
        guard let position = mathPosition, editor.selectedRange() == NSRange(location: position, length: 0) else {
            dismissMathHint()
            return
        }
        dismissMathHint()
        calculateResult()
    }

    func dismissMathHint() {
        mathHint.removeFromSuperview()
        mathPosition = nil
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if let position = mathPosition, editor.selectedRange() != NSRange(location: position, length: 0) {
            dismissMathHint()
        }
    }
}
