import UIKit

/// Paints what sits behind the words: the tapped verse, note cards, the rule
/// beside a compared translation, highlights, and numbers in the margin.
final class ScriptureLayoutManager: NSLayoutManager {
  var content = ScriptureContent(blocks: [], flow: false, style: ScriptureStyle())
  var style = ScriptureStyle()
  var marks: [(words: WordRange, color: UIColor)] = []
  var activeVerses: Set<Int> = []
  var selection = NSRange(location: 0, length: 0)

  override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
    super.drawBackground(forGlyphRange: glyphs, at: origin)
    let visible = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    func shows(_ range: NSRange) -> Bool { NSIntersectionRange(range, visible).length > 0 }

    style.palette.accentSoft.setFill()
    for row in content.rows where activeVerses.contains(row.verse) && shows(row.range) {
      UIBezierPath(roundedRect: rowRect(row.range).offsetBy(dx: origin.x, dy: origin.y), cornerRadius: 8).fill()
    }
    let onRows = Set(content.rows.map(\.verse))
    for segment in content.segments where activeVerses.contains(segment.verse) && !onRows.contains(segment.verse) && shows(segment.range) {
      fill(lineBoxes(for: [segment.range]), at: origin)
    }
    for note in content.notes where shows(note.range) {
      UIBezierPath(roundedRect: noteRect(note.range).offsetBy(dx: origin.x, dy: origin.y), cornerRadius: 8).fill()
    }

    style.palette.border.setFill()
    for range in content.compares where shows(range) {
      let boxes = lineBoxes(for: [range])
      guard let first = boxes.first, let last = boxes.last else { continue }
      UIRectFill(CGRect(x: origin.x + 6, y: origin.y + first.minY - 2, width: 2, height: last.maxY - first.minY + 4))
    }

    for mark in marks {
      let ranges = content.ranges(of: mark.words)
      guard ranges.contains(where: shows) else { continue }
      mark.color.setFill()
      fill(lineBoxes(for: ranges), at: origin)
      // iOS paints the selection behind the text, where a highlight would hide
      // it; lay the same tint back over the highlighted words.
      let picked = ranges.map { NSIntersectionRange($0, selection) }.filter { $0.length > 0 }
      style.palette.accent.withAlphaComponent(0.2).setFill()
      for box in lineBoxes(for: picked) { UIRectFillUsingBlendMode(box.offsetBy(dx: origin.x, dy: origin.y), .normal) }
    }

    for number in content.numbers where NSLocationInRange(number.location, visible) {
      (number.label as NSString).draw(
        at: CGPoint(
          x: origin.x + 6,
          y: origin.y + baseline(at: number.location) - style.body.capHeight - (style.number.ascender - style.number.capHeight)),
        withAttributes: [.font: style.number, .foregroundColor: style.palette.textTertiary])
    }
  }

  // MARK: Geometry

  private func font(at index: Int) -> UIFont {
    textStorage?.attribute(.font, at: index, effectiveRange: nil) as? UIFont ?? style.body
  }

  private func baseline(at index: Int) -> CGFloat {
    let glyph = glyphIndexForCharacter(at: index)
    return lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + location(forGlyphAt: glyph).y
  }

  /// One box per line, hugging the letters rather than the full line height.
  func lineBoxes(for ranges: [NSRange]) -> [CGRect] {
    guard let container = textContainers.first, let text = textStorage?.string as NSString? else { return [] }
    var boxes: [CGRect] = []
    for range in ranges where range.length > 0 && NSMaxRange(range) <= text.length {
      let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
      enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, line, _ in
        var part = self.characterRange(forGlyphRange: NSIntersectionRange(line, glyphs), actualGlyphRange: nil)
        while part.length > 0, ScriptureContent.glue.contains(text.character(at: NSMaxRange(part) - 1)) { part.length -= 1 }
        guard part.length > 0 else { return }
        let bounds = self.boundingRect(forGlyphRange: self.glyphRange(forCharacterRange: part, actualCharacterRange: nil), in: container)
        let font = self.font(at: part.location)
        let baseline = self.baseline(at: part.location)
        let top = baseline - font.ascender + 0.5
        boxes.append(CGRect(x: bounds.minX, y: top, width: bounds.width, height: baseline - font.descender + 2.5 - top))
      }
    }
    return boxes
  }

  func rowRect(_ range: NSRange) -> CGRect {
    let boxes = lineBoxes(for: [range])
    guard let first = boxes.first, let last = boxes.last else { return .null }
    let pad = max(0, (style.lineHeight - first.height) / 2) + 3
    return CGRect(x: 0, y: first.minY - pad, width: textContainers.first?.size.width ?? 0, height: last.maxY - first.minY + pad * 2)
  }

  func noteRect(_ range: NSRange) -> CGRect {
    let boxes = lineBoxes(for: [range])
    guard let first = boxes.first, let last = boxes.last else { return .null }
    return CGRect(x: 14, y: first.minY - 9, width: (textContainers.first?.size.width ?? 0) - 14, height: last.maxY - first.minY + 17)
  }

  /// Round fully where the words really start and end, and only softly where
  /// they wrap, so a phrase over three lines still reads as one stroke.
  private func fill(_ boxes: [CGRect], at origin: CGPoint) {
    for (index, box) in boxes.enumerated() {
      let r = box.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -3, dy: 0)
      let left: CGFloat = min(index == 0 ? 6 : 2.5, r.width / 2)
      let right: CGFloat = min(index == boxes.count - 1 ? 6 : 2.5, r.width / 2)
      let p = UIBezierPath()
      p.move(to: CGPoint(x: r.minX + left, y: r.minY))
      p.addLine(to: CGPoint(x: r.maxX - right, y: r.minY))
      p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + right), controlPoint: CGPoint(x: r.maxX, y: r.minY))
      p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - right))
      p.addQuadCurve(to: CGPoint(x: r.maxX - right, y: r.maxY), controlPoint: CGPoint(x: r.maxX, y: r.maxY))
      p.addLine(to: CGPoint(x: r.minX + left, y: r.maxY))
      p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - left), controlPoint: CGPoint(x: r.minX, y: r.maxY))
      p.addLine(to: CGPoint(x: r.minX, y: r.minY + left))
      p.addQuadCurve(to: CGPoint(x: r.minX + left, y: r.minY), controlPoint: CGPoint(x: r.minX, y: r.minY))
      p.close()
      p.fill()
    }
  }
}
