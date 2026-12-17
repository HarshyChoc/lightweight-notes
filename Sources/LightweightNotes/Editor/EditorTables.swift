import AppKit

/// A short-lived snapshot of an NSTextTable. The source of truth stays in the
/// attributed string so typing in cells, copy/paste, undo and RTFD are native.
private struct EditorTable {
    var rows: [[NSAttributedString]]
    var range: NSRange
    var row: Int
    var column: Int

    static var empty: NSAttributedString { NSAttributedString(string: "") }

    init(insertion: NSRange, selection: String) {
        let lines = selection.components(separatedBy: .newlines)
        let values = lines.map { $0.components(separatedBy: "\t") }
        let count = max(values.map(\.count).max() ?? 0, 2)
        let blank = Array(repeating: Self.empty, count: count)
        rows = values.map { line in
            line.map { NSAttributedString(string: $0, attributes: EditorStyle.body.attributes) } +
                Array(repeating: Self.empty, count: count - line.count)
        }
        if rows.count < 2 { rows.append(blank) }
        range = insertion
        row = 0
        column = 0
    }

    init?(storage: NSTextStorage, at caret: Int) {
        guard caret < storage.length,
              let style = storage.attribute(.paragraphStyle, at: caret, effectiveRange: nil) as? NSParagraphStyle,
              let active = style.textBlocks.last as? NSTextTableBlock else { return nil }
        let source = storage.string as NSString
        let table = active.table
        var start = source.paragraphRange(for: NSRange(location: caret, length: 0)).location
        func block(at point: Int) -> NSTextTableBlock? {
            guard point < storage.length,
                  let p = storage.attribute(.paragraphStyle, at: point, effectiveRange: nil) as? NSParagraphStyle,
                  let block = p.textBlocks.last as? NSTextTableBlock, block.table === table else { return nil }
            return block
        }
        while start > 0, block(at: start - 1) != nil {
            start = source.paragraphRange(for: NSRange(location: start - 1, length: 0)).location
        }
        var end = start
        var matrix = [[NSAttributedString]]()
        while let block = block(at: end) {
            // Merged cells from external rich text are editable natively. Avoid
            // converting them into an incomplete rectangular table.
            guard block.rowSpan == 1, block.columnSpan == 1, block.startingColumn >= 0,
                  block.startingRow >= 0, block.startingRow <= matrix.count else { return nil }
            if block.startingRow == matrix.count { matrix.append([]) }
            guard block.startingColumn == matrix[block.startingRow].count else { return nil }
            let part = source.paragraphRange(for: NSRange(location: end, length: 0))
            let size = part.length - (source.character(at: NSMaxRange(part) - 1) == 10 ? 1 : 0)
            let contents = storage.attributedSubstring(from: NSRange(location: end, length: size))
            matrix[block.startingRow].append(contents)
            end = NSMaxRange(part)
        }
        guard !matrix.isEmpty, matrix.allSatisfy({ $0.count == table.numberOfColumns }) else { return nil }
        rows = matrix
        range = NSRange(location: start, length: end - start)
        row = active.startingRow
        column = active.startingColumn
    }

    var columns: Int { rows.first?.count ?? 0 }

    var caret: Int {
        var index = range.location
        for i in 0...row {
            let limit = i == row ? column : columns
            for j in 0..<limit { index += rows[i][j].length + 1 }
        }
        return index
    }

    mutating func insertRow() {
        row += 1
        rows.insert(Array(repeating: Self.empty, count: columns), at: row)
    }

    mutating func insertColumn() {
        column += 1
        for index in rows.indices { rows[index].insert(Self.empty, at: column) }
    }

    func rendered(asText: Bool = false) -> NSAttributedString {
        let table = NSTextTable()
        table.numberOfColumns = columns
        table.collapsesBorders = true
        table.hidesEmptyCells = false
        table.layoutAlgorithm = .fixedLayoutAlgorithm
        table.setContentWidth(100, type: .percentageValueType)
        let output = NSMutableAttributedString()
        for (r, row) in rows.enumerated() {
            for (c, content) in row.enumerated() {
                let style = NSMutableParagraphStyle()
                if !asText {
                    let block = NSTextTableBlock(table: table, startingRow: r, rowSpan: 1, startingColumn: c, columnSpan: 1)
                    block.setWidth(1, type: .absoluteValueType, for: .border)
                    block.setWidth(6, type: .absoluteValueType, for: .padding)
                    block.setBorderColor(.separatorColor)
                    block.setContentWidth(100 / CGFloat(columns), type: .percentageValueType)
                    style.textBlocks = [block]
                }
                let cell = NSMutableAttributedString(attributedString: content)
                let separator = asText && c < columns - 1 ? "\t" : "\n"
                cell.append(NSAttributedString(string: separator, attributes: EditorStyle.body.attributes))
                cell.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: cell.length))
                output.append(cell)
            }
        }
        return output
    }
}

extension NoteEditorController {
    private var selectedTable: EditorTable? {
        guard let storage = editor.textStorage else { return nil }
        return EditorTable(storage: storage, at: editor.selectedRange().location)
    }

    @objc func insertTable(_ sender: Any? = nil) {
        guard editor.isEditable else { return }
        focus()
        if selectedTable != nil {
            let menu = NSMenu()
            option("Add Row Below", #selector(addRow(_:)), "rectangle.split.1x2", in: menu)
            option("Add Column After", #selector(addColumn(_:)), "rectangle.split.2x1", in: menu)
            option("Delete Row", #selector(deleteRow(_:)), nil, in: menu)
            option("Delete Column", #selector(deleteColumn(_:)), nil, in: menu)
            menu.addItem(.separator())
            option("Convert to Text", #selector(convertTableToText(_:)), "text.alignleft", in: menu)
            popup(menu, sender: sender)
            return
        }
        let selection = editor.selectedRange()
        let string = editor.string as NSString
        let table = EditorTable(insertion: selection, selection: string.substring(with: selection))
        let inserted = NSMutableAttributedString()
        if selection.location > 0 && string.character(at: selection.location - 1) != 10 {
            inserted.append(NSAttributedString(string: "\n", attributes: attributesAtSelection))
        }
        let caret = selection.location + inserted.length
        inserted.append(table.rendered())
        if NSMaxRange(selection) == string.length {
            inserted.append(NSAttributedString(string: "\n", attributes: EditorStyle.body.attributes))
        }
        replace(selection, with: inserted, selection: NSRange(location: caret, length: 0), name: "Insert Table")
        selectCell(at: caret)
    }

    private func selectCell(at index: Int) {
        guard let storage = editor.textStorage, index < storage.length else { return }
        let target = NSRange(location: index, length: 0)
        editor.setSelectedRange(target)
        var attributes = EditorStyle.body.attributes
        attributes[.paragraphStyle] = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil)
        editor.typingAttributes = attributes
        editor.scrollRangeToVisible(target)
    }

    private func update(_ table: EditorTable) {
        let next = table.rows.isEmpty || table.columns == 0 ? table.range.location : table.caret
        replace(table.range, with: table.rendered(), selection: NSRange(location: next, length: 0), name: "Edit Table")
        selectCell(at: next)
    }

    func navigateTable(backwards: Bool, vertical: Bool = false) -> Bool {
        guard var table = selectedTable else { return false }
        if vertical {
            if table.row + 1 < table.rows.count { table.row += 1 }
            else {
                table.insertRow()
                update(table)
                return true
            }
        } else if backwards {
            if table.column > 0 { table.column -= 1 }
            else if table.row > 0 {
                table.row -= 1
                table.column = table.columns - 1
            }
        } else if table.column + 1 < table.columns { table.column += 1 }
        else {
            table.column = 0
            if table.row + 1 == table.rows.count {
                table.insertRow()
                update(table)
                return true
            }
            table.row += 1
        }
        selectCell(at: table.caret)
        return true
    }

    @objc func addRow(_ sender: Any? = nil) {
        guard editor.isEditable, var table = selectedTable else { return }
        table.insertRow()
        update(table)
    }

    @objc func addColumn(_ sender: Any? = nil) {
        guard editor.isEditable, var table = selectedTable else { return }
        table.insertColumn()
        update(table)
    }

    @objc func deleteRow(_ sender: Any? = nil) {
        guard editor.isEditable, var table = selectedTable else { return }
        table.rows.remove(at: table.row)
        table.row = max(0, min(table.row, table.rows.count - 1))
        update(table)
    }

    @objc func deleteColumn(_ sender: Any? = nil) {
        guard editor.isEditable, var table = selectedTable else { return }
        for index in table.rows.indices { table.rows[index].remove(at: table.column) }
        table.column = max(0, min(table.column, table.columns - 1))
        update(table)
    }

    @objc func convertTableToText(_ sender: Any? = nil) {
        guard editor.isEditable, let table = selectedTable else { return }
        replace(table.range, with: table.rendered(asText: true), name: "Convert to Text")
        editor.typingAttributes = EditorStyle.body.attributes
    }
}
