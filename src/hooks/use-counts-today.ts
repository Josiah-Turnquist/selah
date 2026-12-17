import { useFocusEffect } from 'expo-router';
import { useCallback } from 'react';
import { AppState } from 'react-native';

import { useActions } from '@/lib/store/store';

/**
 * Counts today toward the streak while a chapter or deck is open in front of
 * you: when its screen comes into focus, when the app comes back to it (a tab
 * can sit open for days), and each time `place` changes, for carrying on past
 * midnight.
 */
export function useCountsToday(open: boolean, place: string | number = '') {
  const { recordRead } = useActions();
  useFocusEffect(
    useCallback(() => {
      if (!open) return;
      recordRead();
      const sub = AppState.addEventListener('change', (s) => s === 'active' && recordRead());
      return () => sub.remove();
      // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [open, place, recordRead]),
  );
}
