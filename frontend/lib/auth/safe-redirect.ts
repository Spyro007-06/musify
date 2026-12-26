// Made up: a value that still has this origin brought no site of its own.
const BASE = 'https://app.invalid';

/** `value` if it is a path inside the app, otherwise home. For paths from outside: `redirect` on the login page, a link that opens the running app. */
export const safeRedirect = (value: string | null): string => {
  try {
    const { origin, pathname, search, hash } = new URL(value || '/home', BASE);
    // The origin alone is not enough: '/.//other.site' keeps it, but its path '//other.site' is another site.
    if (origin === BASE && /^\/(?!\/)/.test(pathname)) return pathname + search + hash;
  } catch {
    // Not an address at all.
  }
  return '/home';
};

/** Self-check: `node --experimental-strip-types lib/auth/safe-redirect.ts` */
if (typeof process !== 'undefined' && process.argv?.[1]?.endsWith('safe-redirect.ts')) {
  const check = (value: string | null, expected: string) => {
    const got = safeRedirect(value);
    if (got !== expected) throw new Error(`safe-redirect self-check failed: ${value} gave ${got}`);
  };
  for (const path of ['/library/downloads', '/discover', '/share?url=https%3A%2F%2Fmusic.example%2Flist%3Fa%3D1%26b%3D2', '/search?q=a%20b#top']) check(path, path);
  for (const value of [null, '', 'http://[', 'https://other.site/', 'http:other.site', '//other.site', '/\\other.site', '/.//other.site', 'blob:https://app.invalid/x', 'javascript:void(0)', ' java\nscript:void(0)']) check(value, '/home');
  console.log('safe-redirect self-check passed');
}
