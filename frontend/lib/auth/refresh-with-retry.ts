// The backend (Render free tier) sleeps when idle, and every request through
// Vercel 502s for the ~30-50s it takes to wake. Keep the splash up and retry
// instead of dropping a still-valid session onto the login page.
const REFRESH_RETRY_DELAYS_MS = [2000, 4000, 8000, 15000, 30000]; // ~60s total
const OFFLINE_RETRY_MS = 5000;
// A shorter drop stays behind the splash, and a normal start is done before this.
const CHECK_SITE_AFTER_MS = 1000;
const SITE_ANSWER_MS = 4000; // as patient with a slow connection as public/sw.js

const statusOf = (err: unknown) => (err as { status?: number } | null)?.status ?? 0; // 0: no answer at all

/** The backend itself said no (4xx): there is no session to renew. */
export const isAuthRejection = (err: unknown) => statusOf(err) >= 400 && statusOf(err) < 500;

/**
 * navigator.onLine stays true on Wi-Fi without internet, so this asks the site
 * for a small file, which it serves even while the backend sleeps. Any answer
 * counts. HEAD, because the service worker answers GETs from its saved copies.
 */
const isSiteReachable = () =>
  Promise.race([
    fetch('/icons/icon-192.png', { method: 'HEAD', cache: 'no-store' }).then(() => true, () => false),
    new Promise<boolean>((resolve) => setTimeout(resolve, SITE_ANSWER_MS, false)),
  ]);

/** Waits, but no longer than until the connection comes back. */
const waitOrOnline = (ms: number) =>
  new Promise<void>((resolve) => {
    const done = () => {
      clearTimeout(timer);
      window.removeEventListener('online', done);
      resolve();
    };
    const timer = setTimeout(done, ms);
    window.addEventListener('online', done);
  });

/**
 * Renews the session when the app starts. If the site can't be reached it calls
 * `onOffline` and, from then on, keeps trying until the backend says yes or no.
 */
export async function refreshWithRetry<T>(refresh: () => Promise<T>, isMounted: () => boolean, onOffline: () => void): Promise<T> {
  let offline = false;
  const checkSite = async () => {
    if (await isSiteReachable()) return;
    offline = true;
    onOffline();
  };

  for (let attempt = 0; ; attempt++) {
    // Alongside the refresh, which can hang for minutes on a dead connection.
    const siteCheck = setTimeout(checkSite, CHECK_SITE_AFTER_MS);
    try {
      const session = await refresh();
      clearTimeout(siteCheck);
      return session;
    } catch (err) {
      const answered = statusOf(err) > 0;
      if (answered) clearTimeout(siteCheck); // even a 502 came through the site
      if (isAuthRejection(err) || !isMounted()) throw err;
      if (!offline && attempt >= REFRESH_RETRY_DELAYS_MS.length) {
        if (!answered) await checkSite(); // the connection may have dropped since the last try
        if (!offline) throw err;
      }
      await waitOrOnline(offline ? OFFLINE_RETRY_MS : REFRESH_RETRY_DELAYS_MS[attempt]);
    }
  }
}

/** Self-check: `node --experimental-strip-types lib/auth/refresh-with-retry.ts` */
if (typeof process !== 'undefined' && process.argv?.[1]?.endsWith('refresh-with-retry.ts')) {
  type Timer = { at: number; run: () => void };
  let now = 0;
  let timers: Timer[] = [];
  let siteUp: (s: number) => boolean = () => true;
  // A clock that jumps from timer to timer, so minutes of retries run at once.
  Object.assign(globalThis, {
    window: new EventTarget(),
    setTimeout: (run: (...args: unknown[]) => void, ms: number, ...args: unknown[]) => {
      const timer = { at: now + ms, run: () => run(...args) };
      timers.push(timer);
      return timer;
    },
    clearTimeout: (timer: Timer) => void (timers = timers.filter((t) => t !== timer)),
    fetch: async () => {
      if (!siteUp(now / 1000)) throw new TypeError('Failed to fetch');
    },
  });

  /** Plays one start: what a refresh and the site answer at each second ('hang': nothing, ever). */
  const start = async (answer: (s: number) => number | 'hang', site: (s: number) => boolean, onlineAt = Infinity) => {
    now = 0;
    siteUp = site;
    timers = [{ at: onlineAt * 1000, run: () => window.dispatchEvent(new Event('online')) }];
    const result = { tries: [] as number[], offlineAt: 0, end: 'trying' };
    const refresh = async () => {
      result.tries.push(now / 1000);
      const status = answer(now / 1000);
      if (status === 'hang') await new Promise(() => {});
      if (status !== 200) throw { status };
    };
    refreshWithRetry(refresh, () => true, () => (result.offlineAt ||= now / 1000)).then(
      () => (result.end = 'signed in'),
      () => (result.end = 'gave up')
    );
    for (;;) {
      await new Promise((r) => setImmediate(r));
      const next = timers.sort((a, b) => a.at - b.at).shift();
      if (!next || next.at > 300_000) return result;
      now = next.at;
      next.run();
    }
  };
  const check = (ok: boolean, what: string) => {
    if (!ok) throw new Error(`refresh-with-retry self-check failed: ${what}`);
  };

  (async () => {
    const asleep = await start(() => 502, () => true);
    check(asleep.tries.join() === '0,2,6,14,29,59' && asleep.end === 'gave up' && !asleep.offlineAt, 'a sleeping backend: the same tries as ever');
    const none = await start(() => 0, () => false);
    check(none.offlineAt === 1 && none.end === 'trying', 'no connection: offline after a second, never gives up');
    check((await start(() => 'hang', () => false)).offlineAt === 1, 'a refresh that hangs: still offline after a second');
    check(!(await start(() => 'hang', () => true)).offlineAt, 'a backend that hangs is not offline');
    const back = await start((s) => (s < 100 ? 0 : 200), (s) => s >= 100, 100);
    check(back.end === 'signed in' && back.tries.at(-1) === 100, 'renews at once when the connection comes back');
    const wakes = await start((s) => (s < 100 ? 0 : s < 200 ? 502 : 200), (s) => s >= 100);
    check(wakes.end === 'signed in' && wakes.tries.at(-1)! <= 205, 'the backend wakes long after the connection is back');
    const refused = await start((s) => (s < 100 ? 0 : 401), (s) => s >= 100);
    check(refused.end === 'gave up' && refused.tries.at(-1)! <= 105, 'refused once the connection is back');
    check((await start(() => 401, () => true)).tries.length === 1, 'refused: asked once');
    const dropped = await start((s) => (s < 40 ? 502 : 0), (s) => s < 40);
    check(dropped.offlineAt === 59 && dropped.end === 'trying', 'the connection drops before the last try');
    console.log('refresh-with-retry self-check passed');
  })();
}
