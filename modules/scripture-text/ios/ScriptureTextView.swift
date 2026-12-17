import ExpoModulesCore
import UIKit
import UIKit.UIGestureRecognizerSubclass

private final class HuggingSelectionRect: UITextSelectionRect {
  private let box: CGRect, first: Bool, last: Bool
  init(box: CGRect, first: Bool, last: Bool) { self.box = box; self.first = first; self.last = last }
  override var rect: CGRect { box }
  override var writingDirection: NSWritingDirection { .leftToRight }
  override var containsStart: Bool { first }
  override var containsEnd: Bool { last }
  override var isVertical: Bool { false }
}

/// A text view whose selection hugs the words on each line instead of filling
/// the block, so selecting already looks like the highlight to come.
private final class HuggingTextView: UITextView {
  private var scripture: ScriptureLayoutManager? { layoutManager as? ScriptureLayoutManager }

  override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
    guard let scripture else { return super.selectionRects(for: range) }
    let chars = NSRange(
      location: offset(from: beginningOfDocument, to: range.start),
      length: offset(from: range.start, to: range.end))
    let parts = scripture.content.segments.compactMap { segment -> NSRange? in
      let part = NSIntersectionRange(segment.range, chars)
      return part.length > 0 ? part : nil
    }
    let boxes = scripture.lineBoxes(for: parts)
    guard !boxes.isEmpty else { return super.selectionRects(for: range) }
    return boxes.enumerated().map { index, box in
      HuggingSelectionRect(
        box: box.offsetBy(dx: textContainerInset.left, dy: textContainerInset.top),
        first: index == 0, last: index == boxes.count - 1)
    }
  }

  /// Hardware ⌘C: just the words, never numbers or headings.
  override func copy(_ sender: Any?) {
    guard let content = scripture?.content, let words = content.words(in: selectedRange) else { return }
    UIPasteboard.general.string = content.text(of: words)
  }
}

/// Watches fingers without ever claiming them, to know when a selection drag ends.
private final class LiftObserver: UIGestureRecognizer {
  var onLift: (() -> Void)?
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish() }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish() }
  override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
  override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
  private func finish() {
    state = .failed
    onLift?()
  }
}

/// One thing VoiceOver can land on: a verse, a heading or an open note.
private final class SpokenBlock: UIAccessibilityElement {
  var activate: (() -> Void)?
  override func accessibilityActivate() -> Bool {
    guard let activate else { return false }
    activate()
    return true
  }
}

final class ScriptureTextView: ExpoView, UITextViewDelegate, UIGestureRecognizerDelegate {
  let onSelection = EventDispatcher()
  let onTap = EventDispatcher()
  let onVerseTops = EventDispatcher()

  var blocks: [BlockRecord] = [] { didSet { contentChanged = true } }
  var flow = false { didSet { contentChanged = true } }
  var scale: Double = 1 { didSet { contentChanged = true } }
  var weight = "400" { didSet { contentChanged = true } }
  var palette = PaletteRecord() { didSet { contentChanged = true } }
  var marks: [MarkRecord] = []
  var activeVerses: [Int] = []

  private let storage = NSTextStorage()
  private let layout = ScriptureLayoutManager()
  private let textView: HuggingTextView
  private var contentChanged = true
  private var reported: WordRange?
  private var measured = CGSize.zero
  private var spoken: [Any]?
  private var touchDown: TimeInterval = 0
  private var hadSelection = false

  required init(appContext: AppContext? = nil) {
    let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
    container.widthTracksTextView = true
    container.lineFragmentPadding = 0
    layout.addTextContainer(container)
    storage.addLayoutManager(layout)
    textView = HuggingTextView(frame: .zero, textContainer: container)
    super.init(appContext: appContext)

    textView.isEditable = false
    textView.isSelectable = true
    textView.isScrollEnabled = false
    textView.backgroundColor = .clear
    textView.textContainerInset = UIEdgeInsets(top: 5, left: 0, bottom: 5, right: 0)
    textView.accessibilityElementsHidden = true
    textView.delegate = self
    addSubview(textView)

    let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
    tap.delegate = self
    textView.addGestureRecognizer(tap)

    let lift = LiftObserver(target: nil, action: nil)
    lift.cancelsTouchesInView = false
    lift.delaysTouchesEnded = false
    lift.delegate = self
    lift.onLift = { [weak self] in
      // Give the system a beat to settle the final selection first.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self?.snapToWords() }
    }
    textView.addGestureRecognizer(lift)
  }

  // MARK: Rendering

  private static let weights: [String: UIFont.Weight] = ["500": .medium, "600": .semibold, "700": .bold]

  func propsDidUpdate() {
    if contentChanged {
      contentChanged = false
      let style = ScriptureStyle(scale: scale, weight: Self.weights[weight] ?? .regular, palette: palette)
      let selection = reported
      layout.style = style
      layout.content = ScriptureContent(blocks: blocks, flow: flow, style: style)
      storage.setAttributedString(layout.content.string)
      textView.tintColor = palette.accent
      measured = .zero
      // A note opening or a theme change shouldn't drop what's selected.
      if let selection, let range = stringRange(of: selection) { textView.selectedRange = range }
      setNeedsLayout()
    }
    layout.marks = marks.map { ($0.range, $0.color) }
    layout.activeVerses = Set(activeVerses)
    layout.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: storage.length))
    spoken = nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0, measured.width != bounds.width else { return }
    let height = ceil(textView.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height)
    measured = CGSize(width: bounds.width, height: height)
    textView.frame = CGRect(origin: .zero, size: measured)
    setStyleSize(nil, height: NSNumber(value: Double(height)))

    layout.ensureLayout(for: textView.textContainer)
    var tops: [String: Double] = [:]
    for segment in layout.content.segments where tops[String(segment.verse)] == nil {
      let box = layout.lineBoxes(for: [NSRange(location: segment.range.location, length: 1)]).first
      tops[String(segment.verse)] = Double((box?.minY ?? 0) + textView.textContainerInset.top)
    }
    onVerseTops(["tops": tops])
    spoken = nil
  }

  // MARK: Selection

  private func stringRange(of words: WordRange) -> NSRange? {
    let ranges = layout.content.ranges(of: words)
    guard let first = ranges.first, let last = ranges.last else { return nil }
    return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
  }

  func select(_ words: WordRange) {
    guard let range = stringRange(of: words) else { return }
    textView.becomeFirstResponder()
    textView.selectedRange = range
    report()
  }

  func clearSelection() {
    textView.selectedRange = NSRange(location: textView.selectedRange.location, length: 0)
    textView.resignFirstResponder()
    report()
  }

  private func snapToWords() {
    let current = textView.selectedRange
    guard current.length > 0 else { return }
    // Holding a heading or a note selects nothing that can be highlighted.
    guard let words = layout.content.words(in: current), let snapped = stringRange(of: words) else { return clearSelection() }
    if !NSEqualRanges(snapped, current) { textView.selectedRange = snapped }
  }

  func textViewDidChangeSelection(_ textView: UITextView) { report() }

  private func report() {
    let stale = NSUnionRange(layout.selection, textView.selectedRange)
    layout.selection = textView.selectedRange
    if !layout.marks.isEmpty { layout.invalidateDisplay(forCharacterRange: stale) }

    let words = layout.content.words(in: textView.selectedRange)
    guard words != reported else { return }
    reported = words
    guard let words else { return onSelection([:]) }
    onSelection(["verse": words.verse, "start": words.start, "endVerse": words.endVerse, "end": words.end])
  }

  /// Selah's own bar has the actions, so the system menu stays out of the way.
  func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
    UIMenu(children: [])
  }

  // MARK: Taps

  func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    if g is UITapGestureRecognizer {
      touchDown = touch.timestamp
      hadSelection = textView.selectedRange.length > 0
    }
    return true
  }

  @objc private func tapped(_ tap: UITapGestureRecognizer) {
    // A tap recognizer also fires when a long hold lets go. That hold just
    // selected a word, so leave it be.
    guard ProcessInfo.processInfo.systemUptime - touchDown < 0.35 else { return }
    if hadSelection { return clearSelection() }
    guard textView.selectedRange.length == 0 else { return }
    let inset = textView.textContainerInset
    let point = tap.location(in: textView).applying(CGAffineTransform(translationX: -inset.left, y: -inset.top))
    let content = layout.content

    for marker in content.markers {
      let glyph = layout.glyphIndexForCharacter(at: marker.location)
      let icon = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textView.textContainer)
      if icon.insetBy(dx: -12, dy: -6).contains(point) { return onTap(["kind": "marker", "verse": marker.verse]) }
    }
    for note in content.notes where layout.noteRect(note.range).contains(point) {
      return onTap(["kind": "note", "verse": note.verse])
    }

    let index = layout.characterIndex(for: point, in: textView.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
    if let row = content.rows.first(where: { layout.rowRect($0.range).contains(point) }) {
      let offset = content.place(at: index).flatMap { $0.verse == row.verse ? $0.offset : nil }
      return onTap(["kind": "verse", "verse": row.verse, "offset": offset ?? -1])
    }
    let glyph = layout.glyphIndexForCharacter(at: index)
    guard let place = content.place(at: index),
          layout.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil).insetBy(dx: -8, dy: 0).contains(point) else { return }
    onTap(["kind": "verse", "verse": place.verse, "offset": place.offset])
  }

  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

  // MARK: VoiceOver

  // Scripture is read verse by verse, and a double-tap selects the verse, the
  // same as tapping it.
  override var accessibilityElements: [Any]? {
    get {
      if spoken == nil { spoken = makeSpoken() }
      return spoken
    }
    set { spoken = newValue }
  }

  private func makeSpoken() -> [Any] {
    let content = layout.content
    let text = content.string.string as NSString
    var items: [(Int, SpokenBlock)] = []
    func add(_ location: Int, _ label: String, _ ranges: [NSRange], _ traits: UIAccessibilityTraits, _ activate: (() -> Void)?) {
      let element = SpokenBlock(accessibilityContainer: self)
      element.accessibilityLabel = label
      element.accessibilityTraits = traits
      element.accessibilityFrameInContainerSpace = layout.lineBoxes(for: ranges)
        .reduce(CGRect.null) { $0.union($1) }
        .offsetBy(dx: textView.textContainerInset.left, dy: textView.textContainerInset.top)
      element.activate = activate
      items.append((location, element))
    }
    for (verse, parts) in Dictionary(grouping: content.segments, by: \.verse) {
      let words = WordRange(verse: verse, start: 0, endVerse: verse, end: .max)
      let traits: UIAccessibilityTraits = activeVerses.contains(verse) ? [.button, .selected] : .button
      add(parts[0].range.location, "\(verse). \(content.text(of: words))", parts.map(\.range), traits) { [weak self] in
        self?.onTap(["kind": "verse", "verse": verse, "offset": -1])
      }
    }
    for range in content.headings { add(range.location, text.substring(with: range), [range], .header, nil) }
    for range in content.compares { add(range.location, text.substring(with: range), [range], .staticText, nil) }
    for marker in content.markers {
      add(marker.location, "Note on verse \(marker.verse)", [NSRange(location: max(0, marker.location - 3), length: 1)], .button) { [weak self] in
        self?.onTap(["kind": "marker", "verse": marker.verse])
      }
    }
    for note in content.notes {
      add(note.range.location, "Note: \(text.substring(with: note.range))", [note.range], .button) { [weak self] in
        self?.onTap(["kind": "note", "verse": note.verse])
      }
    }
    return items.sorted { $0.0 < $1.0 }.map(\.1)
  }
}
