import AppKit

/// The real text field over the words that the stage would draw, only while it is in use. As it is the system's own, dictation,
/// accents, correction and copying work in it as everywhere.
final class Writing: NSScrollView {
    enum Told { case wrote(String), key(Key), release }

    private let text: Words
    private let fade = CAGradientLayer()
    /// The system sets words lower in a line of this height than the design does.
    private let lift: CGFloat

    init(look: Design.Look, face: Face = .text, _ tell: @escaping (Told) -> Void) {
        let t = Design.type(face), font = Type.font(face), storage = NSTextStorage(), layout = NSLayoutManager(), box = NSTextContainer(size: CGSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(box)
        (box.lineFragmentPadding, box.widthTracksTextView) = (0, true)
        text = Words(frame: .zero, textContainer: box)
        text.tell = tell
        let style = NSMutableParagraphStyle()
        (style.minimumLineHeight, style.maximumLineHeight) = (t.line, t.line)
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: look.ink, .paragraphStyle: style]
        (text.typingAttributes, text.defaultParagraphStyle, text.font, text.textColor, text.insertionPointColor) = (a, style, font, look.ink, look.ink)
        text.hint = [.font: font, .foregroundColor: look.second, .paragraphStyle: style]
        (text.drawsBackground, text.isRichText, text.allowsUndo, text.textContainerInset) = (false, false, true, CGSize(width: Design.caret.room, height: 0))
        (text.isVerticallyResizable, text.isHorizontallyResizable, text.autoresizingMask) = (true, false, [.width])
        text.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.selectedTextAttributes = [.backgroundColor: look.ink.withAlphaComponent(0.25)]
        // What the user writes goes to Claude as it is.
        (text.isAutomaticQuoteSubstitutionEnabled, text.isAutomaticDashSubstitutionEnabled) = (false, false)
        storage.append(NSAttributedString(string: "x", attributes: a))
        layout.ensureLayout(for: box)
        lift = layout.location(forGlyphAt: 0).y - t.baseline
        storage.setAttributedString(NSAttributedString())
        super.init(frame: .zero)
        (drawsBackground, hasVerticalScroller, borderType, wantsLayer, verticalScrollElasticity) = (false, false, .noBorder, true, .none)
        documentView = text
        fade.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1)]
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: contentView)
    }
    required init?(coder: NSCoder) { nil }

    /// `frame`: where the stage has the words, in the window, from its bottom.
    func lie(on f: CGRect) {
        let f = f.offsetBy(dx: 0, dy: lift).insetBy(dx: -Design.caret.room, dy: 0)
        guard f != frame else { return }
        let grew = f.size != frame.size
        frame = f
        if grew { text.scrollRangeToVisible(text.selectedRange()); moved() }
    }

    func begin(_ words: String, label: String) {
        text.label = label
        text.setAccessibilityLabel(label)
        text.string = words
        text.setSelectedRange(NSRange(location: (words as NSString).length, length: 0))
        window?.makeFirstResponder(text)
    }

    var words: String { text.string }
    /// Where the words of the first line stand, from the top of this view.
    var baseline: CGFloat { text.layoutManager!.ensureLayout(for: text.textContainer!); return text.layoutManager!.location(forGlyphAt: 0).y - lift }
    var lines: Int {
        var n = 0
        text.layoutManager!.ensureLayout(for: text.textContainer!)
        text.layoutManager!.enumerateLineFragments(forGlyphRange: text.layoutManager!.glyphRange(for: text.textContainer!)) { _, _, _, _, _ in n += 1 }
        return n
    }
    /// Where the caret stands, from the left edge of the words.
    var caret: CGFloat {
        let l = text.layoutManager!, n = text.selectedRange().location
        return text.textContainerOrigin.x + (n == 0 ? 0 : l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: NSRange(location: n - 1, length: 1), actualCharacterRange: nil), in: text.textContainer!).maxX) - Design.caret.room
    }
    func type(_ s: String) { text.insertText(s, replacementRange: text.selectedRange()) }
    func command(_ s: Selector) { text.doCommand(by: s) }

    /// The start of a long text fades out under the edge.
    @objc private func moved() {
        guard contentView.bounds.minY > 1 else { layer?.mask = nil; return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        // A view's layer counts from the bottom, unless it is flipped.
        let part = Design.fieldFade / max(bounds.height, 1), isDown = layer?.contentsAreFlipped() ?? false
        (fade.startPoint, fade.endPoint) = isDown ? (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)) : (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0))
        fade.locations = [0, NSNumber(value: part), 1]
        layer?.mask = fade
        CATransaction.commit()
    }

    private final class Words: NSTextView {
        var tell: (Told) -> Void = { _ in }
        var label = "", hint: [NSAttributedString.Key: Any] = [:]

        /// The grey words stay where they were before the field was in use, so the caret gives way: it does not touch them. With the first letter it is where macOS puts it.
        override var textContainerOrigin: NSPoint {
            let p = super.textContainerOrigin
            return string.isEmpty ? NSPoint(x: p.x - Design.caret.gap - Design.caret.width / 2, y: p.y) : p
        }
        override func didChangeText() { super.didChangeText(); invalidateTextContainerOrigin(); needsDisplay = true; tell(.wrote(string)) }

        override func draw(_ r: NSRect) {
            super.draw(r)
            if string.isEmpty { (label as NSString).draw(with: bounds.insetBy(dx: Design.caret.room, dy: 0), options: .usesLineFragmentOrigin, attributes: hint) }
        }

        /// This app has no menu, and the keys for copying are looked up in the menu.
        override func performKeyEquivalent(with e: NSEvent) -> Bool {
            let flags = e.modifierFlags.intersection([.command, .option, .control, .shift])
            guard flags.contains(.command), flags.isDisjoint(with: [.option, .control]) else { return super.performKeyEquivalent(with: e) }
            switch (e.charactersIgnoringModifiers?.lowercased(), flags.contains(.shift)) {
            case ("c", false): copy(nil)
            case ("v", _): pasteAsPlainText(nil)
            case ("x", false): cut(nil)
            case ("a", false): selectAll(nil)
            case ("z", false): undoManager?.undo()
            case ("z", true): undoManager?.redo()
            default: return super.performKeyEquivalent(with: e)
            }
            return true
        }

        override func keyDown(with e: NSEvent) {
            // Return with Shift or Option breaks the line. While a letter is being put together, Return belongs to that.
            if [36, 76].contains(e.keyCode), !hasMarkedText() {
                // The Return that put the field in use may still be down.
                if e.isARepeat { return }
                if !e.modifierFlags.isDisjoint(with: [.shift, .option]) { insertText("\n", replacementRange: selectedRange()) } else { tell(.key(.press)) }
                return
            }
            super.keyDown(with: e)
        }

        override func doCommand(by s: Selector) {
            switch s {
            // Not from a key, so nothing will be let go.
            case #selector(insertNewline(_:)): tell(.key(.press)); tell(.release)
            case #selector(cancelOperation(_:)): tell(.key(.escape))
            case #selector(insertTab(_:)): tell(.key(.down))
            case #selector(insertBacktab(_:)): tell(.key(.up))
            // Without words there is nothing to go through, so these go from question to question.
            case #selector(moveLeft(_:)) where string.isEmpty: tell(.key(.left))
            case #selector(moveRight(_:)) where string.isEmpty: tell(.key(.right))
            case #selector(moveUp(_:)) where isAt(first: true): tell(.key(.up))
            case #selector(moveDown(_:)) where isAt(first: false): tell(.key(.down))
            default: super.doCommand(by: s)
            }
        }

        /// Whether the caret stands in the first or the last line.
        private func isAt(first: Bool) -> Bool {
            guard let l = layoutManager, !string.isEmpty else { return true }
            let at = selectedRange().location, end = (string as NSString).length
            func line(_ i: Int) -> CGFloat { i >= end && l.extraLineFragmentTextContainer != nil ? l.extraLineFragmentRect.minY : l.lineFragmentRect(forGlyphAt: l.glyphIndexForCharacter(at: min(i, end - 1)), effectiveRange: nil).minY }
            return line(at) == line(first ? 0 : end)
        }
    }
}
