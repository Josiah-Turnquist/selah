/**
 * Offline download: sweep every chapter of a translation through the existing
 * getChapter() cache (memory → AsyncStorage → network), so reading offline is
 * just "everything is cached". A sweep skips what's already saved, so pausing,
 * relaunching or re-running all resume for free.
 *
 * Downloads belong to the app rather than a screen: they carry on while you read,
 * one translation at a time to stay polite to Bolls' free API.
 */

import AsyncStorage from '@react-native-async-storage/async-storage';
import { useSyncExternalStore } from 'react';

import { BOOKS } from './books';
import { cachePrefix, getChapter, translationOfKey } from './bolls';

export const TOTAL_CHAPTERS = BOOKS.reduce((n, b) => n + b.chapters, 0); // 1,189

const WORKERS = 4;
/** This many chapters failing in a row means there's no connection, so stop. */
const GIVE_UP_AFTER = 8;

export type Offline = {
  /** Chapters on this device per translation; null until they've been counted. */
  saved: Record<string, number> | null;
  /** Downloads under way, and any that stopped before finishing. */
  downloads: Record<string, 'waiting' | 'running' | 'stopped'>;
};

let offline: Offline = { saved: null, downloads: {} };
const listeners = new Set<() => void>();

function publish(next: Partial<Offline>) {
  offline = { ...offline, ...next };
  listeners.forEach((l) => l());
}
const setSaved = (translation: string, n: number) => publish({ saved: { ...offline.saved, [translation]: n } });
function setDownload(translation: string, status: Offline['downloads'][string] | null) {
  const downloads = { ...offline.downloads };
  if (status) downloads[translation] = status;
  else delete downloads[translation];
  publish({ downloads });
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => void listeners.delete(listener);
}
const snapshot = () => offline;
export const useOffline = () => useSyncExternalStore(subscribe, snapshot, snapshot);

/** Count what's on the device, for every translation at once. */
export async function countSaved(): Promise<void> {
  const saved: Record<string, number> = {};
  try {
    for (const key of await AsyncStorage.getAllKeys()) {
      const t = translationOfKey(key);
      if (t) saved[t] = (saved[t] ?? 0) + 1;
    }
  } catch {
    // Unreadable: show nothing as saved. A download works it out again.
  }
  publish({ saved });
}

type Job = { cancelled: boolean };
const jobs = new Map<string, Job>();
let queue: Promise<unknown> = Promise.resolve();

/** Resolves to how it ended: all of it saved, paused by the user, or stopped short. */
export function startDownload(translation: string): Promise<'done' | 'paused' | 'stopped'> {
  const job: Job = { cancelled: false };
  jobs.set(translation, job);
  setDownload(translation, 'waiting');

  const run = queue.then(async () => {
    if (job.cancelled) return 'paused';
    setDownload(translation, 'running');
    const complete = await sweep(translation, job).catch(() => false);
    if (job.cancelled) return 'paused';
    jobs.delete(translation);
    setDownload(translation, complete ? null : 'stopped');
    return complete ? 'done' : 'stopped';
  });
  queue = run;
  return run;
}

export function pauseDownload(translation: string) {
  const job = jobs.get(translation);
  if (!job) return;
  job.cancelled = true;
  jobs.delete(translation);
  setDownload(translation, null);
}

/** Fetch every chapter that isn't saved yet. True when the whole Bible is there. */
async function sweep(translation: string, job: Job): Promise<boolean> {
  const prefix = cachePrefix(translation);
  const have = new Set((await AsyncStorage.getAllKeys()).filter((k) => k.startsWith(prefix)));
  const todo: { bookId: number; chapter: number }[] = [];
  for (const b of BOOKS) {
    for (let ch = 1; ch <= b.chapters; ch++) {
      if (!have.has(`${prefix}${b.id}:${ch}`)) todo.push({ bookId: b.id, chapter: ch });
    }
  }

  let saved = TOTAL_CHAPTERS - todo.length;
  let next = 0;
  let missesInARow = 0;
  const worker = async () => {
    while (!job.cancelled && missesInARow < GIVE_UP_AFTER && next < todo.length) {
      const { bookId, chapter } = todo[next++];
      try {
        await getChapter(translation, bookId, chapter);
        missesInARow = 0;
        // Only whole percents show, so only those are worth a render.
        if (percentSaved(++saved) !== percentSaved(saved - 1)) setSaved(translation, saved);
      } catch {
        missesInARow++;
      }
    }
  };
  await Promise.all(Array.from({ length: WORKERS }, worker));
  setSaved(translation, saved);
  return saved >= TOTAL_CHAPTERS;
}

/** Rounded down, so 100 really means all of it. */
export const percentSaved = (chapters: number) => Math.min(100, Math.floor((chapters / TOTAL_CHAPTERS) * 100));
