/**
 * Which decks to offer when a reader selection is added to a deck, and whether
 * a deck already holds it. Pure functions — the picker owns rendering.
 */

import type { CardRef, Deck } from '@/lib/store/types';

/** A reader selection on its way into a deck. `part` holds the words when it's less than whole verses. */
export type Passage = { label: string; ref: CardRef; verses: number; part?: string };

/** "Psalm 23:1" names one verse; "John 3:16-18" and "John 3:3, 5" don't. */
const singleVerseLabel = (front: string) => /:\s*\d+\s*$/.test(front);

/**
 * Whether the deck already holds this passage: a card starting on the same
 * verse with the same span. Single verses match on the reference alone, so the
 * starter deck's "Psalm 23:1" still counts against the reader's "Psalms 23:1".
 * Part of a verse only matches a card with those same words.
 */
export function hasPassage(deck: Deck, p: Passage): boolean {
  return deck.cards.some(
    (c) =>
      !!c.ref &&
      c.ref.bookId === p.ref.bookId &&
      c.ref.chapter === p.ref.chapter &&
      c.ref.verse === p.ref.verse &&
      (p.part != null
        ? c.front === p.label && c.back === p.part
        : c.front === p.label || (p.verses === 1 && singleVerseLabel(c.front))),
  );
}

export type DeckChoice = { deck: Deck; added: boolean };

/**
 * When a deck was last edited. Decks untouched since `updatedAt` arrived fall
 * back to their newest card (or creation), the best record they have.
 */
function editedAt(d: Deck): number {
  return d.updatedAt ?? d.cards.reduce((m, c) => Math.max(m, c.createdAt), d.createdAt);
}

/**
 * Decks worth offering for a verse: verse decks, plus any other deck that
 * already holds Scripture so it isn't stranded. Fact decks (Books of the Bible
 * and friends) stay out of the way. Most recently edited first.
 */
export function deckChoices(decks: Deck[], p: Passage | null): DeckChoice[] {
  return decks
    .filter((d) => d.kind === 'verse' || d.cards.some((c) => c.ref))
    .map((d) => ({ deck: d, added: p ? hasPassage(d, p) : false, at: editedAt(d) }))
    .sort((a, b) => b.at - a.at)
    .map(({ deck, added }) => ({ deck, added }));
}
