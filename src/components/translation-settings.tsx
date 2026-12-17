import { ArrowDownToLine, Check, ChevronRight, Pause } from 'lucide-react-native';
import { useEffect, useState } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';

import { ThemedText } from '@/components/themed-text';
import { TranslationSheet } from '@/components/translation-sheet';
import { Card, IconButton } from '@/components/ui/primitives';
import { ProgressRing } from '@/components/ui/progress';
import { useToast } from '@/components/ui/toast';
import { Spacing } from '@/constants/theme';
import { countSaved, pauseDownload, percentSaved, startDownload, useOffline } from '@/lib/bible/offline';
import { shortlist, translationName } from '@/lib/bible/translations';
import { useActions, useData } from '@/lib/store/store';
import { useTheme } from '@/hooks/use-theme';

/** The translations you actually use: tap one to read it, or save it for offline. */
export function TranslationSettings() {
  const { settings } = useData();
  const { setTranslation } = useActions();
  const theme = useTheme();
  const { saved, downloads } = useOffline();
  const [showAll, setShowAll] = useState(false);

  useEffect(() => {
    countSaved();
  }, []);

  // Rows hold still while you're here: choosing one moves the check mark, not the
  // list. Only a translation that wasn't listed yet is added, at the top if it's
  // the one just chosen.
  const [rows, setRows] = useState<string[]>([]);
  const missing = shortlist(settings, saved ?? {}, (t) => t in downloads || percentSaved(saved?.[t] ?? 0) === 100).filter(
    (t) => !rows.includes(t),
  );
  if (missing.length > 0) {
    const chosen = missing.filter((t) => t === settings.translation);
    setRows([...chosen, ...rows, ...missing.filter((t) => t !== settings.translation)]);
  }

  return (
    <>
      <Card padded={false}>
        {rows.map((t) => (
          <View key={t} style={[styles.row, styles.divider, { borderBottomColor: theme.border }]}>
            <TranslationRow
              short={t}
              active={t === settings.translation}
              percent={saved ? percentSaved(saved[t] ?? 0) : null}
              download={downloads[t]}
              onSelect={() => setTranslation(t)}
            />
          </View>
        ))}
        <Pressable
          onPress={() => setShowAll(true)}
          accessibilityRole="button"
          style={({ pressed }) => [styles.row, styles.all, pressed && { opacity: 0.6 }]}>
          <ThemedText type="small" themeColor="textSecondary" style={styles.flex}>
            All translations
          </ThemedText>
          <ChevronRight size={18} color={theme.textSecondary} style={styles.chevron} />
        </Pressable>
      </Card>
      <ThemedText type="caption" themeColor="textTertiary" style={styles.note}>
        Download any of these to read it without internet.
      </ThemedText>

      <TranslationSheet
        visible={showAll}
        onClose={() => setShowAll(false)}
        value={settings.translation}
        onSelect={setTranslation}
      />
    </>
  );
}

function TranslationRow({
  short,
  active,
  percent,
  download,
  onSelect,
}: {
  short: string;
  active: boolean;
  /** How much is on this device; null while that's being counted. */
  percent: number | null;
  download?: 'waiting' | 'running' | 'stopped';
  onSelect: () => void;
}) {
  const theme = useTheme();
  const toast = useToast();
  const name = translationName(short);
  const busy = download === 'waiting' || download === 'running';

  const status =
    download === 'running'
      ? `Downloading, ${percent ?? 0}%`
      : download === 'waiting'
        ? 'Up next'
        : download === 'stopped'
          ? `Stopped at ${percent ?? 0}%. Check your connection.`
          : percent === 100
            ? 'Available offline'
            : percent && percent >= 10 // less than that is just chapters you've read
              ? `${percent}% downloaded`
              : null;

  const start = async () => {
    // Settings may be long closed by the time this finishes.
    const result = await startDownload(short);
    if (result === 'done') toast(`${short} is available offline`);
    if (result === 'stopped') toast(`${short} didn’t finish downloading`);
  };

  return (
    <>
      <Pressable
        onPress={onSelect}
        accessibilityRole="button"
        accessibilityState={{ selected: active }}
        accessibilityLabel={status ? `${name}, ${status}` : name}
        style={({ pressed }) => [styles.select, pressed && { opacity: 0.6 }]}>
        <View style={styles.check}>{active ? <Check size={18} color={theme.accent} /> : null}</View>
        <ThemedText type="h3" style={styles.short}>
          {short}
        </ThemedText>
        <View style={styles.flex}>
          <ThemedText type="small" themeColor="textSecondary" numberOfLines={1}>
            {name}
          </ThemedText>
          {status ? (
            <ThemedText type="caption" themeColor="textTertiary">
              {status}
            </ThemedText>
          ) : null}
        </View>
      </Pressable>
      {busy ? (
        <Pressable
          onPress={() => pauseDownload(short)}
          hitSlop={8}
          accessibilityRole="button"
          accessibilityLabel={`Pause downloading ${name}`}
          style={styles.progress}>
          <ProgressRing value={(percent ?? 0) / 100} size={24} stroke={2.5}>
            <Pause size={10} color={theme.textSecondary} fill={theme.textSecondary} />
          </ProgressRing>
        </Pressable>
      ) : percent === null || percent === 100 ? null : (
        <IconButton
          icon={ArrowDownToLine}
          size={36}
          color="textSecondary"
          onPress={start}
          accessibilityLabel={`Download ${name} for offline reading`}
        />
      )}
    </>
  );
}

const styles = StyleSheet.create({
  flex: { flex: 1 },
  row: { flexDirection: 'row', alignItems: 'center', minHeight: 56, paddingRight: Spacing.three },
  divider: { borderBottomWidth: StyleSheet.hairlineWidth },
  all: { paddingLeft: Spacing.three + 18 + Spacing.two },
  chevron: { marginRight: 9 }, // centred under the download arrows
  select: { flex: 1, flexDirection: 'row', alignItems: 'center', paddingVertical: Spacing.two, paddingLeft: Spacing.three },
  check: { width: 18, marginRight: Spacing.two },
  short: { width: 64 },
  progress: { width: 36, height: 36, alignItems: 'center', justifyContent: 'center' },
  note: { marginTop: 6 },
});
