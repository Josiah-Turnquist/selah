import { router, useLocalSearchParams } from 'expo-router';

import { Reader } from '@/components/reader';

/** The reader opened from somewhere else (a plan, a note, search), with a way back. */
export default function ReaderScreen() {
  const { bookId, chapter, v } = useLocalSearchParams<{ bookId: string; chapter: string; v?: string }>();
  return (
    <Reader
      bookId={parseInt(bookId, 10)}
      chapter={parseInt(chapter, 10)}
      targetVerse={v ? parseInt(v, 10) : null}
      onNavigate={(b, c) => router.replace(`/reader/${b}/${c}`)}
      onBack={() => router.back()}
    />
  );
}
