import { markRedisDown, redis, redisAvailable } from '@config/redis';
import { logger } from './logger';

// Without Redis, an in-process cache instead of none: on a single server it
// still skips repeat upstream calls (each JioSaavn round trip is seconds).
// Holds the promise, so concurrent callers share one in-flight call.
// ponytail: per-instance and capped at MEMORY_MAX_KEYS (oldest dropped first);
// set UPSTASH_REDIS_REST_URL/TOKEN for a cache shared across instances.
const MEMORY_MAX_KEYS = 500;
const memory = new Map<string, { value: Promise<unknown>; expires: number }>();

function withMemoryCache<T>(key: string, ttlSeconds: number, fn: () => Promise<T>): Promise<T> {
  const hit = memory.get(key);
  if (hit && hit.expires > Date.now()) return hit.value as Promise<T>;

  const value = fn();
  memory.delete(key); // re-insert at the end, so Map order is oldest-first
  memory.set(key, { value, expires: Date.now() + ttlSeconds * 1000 });
  if (memory.size > MEMORY_MAX_KEYS) memory.delete(memory.keys().next().value!);
  // A failure isn't cached: the next call tries again.
  value.catch(() => {
    if (memory.get(key)?.value === value) memory.delete(key);
  });
  return value;
}

// Songs live apart from the answers above: one library holds hundreds of them, which would push those out.
// About 1.5 kB each, so under 15 MB when full.
const MEMORY_MAX_SONGS = 5000;
const songs = new Map<string, { song: unknown; expires: number }>();

// With Redis: calls still running, so requests at the same moment (an artist page sends four) share one too.
const running = new Map<string, Promise<unknown>>();

/** Empties the in-memory fallback (tests start each case cold). */
export function clearMemoryCache(): void {
  memory.clear();
  songs.clear();
}

/**
 * Cache-aside wrapper for expensive/external calls. Uses Redis when it's
 * configured and reachable, an in-process cache otherwise.
 */
export async function withCache<T>(
  key: string,
  ttlSeconds: number,
  fn: () => Promise<T>
): Promise<T> {
  if (!redisAvailable()) return withMemoryCache(key, ttlSeconds, fn);

  try {
    const cached = await redis!.get<T>(key);
    if (cached !== null) return cached;
  } catch (err) {
    markRedisDown(err);
    return withMemoryCache(key, ttlSeconds, fn);
  }

  const shared = running.get(key);
  if (shared) return shared as Promise<T>;
  const call = fn();
  running.set(key, call);
  try {
    const result = await call;
    redis!.set(key, result, { ex: ttlSeconds }).catch((err) => {
      logger.warn(`Redis cache write failed for "${key}":`, err);
    });
    return result;
  } finally {
    running.delete(key);
  }
}

/**
 * withCache for songs, which are asked for in lists: each is kept under its own id, and `fetchSongs` only gets the ids
 * that aren't. Answers in the order of `ids`, leaving out what doesn't exist. The songs are shared: copy before changing.
 */
export async function withSongCache<T extends { id: string }>(
  ids: string[],
  ttlSeconds: number,
  fetchSongs: (ids: string[]) => Promise<T[]>
): Promise<T[]> {
  const now = Date.now();
  const found = new Map<string, T>();
  const keep = (song: T) => {
    found.set(song.id, song);
    songs.delete(song.id); // re-insert at the end, as above
    songs.set(song.id, { song, expires: now + ttlSeconds * 1000 });
    if (songs.size > MEMORY_MAX_SONGS) songs.delete(songs.keys().next().value!);
  };
  const missing = () => [...new Set(ids)].filter((id) => !found.has(id));

  for (const id of ids) {
    const hit = songs.get(id);
    if (hit && hit.expires > now) found.set(id, hit.song as T);
  }
  if (missing().length > 0 && redisAvailable()) {
    try {
      const hits = await redis!.mget<(T | null)[]>(missing().map((id) => `saavn:track:${id}`));
      for (const song of hits) if (song) keep(song);
    } catch (err) {
      markRedisDown(err);
    }
  }
  if (missing().length > 0) {
    const fetched = await fetchSongs(missing());
    fetched.forEach(keep);
    if (redisAvailable()) {
      for (const song of fetched) {
        redis!.set(`saavn:track:${song.id}`, song, { ex: ttlSeconds }).catch((err) => {
          logger.warn(`Redis cache write failed for track "${song.id}":`, err);
        });
      }
    }
  }
  return ids.map((id) => found.get(id)).filter((song): song is T => song !== undefined);
}
