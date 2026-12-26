import { Request, RequestHandler, Response, NextFunction } from 'express';
import rateLimit from 'express-rate-limit';
import { Ratelimit } from '@upstash/ratelimit';
import { env } from '@config/env';
import { markRedisDown, redis, redisAvailable, redisEnabled } from '@config/redis';

function formatRetryAfter(seconds: number): string {
  if (seconds < 90) return `${seconds}s`;
  return `${Math.ceil(seconds / 60)} min`;
}

// express-rate-limit's standardHeaders sets RateLimit-Reset to seconds-until-reset already.
function retryAfterFrom(res: Response): number {
  const header = res.getHeader('RateLimit-Reset');
  const seconds = Number(header);
  return Number.isFinite(seconds) && seconds > 0 ? seconds : Math.ceil(env.RATE_LIMIT_WINDOW_MS / 1000);
}

/**
 * Keys the global limiter by authenticated user when possible, falling back
 * to IP for anonymous requests. A single shared per-IP bucket meant every
 * request from behind the same NAT/office network/mobile carrier CGNAT —
 * or just one signed-in user's browser firing several parallel calls per
 * page load — drew from the same budget as everyone else on that IP, so
 * one busy household could lock out every other visitor sharing it.
 *
 * This decodes the JWT payload locally rather than fully verifying it
 * (verification already happens downstream in authenticate/
 * optionalAuthenticate on routes that need it) — running the real
 * Supabase verification here too would add a network-ish check to every
 * single request just to pick a rate-limit bucket. A forged `sub` claim
 * can only misdirect which bucket the request counts against, not bypass
 * any actual authorization, so skipping verification for this purpose is
 * safe.
 */
export function getRateLimitIdentifier(req: Request): string {
  const authHeader = req.headers.authorization;
  if (authHeader?.startsWith('Bearer ')) {
    try {
      const payload = authHeader.slice(7).split('.')[1];
      const decoded = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
      if (typeof decoded.sub === 'string' && decoded.sub) {
        return `user:${decoded.sub}`;
      }
    } catch {
      // Malformed/expired token — fall through to IP-based keying below.
    }
  }
  return `ip:${req.ip || 'anonymous'}`;
}

/**
 * Upstash-backed limiter, used when Redis is configured; hands over to the
 * in-memory `fallback` while Redis is unreachable, so requests neither fail
 * nor go unlimited. Unlike
 * express-rate-limit's default in-memory store, this is shared across
 * every server instance and survives restarts/deploys — the actual reason
 * to reach for it over the in-memory version.
 */
function createUpstashLimiter(
  prefix: string,
  max: number,
  windowMs: number,
  message: string,
  fallback: RequestHandler,
  options?: { skip?: (req: Request) => boolean; getIdentifier?: (req: Request) => string }
) {
  const ratelimit = new Ratelimit({
    redis: redis!,
    limiter: Ratelimit.slidingWindow(max, `${windowMs} ms`),
    // Without a distinct prefix per limiter, @upstash/ratelimit defaults to
    // the same key namespace for every instance — globalLimiter and
    // authLimiter would silently share one counter per IP, so ordinary
    // browsing (which hits globalLimiter on every request) would burn
    // through authLimiter's much stricter budget too.
    prefix: `ratelimit:${prefix}`,
  });
  const getIdentifier = options?.getIdentifier ?? ((req: Request) => `ip:${req.ip || 'anonymous'}`);

  return async (req: Request, res: Response, next: NextFunction) => {
    if (options?.skip?.(req)) {
      next();
      return;
    }
    if (!redisAvailable()) {
      fallback(req, res, next);
      return;
    }
    const identifier = getIdentifier(req);
    let result;
    try {
      result = await ratelimit.limit(identifier);
    } catch (err) {
      markRedisDown(err);
      fallback(req, res, next);
      return;
    }
    const { success, limit, remaining, reset } = result;

    res.setHeader('RateLimit-Limit', limit.toString());
    res.setHeader('RateLimit-Remaining', remaining.toString());
    res.setHeader('RateLimit-Reset', reset.toString());

    if (!success) {
      const retryAfterSeconds = Math.max(1, Math.ceil((reset - Date.now()) / 1000));
      res.setHeader('Retry-After', retryAfterSeconds.toString());
      res.status(429).json({
        success: false,
        message: `${message} Try again in ${formatRetryAfter(retryAfterSeconds)}.`,
        retryAfterSeconds,
      });
      return;
    }
    next();
  };
}

const memoryGlobalLimiter = rateLimit({
  windowMs: env.RATE_LIMIT_WINDOW_MS,
  max: env.RATE_LIMIT_MAX,
  message: (req: Request, res: Response) => ({
    success: false,
    message: `Too many requests, please try again later. Try again in ${formatRetryAfter(retryAfterFrom(res))}.`,
  }),
  standardHeaders: true,
  legacyHeaders: false,
  // trust proxy is deliberately `true` (see app.ts); skip the lib's warning about it.
  validate: { trustProxy: false },
  skip: (req) => req.originalUrl.includes('/health'),
  keyGenerator: getRateLimitIdentifier,
});

/**
 * Global API Rate Limiter
 * Applied to all routes to prevent generic spam or DDoS.
 */
export const globalLimiter = redisEnabled
  ? createUpstashLimiter(
      'global',
      env.RATE_LIMIT_MAX,
      env.RATE_LIMIT_WINDOW_MS,
      'Too many requests, please try again later.',
      memoryGlobalLimiter,
      { skip: (req) => req.originalUrl.includes('/health'), getIdentifier: getRateLimitIdentifier }
    )
  : memoryGlobalLimiter;

/**
 * Strict Auth Rate Limiter
 * Applied to sensitive endpoints like /login and /signup to prevent brute force attacks.
 */
/**
 * Hourly per-user budget for routes that fan out into expensive upstream
 * calls (Gemini, bulk catalog matching). Must run after `authenticate`.
 */
export function userHourlyLimiter(prefix: string, max: number, message: string) {
  // A failed call (e.g. the screenshot reader busy, retried by the client) isn't usage.
  return hourlyLimiter(prefix, max, message, (req) => `user:${req.user?.id ?? req.ip}`, { skipFailedRequests: true });
}

function hourlyLimiter(
  prefix: string,
  max: number,
  message: string,
  getIdentifier: (req: Request) => string,
  { skipFailedRequests = false } = {}
) {
  const windowMs = 60 * 60 * 1000;
  const memoryLimiter = rateLimit({
    windowMs,
    max,
    message: (req: Request, res: Response) => ({
      success: false,
      message: `${message} Try again in ${formatRetryAfter(retryAfterFrom(res))}.`,
    }),
    standardHeaders: true,
    legacyHeaders: false,
    // trust proxy is deliberately `true` (see app.ts); skip the lib's warning about it.
    validate: { trustProxy: false },
    keyGenerator: getIdentifier,
    skipFailedRequests,
  });
  return redisEnabled ? createUpstashLimiter(prefix, max, windowMs, message, memoryLimiter, { getIdentifier }) : memoryLimiter;
}

export const aiLimiter = userHourlyLimiter('ai', env.AI_RATE_LIMIT_MAX, "You've generated a lot of AI playlists.");
export const importLimiter = userHourlyLimiter('import', env.IMPORT_RATE_LIMIT_MAX, 'Too many playlist imports.');
// Lyric translations and lyric searches call Gemini (a shared free quota); cached translations still count, cheaply.
export const lyricsLimiter = userHourlyLimiter('lyrics', 60, "You've translated and searched a lot of lyrics.");

/**
 * Reset codes sent to one email address, and tries at them. By address on top
 * of authLimiter, because a code is short and a caller can make up its IP
 * (`trust proxy` in app.ts).
 */
export const passwordResetLimiter = hourlyLimiter(
  'password-reset',
  10,
  'Too many tries for this email address.',
  // No address is longer, and every key stays in memory for an hour.
  (req) => `email:${String(req.body?.email).trim().toLowerCase().slice(0, 254)}`
);

const memoryAuthLimiter = rateLimit({
  windowMs: env.RATE_LIMIT_WINDOW_MS,
  max: env.AUTH_RATE_LIMIT_MAX,
  message: (req: Request, res: Response) => ({
    success: false,
    message: `Too many authentication attempts, please try again later. Try again in ${formatRetryAfter(retryAfterFrom(res))}.`,
  }),
  standardHeaders: true,
  legacyHeaders: false,
  // trust proxy is deliberately `true` (see app.ts); skip the lib's warning about it.
  validate: { trustProxy: false },
});

export const authLimiter = redisEnabled
  ? createUpstashLimiter(
      'auth',
      env.AUTH_RATE_LIMIT_MAX,
      env.RATE_LIMIT_WINDOW_MS,
      'Too many authentication attempts, please try again later.',
      memoryAuthLimiter
    )
  : memoryAuthLimiter;
