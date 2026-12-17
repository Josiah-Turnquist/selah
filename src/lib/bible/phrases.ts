/**
 * Highlights on part of a verse. Pure functions — the store owns the list and
 * the reader owns rendering.
 *
 * A phrase is tied to the translation it was made in: "loved the world" sits at
 * different words in the NIV. Elsewhere the whole verse carries its colour, so
 * a highlight never seems to vanish when you switch translations.
 */

import type { HighlightColor } from '@/constants/theme';
import type { PhraseHighlight } from '@/lib/store/types';
import { uid } from '@/lib/util/id';

import type { Verse } from './bolls';

/** A run of words: offsets into each verse's words (see `verseWords`), end exclusive. */
export type WordRange = { verse: number; start: number; endVerse: number; end: number };

/** Where a run of words lives. */
export type ChapterText = {
  bookId: number;
  chapter: number;
  translation: string;
  /** Verse number → its words. */
  words: Map<number, string>;
};

/** A verse as the reader lays it out: its lines joined by spaces, without Selah. */
export function verseWords(v: Verse): string {
  return v.lines
    .map((l) => l.text)
    .filter(Boolean)
    .join(' ');
}

export function rangeText({ words }: ChapterText, r: WordRange): string {
  const parts: string[] = [];
  for (const [verse, text] of words) {
    if (verse < r.verse || verse > r.endVerse) continue;
    const part = text.slice(verse === r.verse ? r.start : 0, verse === r.endVerse ? r.end : undefined);
    if (part) parts.push(part);
  }
  return parts.join(' ');
}

/** The verses a range covers when it covers every one of them in full, else null. */
export function wholeVerses({ words }: ChapterText, r: WordRange): number[] | null {
  if (r.start > 0 || r.end < (words.get(r.endVerse)?.length ?? Infinity)) return null;
  return [...words.keys()].filter((v) => v >= r.verse && v <= r.endVerse);
}

type Point = [verse: number, offset: number];
const before = (a: Point, b: Point) => a[0] < b[0] || (a[0] === b[0] && a[1] < b[1]);
const startOf = (r: WordRange): Point => [r.verse, r.start];
const endOf = (r: WordRange): Point => [r.endVerse, r.end];
const between = (a: Point, b: Point): WordRange => ({ verse: a[0], start: a[1], endVerse: b[0], end: b[1] });

export const overlaps = (a: WordRange, b: WordRange) => before(startOf(a), endOf(b)) && before(startOf(b), endOf(a));
export const contains = (outer: WordRange, inner: WordRange) =>
  !before(startOf(inner), startOf(outer)) && !before(endOf(outer), endOf(inner));

const inChapter = (p: PhraseHighlight, t: ChapterText) => p.bookId === t.bookId && p.chapter === t.chapter;

/**
 * Find a phrase's words in the chapter on screen. Null when it belongs to
 * another translation, or when that translation's wording has since changed and
 * the words are gone — callers then fall back to colouring the whole verse.
 */
export function locate(p: PhraseHighlight, t: ChapterText): WordRange | null {
  if (!inChapter(p, t) || p.translation !== t.translation) return null;
  const saved: WordRange = { verse: p.verse, start: p.start, endVerse: p.endVerse, end: p.end };
  if (rangeText(t, saved) === p.text) return saved;
  if (p.verse !== p.endVerse) return null;
  const moved = t.words.get(p.verse)?.indexOf(p.text) ?? -1;
  return moved < 0 ? null : { ...saved, start: moved, end: moved + p.text.length };
}

/** Trim stray spaces and punctuation off what's left after a cut; null if no words remain. */
function tidy(t: ChapterText, r: WordRange): WordRange | null {
  const verses = [...t.words.keys()].filter((v) => v >= r.verse && v <= r.endVerse);
  let { verse, start, endVerse, end } = r;
  const edge = /[\s,;:.]/;
  for (const v of verses) {
    const text = t.words.get(v) ?? '';
    const stop = v === endVerse ? end : text.length;
    if (v !== verse) start = 0;
    verse = v;
    while (start < stop && edge.test(text[start])) start++;
    if (start < stop) break;
  }
  for (const v of verses.reverse()) {
    if (v < verse) break;
    const text = t.words.get(v) ?? '';
    const floor = v === verse ? start : 0;
    if (v !== endVerse) end = text.length;
    endVerse = v;
    while (end > floor && /\s/.test(text[end - 1])) end--;
    if (end > floor) break;
  }
  const out = { verse, start, endVerse, end };
  return before(startOf(out), endOf(out)) && /[\p{L}\p{N}]/u.test(rangeText(t, out)) ? out : null;
}

/** Rub out whatever highlighting sits on these words, keeping the ends that stick out. */
export function erasePhrases(all: PhraseHighlight[], cut: WordRange, t: ChapterText): PhraseHighlight[] {
  return all.flatMap((p) => {
    const at = locate(p, t);
    if (!at || !overlaps(at, cut)) return [p];
    const left = before(startOf(at), startOf(cut)) ? tidy(t, between(startOf(at), startOf(cut))) : null;
    const right = before(endOf(cut), endOf(at)) ? tidy(t, between(endOf(cut), endOf(at))) : null;
    return [left, right]
      .filter((r) => r != null)
      .map((r, i) => ({ ...p, ...r, id: i === 0 ? p.id : uid('ph_'), text: rangeText(t, r) }));
  });
}

/**
 * Clear highlighting off these words, as seen on this page. A phrase shown here
 * only as a coloured verse has no words to cut, so it goes altogether.
 */
export function clearWords(all: PhraseHighlight[], cut: WordRange, t: ChapterText): PhraseHighlight[] {
  const placed = all.filter((p) => !inChapter(p, t) || p.endVerse < cut.verse || p.verse > cut.endVerse || locate(p, t));
  return erasePhrases(placed, cut, t);
}

/**
 * Highlight a run of words. It grows to take in any overlapping highlight of the
 * same colour, and paints over overlapping highlights of other colours.
 */
export function addPhrase(all: PhraseHighlight[], words: WordRange, color: HighlightColor, t: ChapterText): PhraseHighlight[] {
  let grown = words;
  for (const p of all) {
    const at = p.color === color ? locate(p, t) : null;
    if (!at || !overlaps(at, grown)) continue;
    grown = between(
      before(startOf(at), startOf(grown)) ? startOf(at) : startOf(grown),
      before(endOf(grown), endOf(at)) ? endOf(at) : endOf(grown),
    );
  }
  const phrase: PhraseHighlight = {
    id: uid('ph_'),
    bookId: t.bookId,
    chapter: t.chapter,
    translation: t.translation,
    ...grown,
    text: rangeText(t, grown),
    color,
    createdAt: Date.now(),
  };
  return [phrase, ...erasePhrases(all, grown, t)];
}

/** Drop every phrase touching these verses, whichever translation it was made in. */
export function dropPhrases(all: PhraseHighlight[], bookId: number, chapter: number, verses: number[]): PhraseHighlight[] {
  return all.filter(
    (p) => p.bookId !== bookId || p.chapter !== chapter || !verses.some((v) => v >= p.verse && v <= p.endVerse),
  );
}

/** A phrase can't be shown word for word here: colour its whole verses instead. */
export function phraseVerseColors(all: PhraseHighlight[], t: ChapterText, exact: boolean): Map<number, HighlightColor> {
  const colors = new Map<number, HighlightColor>();
  // Oldest first, so the newest wins where two land on one verse.
  for (const p of [...all].sort((a, b) => a.createdAt - b.createdAt)) {
    if (!inChapter(p, t) || (exact && locate(p, t))) continue;
    for (let v = p.verse; v <= p.endVerse; v++) colors.set(v, p.color);
  }
  return colors;
}

/**
 * Turn a whole-verse highlight into a phrase, so part of it can be rubbed out.
 * Phrases already sitting on top of the verse keep their place.
 */
export function splitVerse(all: PhraseHighlight[], verse: number, color: HighlightColor, t: ChapterText): PhraseHighlight[] {
  const whole: WordRange = { verse, start: 0, endVerse: verse, end: t.words.get(verse)?.length ?? 0 };
  const onTop = all.map((p) => locate(p, t)).filter((r) => r != null);
  const under = onTop.reduce((left, r) => erasePhrases(left, r, t), addPhrase([], whole, color, t));
  return [...all, ...under];
}
