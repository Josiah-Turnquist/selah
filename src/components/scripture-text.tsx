import { useMemo, type Ref } from 'react';

import {
  ScriptureTextView,
  type ScriptureBlock,
  type ScriptureTap,
  type ScriptureTextRef,
  type WordRange,
} from '../../modules/scripture-text';

import { useTheme } from '@/hooks/use-theme';
import type { Verse } from '@/lib/bible/bolls';
import type { Note } from '@/lib/store/types';

export type { ScriptureTap, ScriptureTextRef };

/** False on Android, web, and iOS builds that predate the native view. */
export const canSelectWords = ScriptureTextView != null;

/** A chapter in Selah's native text view: iOS text selection, word by word. */
export function ScriptureText({
  ref,
  verses,
  notes,
  openNotes,
  compare,
  flow,
  scale,
  weight,
  marks,
  activeVerses,
  onSelect,
  onTap,
  onVerseTops,
}: {
  ref?: Ref<ScriptureTextRef>;
  verses: Verse[];
  notes: Map<number, Note>;
  openNotes: Set<number>;
  /** Verse number → its text in the second translation. */
  compare: Record<number, string>;
  flow: boolean;
  scale: number;
  weight: string;
  marks: (WordRange & { color: string })[];
  activeVerses: number[];
  onSelect: (range: WordRange | null) => void;
  onTap: (tap: ScriptureTap) => void;
  onVerseTops: (tops: Record<string, number>) => void;
}) {
  const theme = useTheme();
  const blocks = useMemo(
    () =>
      verses.flatMap((v): ScriptureBlock[] => {
        const note = notes.get(v.verse);
        const open = openNotes.has(v.verse);
        const out: ScriptureBlock[] = v.headings.map((h) => ({ type: 'heading', kind: h.kind, text: h.text }));
        if (v.lines.length) {
          out.push({ type: 'verse', verse: v.verse, lines: v.lines, note: note ? (open ? 'open' : 'closed') : undefined });
        }
        if (compare[v.verse]) out.push({ type: 'compare', verse: v.verse, text: compare[v.verse] });
        if (note && open) out.push({ type: 'note', verse: v.verse, text: note.text });
        return out;
      }),
    [verses, notes, openNotes, compare],
  );
  const palette = useMemo(
    () => ({
      text: theme.text,
      textSecondary: theme.textSecondary,
      textTertiary: theme.textTertiary,
      accent: theme.accent,
      accentSoft: theme.accentSoft,
      border: theme.border,
    }),
    [theme],
  );

  if (!ScriptureTextView) return null;
  return (
    <ScriptureTextView
      ref={ref}
      blocks={blocks}
      flow={flow}
      scale={scale}
      weight={weight}
      palette={palette}
      marks={marks}
      activeVerses={activeVerses}
      onSelection={(e) => {
        const r = e.nativeEvent;
        onSelect('verse' in r ? { verse: r.verse, start: r.start, endVerse: r.endVerse, end: r.end } : null);
      }}
      onTap={(e) => onTap(e.nativeEvent)}
      onVerseTops={(e) => onVerseTops(e.nativeEvent.tops)}
    />
  );
}
