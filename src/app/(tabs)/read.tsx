import { Reader } from '@/components/reader';
import { useActions, useData } from '@/lib/store/store';

/**
 * The Read tab: always the chapter you last had open, wherever you opened it.
 * Moving around in here just moves that place.
 */
export default function ReadScreen() {
  const { lastRead } = useData();
  const { setLastRead } = useActions();
  return <Reader bookId={lastRead?.bookId ?? 43} chapter={lastRead?.chapter ?? 1} onNavigate={setLastRead} />;
}
