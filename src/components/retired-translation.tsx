import AsyncStorage from '@react-native-async-storage/async-storage';
import { useEffect } from 'react';

import { ThemedText } from '@/components/themed-text';
import { Button } from '@/components/ui/primitives';
import { Sheet } from '@/components/ui/sheet';
import { cachePrefix, getVerseText } from '@/lib/bible/bolls';
import { RETIRED, translationName } from '@/lib/bible/translations';
import { useActions, useData } from '@/lib/store/store';

/** What bolls.life now serves in place of every NIV verse. */
const NIV_NOTICE = 'Biblica, Inc. has prohibited me from using the NIV';

/** "John 3:16-18, 20" → [16, 17, 18, 20] */
function versesIn(label: string): number[] {
  return (label.split(':').pop() ?? '').split(',').flatMap((run) => {
    const [from, to = from] = run.split('-').map((n) => parseInt(n, 10));
    return Array.from({ length: to - from + 1 }, (_, i) => from + i);
  });
}

/**
 * Cleans up after a translation the app can no longer offer: tells its readers
 * once, drops its downloaded chapters, and refills any memory cards that were
 * saved holding the publisher notice instead of the verse.
 */
export function RetiredTranslation() {
  const data = useData();
  const actions = useActions();
  const retired = data.settings.retiredTranslation;
  const replacement = retired ? RETIRED[retired] : undefined;

  useEffect(() => {
    if (!retired) return;
    AsyncStorage.getAllKeys()
      .then((keys) => AsyncStorage.multiRemove(keys.filter((k) => k.startsWith(cachePrefix(retired)))))
      .catch(() => {});
  }, [retired]);

  useEffect(() => {
    (async () => {
      for (const deck of data.decks) {
        for (const { id, front, back, ref } of deck.cards) {
          if (!ref || !back.startsWith(NIV_NOTICE)) continue;
          const texts: string[] = [];
          for (const v of versesIn(front)) texts.push(await getVerseText(RETIRED.NIV, ref.bookId, ref.chapter, v));
          const verse = texts.filter(Boolean).join(' ');
          if (verse) actions.updateCard(deck.id, id, { back: verse });
        }
      }
    })().catch(() => {}); // offline: try again next launch
    // Once per launch is enough.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  if (!retired || !replacement) return null;
  return (
    <Sheet visible onClose={actions.dismissRetiredTranslation} title={`The ${retired} is no longer available`}>
      <ThemedText type="body" themeColor="textSecondary">
        The service Selah gets its Bible text from can’t offer the {retired} anymore. In its place you’ll now see the{' '}
        {translationName(replacement)} ({replacement}), a modern translation that’s just as easy to read.
      </ThemedText>
      <ThemedText type="body" themeColor="textSecondary">
        Your highlights, notes and decks are all still here. You can pick a different translation any time.
      </ThemedText>
      <Button title="Got it" onPress={actions.dismissRetiredTranslation} />
    </Sheet>
  );
}
