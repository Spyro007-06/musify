import { Redis } from '@upstash/redis';
import { env } from './env';
import { logger } from '@utils/logger';

export const redisEnabled = Boolean(env.UPSTASH_REDIS_REST_URL && env.UPSTASH_REDIS_REST_TOKEN);

/**
 * Upstash Redis is entirely opt-in — with no UPSTASH_REDIS_REST_URL/TOKEN
 * set, `redis` is null and callers (rate limiter, Saavn cache) fall back to
 * in-memory, per-instance limiting and caching.
 */
export const redis = redisEnabled
  ? new Redis({
      url: env.UPSTASH_REDIS_REST_URL!,
      token: env.UPSTASH_REDIS_REST_TOKEN!,
      // The defaults (5 retries, no timeout) held every caller for ~5s when Redis was gone.
      retry: { retries: 1, backoff: () => 100 },
      signal: () => AbortSignal.timeout(1500),
    })
  : null;

const REDIS_COOLDOWN_MS = 30_000;
let downUntil = 0;

/** False without Redis, and for 30s after it failed: callers then use their in-memory fallback right away. */
export function redisAvailable(): boolean {
  return redisEnabled && Date.now() >= downUntil;
}

/** Call when a Redis read fails. Logs once per cooldown, not once per caller. */
export function markRedisDown(err: unknown): void {
  if (redisAvailable()) logger.warn('Redis is unreachable, using in-memory fallbacks for 30s:', err);
  downUntil = Date.now() + REDIS_COOLDOWN_MS;
}

if (redisEnabled) {
  logger.info('Upstash Redis configured — distributed rate limiting and Saavn response caching enabled.');
} else {
  logger.info('UPSTASH_REDIS_REST_URL/TOKEN not set — rate limiting and response caching are in-memory (per-instance).');
}
