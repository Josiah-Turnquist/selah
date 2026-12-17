import { requireNativeView, requireOptionalNativeModule } from 'expo';
import type { ComponentType, Ref } from 'react';
import type { ViewProps } from 'react-native';

/** A run of words, as offsets into each verse's text (end exclusive). */
export type WordRange = { verse: number; start: number; endVerse: number; end: number };

export type ScriptureBlock =
  | { type: 'verse'; verse: number; lines: { text: string; selah: boolean }[]; note?: 'open' | 'closed' }
  | { type: 'heading'; kind: 'section' | 'superscription' | 'divider'; text: string }
  | { type: 'note'; verse: number; text: string }
  | { type: 'compare'; verse: number; text: string };

/** `offset` is the character tapped, or -1 when the tap missed the words. */
export type ScriptureTap = { kind: 'verse' | 'marker' | 'note'; verse: number; offset?: number };

export type ScriptureTextRef = {
  select: (verse: number, start: number, endVerse: number, end: number) => Promise<void>;
  clearSelection: () => Promise<void>;
};

type Event<T> = (e: { nativeEvent: T }) => void;

export type ScriptureTextProps = ViewProps & {
  ref?: Ref<ScriptureTextRef>;
  blocks: ScriptureBlock[];
  /** Prose verses run together as paragraphs instead of one per line. */
  flow: boolean;
  scale: number;
  weight: string;
  palette: { text: string; textSecondary: string; textTertiary: string; accent: string; accentSoft: string; border: string };
  marks: (WordRange & { color: string })[];
  activeVerses: number[];
  /** Empty when the selection is cleared. */
  onSelection: Event<WordRange | Record<string, never>>;
  onTap: Event<ScriptureTap>;
  /** Each verse's distance from the top of the view. */
  onVerseTops: Event<{ tops: Record<string, number> }>;
};

/**
 * Null where the native side isn't there: Android, web, and iOS builds made
 * before it existed that are running a newer over-the-air update.
 */
export const ScriptureTextView: ComponentType<ScriptureTextProps> | null = requireOptionalNativeModule('ScriptureText')
  ? requireNativeView<ScriptureTextProps>('ScriptureText')
  : null;
