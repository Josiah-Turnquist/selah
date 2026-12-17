import ExpoModulesCore

struct LineRecord: Record {
  @Field var text: String = ""
  @Field var selah: Bool = false
}

/// One stacked piece of a chapter. `type` is verse, heading, note or compare.
struct BlockRecord: Record {
  @Field var type: String = ""
  @Field var verse: Int = 0
  @Field var text: String = ""
  /// heading: section, superscription or divider.
  @Field var kind: String = ""
  @Field var lines: [LineRecord] = []
  /// verse: "closed" or "open" when it carries a note.
  @Field var note: String = ""
}

/// A run of words: UTF-16 offsets into each verse's text (its lines joined by
/// spaces), end exclusive. JS owns the words; native only deals in positions.
struct MarkRecord: Record {
  @Field var verse: Int = 0
  @Field var start: Int = 0
  @Field var endVerse: Int = 0
  @Field var end: Int = 0
  @Field var color: UIColor = .yellow

  var range: WordRange { WordRange(verse: verse, start: start, endVerse: endVerse, end: end) }
}

struct PaletteRecord: Record {
  @Field var text: UIColor = .label
  @Field var textSecondary: UIColor = .secondaryLabel
  @Field var textTertiary: UIColor = .tertiaryLabel
  @Field var accent: UIColor = .tintColor
  @Field var accentSoft: UIColor = .secondarySystemFill
  @Field var border: UIColor = .separator
}

public final class ScriptureTextModule: Module {
  public func definition() -> ModuleDefinition {
    Name("ScriptureText")

    View(ScriptureTextView.self) {
      Events("onSelection", "onTap", "onVerseTops")

      Prop("blocks") { (view, value: [BlockRecord]) in view.blocks = value }
      Prop("flow") { (view, value: Bool) in view.flow = value }
      Prop("scale") { (view, value: Double) in view.scale = value }
      Prop("weight") { (view, value: String) in view.weight = value }
      Prop("palette") { (view, value: PaletteRecord) in view.palette = value }
      Prop("marks") { (view, value: [MarkRecord]) in view.marks = value }
      Prop("activeVerses") { (view, value: [Int]) in view.activeVerses = value }

      OnViewDidUpdateProps { view in view.propsDidUpdate() }

      AsyncFunction("select") { (view: ScriptureTextView, verse: Int, start: Int, endVerse: Int, end: Int) in
        view.select(WordRange(verse: verse, start: start, endVerse: endVerse, end: end))
      }
      AsyncFunction("clearSelection") { (view: ScriptureTextView) in view.clearSelection() }
    }
  }
}
