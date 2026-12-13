/**
 * Re-rank a best-first list so no single artist crowds the top: an item whose
 * artist already has `maxPerArtist` picks is pushed below every item that
 * still fits, in its original order. Nothing is dropped, only moved down.
 * Items with no artist are never held back.
 */
export function diversifyByArtist<T>(items: T[], artistOf: (item: T) => string | undefined, maxPerArtist = 2): T[] {
  const counts = new Map<string, number>();
  const kept: T[] = [];
  const overflow: T[] = [];
  for (const item of items) {
    const artist = artistOf(item);
    if (!artist) {
      kept.push(item);
      continue;
    }
    const count = counts.get(artist) ?? 0;
    if (count < maxPerArtist) {
      counts.set(artist, count + 1);
      kept.push(item);
    } else {
      overflow.push(item);
    }
  }
  return kept.concat(overflow);
}
