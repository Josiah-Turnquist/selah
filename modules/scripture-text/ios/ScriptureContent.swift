import UIKit

struct WordRange: Equatable {
  var verse: Int
  var start: Int
  var endVerse: Int
  var end: Int
}

struct ScriptureStyle {
  var scale: CGFloat = 1
  var weight: UIFont.Weight = .regular
  var palette = PaletteRecord()

  var lineHeight: CGFloat { 31 * scale }
  var body: UIFont { serif(18, weight) }
  var number: UIFont { serif(11, .semibold) }
  /// Where verse text starts when its number hangs in the margin.
  var gutter: CGFloat { 6 + 24 * scale }

  func serif(_ size: CGFloat, _ weight: UIFont.Weight = .regular, italic: Bool = false) -> UIFont {
    let system = UIFont.systemFont(ofSize: size * scale, weight: weight)
    var descriptor = system.fontDescriptor.withDesign(.serif) ?? system.fontDescriptor
    if italic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) ?? descriptor }
    return UIFont(descriptor: descriptor, size: size * scale)
  }
}

/// A chapter laid out as one attributed string, plus the maps between places in
/// that string and places in Scripture (verse + offset). Everything that isn't
/// Scripture — numbers, headings, notes, Selah — sits outside the maps, so it
/// can never be selected, highlighted or copied by accident.
final class ScriptureContent {
  struct Segment {
    let verse: Int
    /// Offset within the verse of this segment's first character.
    let offset: Int
    var range: NSRange
    var end: Int { offset + range.length }
  }

  let string = NSMutableAttributedString()
  private(set) var segments: [Segment] = []
  /// Verses standing on their own row (number in the margin), with their full extent.
  private(set) var rows: [(verse: Int, range: NSRange)] = []
  private(set) var numbers: [(location: Int, label: String)] = []
  private(set) var markers: [(verse: Int, location: Int)] = []
  private(set) var notes: [(verse: Int, range: NSRange)] = []
  private(set) var compares: [NSRange] = []
  private(set) var headings: [NSRange] = []

  private let style: ScriptureStyle
  private var inlineOpen = false

  /// Characters that hold the page together but aren't words: spaces, line
  /// breaks, inline pictures and the joiner that glues a picture to its word.
  static let glue: Set<unichar> = [0x20, 0x0A, 0x2028, 0xA0, 0x2060, 0xFFFC]

  init(blocks: [BlockRecord], flow: Bool, style: ScriptureStyle) {
    self.style = style
    for block in blocks {
      switch block.type {
      case "verse":
        let poetry = block.lines.count > 1 || block.lines.contains { $0.selah }
        if flow && !poetry { appendInline(block) } else { appendRow(block) }
      case "heading": appendHeading(block)
      case "note": appendNote(block)
      case "compare": appendCompare(block)
      default: break
      }
    }
  }

  // MARK: Building

  private func attributes(_ font: UIFont, _ color: UIColor, lineHeight: CGFloat, _ configure: (NSMutableParagraphStyle) -> Void) -> [NSAttributedString.Key: Any] {
    let paragraph = NSMutableParagraphStyle()
    paragraph.minimumLineHeight = lineHeight
    paragraph.maximumLineHeight = lineHeight
    configure(paragraph)
    return [
      .font: font, .foregroundColor: color, .paragraphStyle: paragraph,
      .baselineOffset: (lineHeight - font.lineHeight) / 2,
    ]
  }

  private func add(_ text: String, _ attributes: [NSAttributedString.Key: Any]) -> NSRange {
    let start = string.length
    string.append(NSAttributedString(string: text, attributes: attributes))
    return NSRange(location: start, length: string.length - start)
  }

  private func startParagraph() {
    inlineOpen = false
    guard string.length > 0 else { return }
    let last = string.attributes(at: string.length - 1, effectiveRange: nil).filter { $0.key != .attachment }
    string.append(NSAttributedString(string: "\n", attributes: last))
  }

  private func bodyAttributes(indent: CGFloat, spacing: CGFloat) -> [NSAttributedString.Key: Any] {
    attributes(style.body, style.palette.text, lineHeight: style.lineHeight) {
      $0.firstLineHeadIndent = indent
      $0.headIndent = indent
      $0.tailIndent = -6
      $0.paragraphSpacing = spacing
    }
  }

  private func addMarker(_ block: BlockRecord, _ attributes: [NSAttributedString.Key: Any]) {
    guard !block.note.isEmpty else { return }
    _ = add("\u{2060}\u{A0}", attributes)
    markers.append((block.verse, string.length))
    let side = 13 * style.scale
    let attachment = NSTextAttachment()
    attachment.image = NoteIcon.image(side: side, color: block.note == "open" ? style.palette.accent : style.palette.textTertiary)
    attachment.bounds = CGRect(x: 1, y: 2 * style.scale, width: side, height: side)
    let icon = NSMutableAttributedString(attachment: attachment)
    icon.addAttributes(attributes, range: NSRange(location: 0, length: icon.length))
    string.append(icon)
  }

  /// A verse on its own: hanging number, each poetic line on its own line, Selah set apart.
  private func appendRow(_ block: BlockRecord) {
    guard !block.lines.isEmpty else { return }
    startParagraph()
    let start = string.length
    let last = block.lines.lastIndex { !$0.text.isEmpty }
    var text = bodyAttributes(indent: style.gutter, spacing: 10)
    var offset = 0
    var open = false

    for (index, line) in block.lines.enumerated() {
      if !line.text.isEmpty {
        if offset > 0 { offset += 1 }
        if open {
          _ = add("\u{2028}" + line.text, text)
          segments[segments.count - 1].range.length = string.length - segments[segments.count - 1].range.location
        } else {
          if string.length > start { startParagraph() }
          // Selah sits close under the line it answers.
          text = bodyAttributes(indent: style.gutter, spacing: block.lines[index...].contains { $0.selah } ? 2 : 10)
          if offset == 0 { numbers.append((string.length, String(block.verse))) }
          segments.append(Segment(verse: block.verse, offset: offset, range: add(line.text, text)))
          open = true
        }
        offset += line.text.utf16.count
        if index == last { addMarker(block, text) }
      }
      if line.selah {
        if string.length > start { startParagraph() }
        _ = add("Selah", attributes(style.serif(15, italic: true), style.palette.textTertiary, lineHeight: 26 * style.scale) {
          $0.alignment = .right
          $0.tailIndent = -6
          $0.paragraphSpacing = 10
        })
        open = false
      }
    }
    if string.length > start { rows.append((block.verse, NSRange(location: start, length: string.length - start))) }
  }

  /// A verse running on from the one before, its number riding along inline.
  private func appendInline(_ block: BlockRecord) {
    guard let line = block.lines.first, !line.text.isEmpty else { return }
    let text = bodyAttributes(indent: 6, spacing: 12)
    if inlineOpen { _ = add(" ", text) } else { startParagraph() }
    inlineOpen = true

    let number = NSMutableAttributedString(attachment: numberAttachment(block.verse))
    number.append(NSAttributedString(string: "\u{2060}"))
    number.addAttributes(text, range: NSRange(location: 0, length: number.length))
    string.append(number)
    segments.append(Segment(verse: block.verse, offset: 0, range: add(line.text, text)))
    addMarker(block, text)
  }

  private func appendHeading(_ block: BlockRecord) {
    startParagraph()
    let s = style.scale
    let before = string.length == 0 ? 0 : 1.0
    var text: [NSAttributedString.Key: Any]
    switch block.kind {
    case "divider":
      text = attributes(style.serif(13, .bold), style.palette.textTertiary, lineHeight: 18 * s) {
        $0.firstLineHeadIndent = 6; $0.headIndent = 6
        $0.paragraphSpacingBefore = 8 * before; $0.paragraphSpacing = 4
      }
      text[.kern] = 0.5
    case "superscription":
      text = attributes(style.serif(15, italic: true), style.palette.textSecondary, lineHeight: 22 * s) {
        $0.firstLineHeadIndent = 6; $0.headIndent = 6; $0.tailIndent = -6
        $0.paragraphSpacingBefore = 2 * before; $0.paragraphSpacing = 10
      }
    default:
      text = attributes(style.serif(16, .semibold), style.palette.text, lineHeight: 23 * s) {
        $0.firstLineHeadIndent = 6; $0.headIndent = 6; $0.tailIndent = -6
        $0.paragraphSpacingBefore = 10 * before; $0.paragraphSpacing = 7
      }
      text[.kern] = -0.2
    }
    headings.append(add(block.text, text))
  }

  private func appendNote(_ block: BlockRecord) {
    startParagraph()
    let text = attributes(style.serif(13), style.palette.textSecondary, lineHeight: 18 * style.scale) {
      $0.firstLineHeadIndent = 26; $0.headIndent = 26; $0.tailIndent = -12
      $0.paragraphSpacingBefore = 12; $0.paragraphSpacing = 20
    }
    notes.append((block.verse, add(block.text.replacingOccurrences(of: "\n", with: "\u{2028}"), text)))
  }

  /// The same verse in a second translation, quieter, beside a rule.
  private func appendCompare(_ block: BlockRecord) {
    startParagraph()
    let text = attributes(style.serif(16), style.palette.textSecondary, lineHeight: 26 * style.scale) {
      $0.firstLineHeadIndent = 20; $0.headIndent = 20; $0.tailIndent = -6
      $0.paragraphSpacing = 14
    }
    let range = add(block.text, text)
    compares.append(range)
    if let last = rows.last, last.verse == block.verse {
      rows[rows.count - 1].range.length = NSMaxRange(range) - last.range.location
    }
  }

  private func numberAttachment(_ verse: Int) -> NSTextAttachment {
    let font = style.number
    let text = String(verse) as NSString
    let drawing: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: style.palette.textTertiary]
    let size = text.size(withAttributes: drawing)
    let box = CGSize(width: ceil(size.width) + 4 * style.scale, height: ceil(size.height))
    let attachment = NSTextAttachment()
    attachment.image = UIGraphicsImageRenderer(size: box).image { _ in text.draw(at: .zero, withAttributes: drawing) }
    // The tops of the numerals line up with the tops of the capitals.
    attachment.bounds = CGRect(x: 0, y: style.body.capHeight - font.capHeight + font.descender, width: box.width, height: box.height)
    return attachment
  }

  // MARK: Scripture ↔ string

  /// The stretches of the string a run of words covers, joined up where only
  /// glue separates them so a highlight runs unbroken from verse to verse.
  func ranges(of words: WordRange) -> [NSRange] {
    var result: [NSRange] = []
    for segment in segments where segment.verse >= words.verse && segment.verse <= words.endVerse {
      let from = segment.verse == words.verse ? max(words.start, segment.offset) : segment.offset
      let to = segment.verse == words.endVerse ? min(words.end, segment.end) : segment.end
      guard to > from else { continue }
      let range = NSRange(location: segment.range.location + from - segment.offset, length: to - from)
      if let last = result.last, isGlue(from: NSMaxRange(last), to: range.location) {
        result[result.count - 1].length = NSMaxRange(range) - last.location
      } else {
        result.append(range)
      }
    }
    return result
  }

  private func isGlue(from: Int, to: Int) -> Bool {
    let text = string.string as NSString
    return (from..<max(from, to)).allSatisfy {
      let c = text.character(at: $0)
      return c != 0x0A && Self.glue.contains(c)
    }
  }

  /// The words inside a stretch of the string, grown out to whole words.
  func words(in range: NSRange) -> WordRange? {
    guard range.length > 0,
          let first = segments.first(where: { NSMaxRange($0.range) > range.location }),
          let last = segments.last(where: { $0.range.location < NSMaxRange(range) }) else { return nil }
    let text = string.string as NSString
    var start = max(range.location, first.range.location)
    var end = min(NSMaxRange(range), NSMaxRange(last.range))
    while start < end, Self.glue.contains(text.character(at: start)) { start += 1 }
    while end > start, Self.glue.contains(text.character(at: end - 1)) { end -= 1 }
    guard end > start,
          let from = segments.first(where: { NSLocationInRange(start, $0.range) }),
          let to = segments.last(where: { NSLocationInRange(end - 1, $0.range) }) else { return nil }
    if isWord(text, start) { while start > from.range.location, isWord(text, start - 1) { start -= 1 } }
    if isWord(text, end - 1) { while end < NSMaxRange(to.range), isWord(text, end) { end += 1 } }
    return WordRange(
      verse: from.verse, start: from.offset + start - from.range.location,
      endVerse: to.verse, end: to.offset + end - to.range.location)
  }

  private func isWord(_ text: NSString, _ index: Int) -> Bool {
    UnicodeScalar(text.character(at: index)).map { Self.wordCharacters.contains($0) } ?? true
  }
  private static let wordCharacters = CharacterSet.alphanumerics.union(.nonBaseCharacters).union(CharacterSet(charactersIn: "'’-"))

  /// The verse (and offset in it) at a place in the string, if that place is Scripture.
  func place(at index: Int) -> (verse: Int, offset: Int)? {
    guard let segment = segments.first(where: { NSLocationInRange(index, $0.range) }) else { return nil }
    return (segment.verse, segment.offset + index - segment.range.location)
  }

  func text(of words: WordRange) -> String {
    let whole = string.string as NSString
    return segments.compactMap { segment -> String? in
      guard segment.verse >= words.verse, segment.verse <= words.endVerse else { return nil }
      let from = segment.verse == words.verse ? max(words.start, segment.offset) : segment.offset
      let to = segment.verse == words.endVerse ? min(words.end, segment.end) : segment.end
      guard to > from else { return nil }
      return whole.substring(with: NSRange(location: segment.range.location + from - segment.offset, length: to - from))
        .replacingOccurrences(of: "\u{2028}", with: " ")
    }.joined(separator: " ")
  }
}

/// Lucide's sticky-note, drawn natively so it can sit inside a line of text.
enum NoteIcon {
  static func image(side: CGFloat, color: UIColor) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
      context.cgContext.scaleBy(x: side / 24, y: side / 24)
      let page = UIBezierPath()
      page.move(to: CGPoint(x: 15, y: 3))
      page.addLine(to: CGPoint(x: 5, y: 3))
      page.addQuadCurve(to: CGPoint(x: 3, y: 5), controlPoint: CGPoint(x: 3, y: 3))
      page.addLine(to: CGPoint(x: 3, y: 19))
      page.addQuadCurve(to: CGPoint(x: 5, y: 21), controlPoint: CGPoint(x: 3, y: 21))
      page.addLine(to: CGPoint(x: 19, y: 21))
      page.addQuadCurve(to: CGPoint(x: 21, y: 19), controlPoint: CGPoint(x: 21, y: 21))
      page.addLine(to: CGPoint(x: 21, y: 9))
      page.addLine(to: CGPoint(x: 15, y: 3))
      page.close()
      let fold = UIBezierPath()
      fold.move(to: CGPoint(x: 15, y: 3))
      fold.addLine(to: CGPoint(x: 15, y: 8))
      fold.addQuadCurve(to: CGPoint(x: 16, y: 9), controlPoint: CGPoint(x: 15, y: 9))
      fold.addLine(to: CGPoint(x: 21, y: 9))
      color.setStroke()
      for path in [page, fold] {
        path.lineWidth = 2
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        path.stroke()
      }
    }
  }
}
