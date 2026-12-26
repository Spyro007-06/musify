import { useSyncExternalStore } from 'react';

// A phone keeps the app in memory for days, so coming back to it after this
// long counts as opening it again.
const REOPEN_AFTER_MS = 30 * 60 * 1000;

const drawSeed = () => Math.floor(Math.random() * 2 ** 32);

// Drawn once per app open: the home screen comes out different each time the
// app is opened, but holds still while you move around in it.
let seed = drawSeed();
let opens = 1;
let hiddenAt = Infinity;

if (typeof document !== 'undefined') {
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      hiddenAt = Date.now();
    } else if (Date.now() - hiddenAt >= REOPEN_AFTER_MS) {
      seed = drawSeed();
      opens += 1;
    }
  });
}

// Runs after the listener above (same target, added later), so it sees the new count.
function subscribe(onChange: () => void) {
  document.addEventListener('visibilitychange', onChange);
  return () => document.removeEventListener('visibilitychange', onChange);
}

/** How many times the app has been opened, to redraw a screen for each. 0 in the server render, which can't know this open's seed. */
export function useAppOpens(): number {
  return useSyncExternalStore(subscribe, () => opens, () => 0);
}

/** Where a key falls this session: FNV-1a over the seed, then murmur3's finalizer so similar keys land far apart. */
function rank(key: string): number {
  let h = seed;
  for (let i = 0; i < key.length; i++) h = Math.imul(h ^ key.charCodeAt(i), 0x01000193);
  h = Math.imul(h ^ (h >>> 16), 0x85ebca6b);
  h = Math.imul(h ^ (h >>> 13), 0xc2b2ae35);
  return (h ^ (h >>> 16)) >>> 0;
}

/**
 * Shuffles the same way for the whole session. Items are placed by their own
 * key, so liking or playing a song doesn't reorder the rest of a row.
 */
export function sessionShuffle<T extends { id: string }>(items: readonly T[]): T[];
export function sessionShuffle<T>(items: readonly T[], keyOf: (item: T) => string): T[];
export function sessionShuffle<T>(items: readonly T[], keyOf = (item: T) => (item as { id: string }).id): T[] {
  return items
    .map((item) => ({ item, at: rank(keyOf(item)) }))
    .sort((a, b) => a.at - b.at)
    .map(({ item }) => item);
}
