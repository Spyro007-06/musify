'use client';

/**
 * next/image loader with no server-side optimization (Vercel Hobby caps it):
 * picks the smallest size the source CDN already serves, so a 44px thumbnail
 * doesn't download a 500x500 cover. Also upgrades http artwork to https
 * (JioSaavn sometimes returns http, which an https page can't always load).
 */
export default function imageLoader({ src, width }: { src: string; width: number }): string {
  const url = src.replace(/^http:\/\//, 'https://');
  if (url.includes('saavncdn.com')) {
    // next/image asks in steps (…64, 96, 128, 256, 384…): a 56px thumbnail on
    // a ~2.6x phone screen asks for 256, which 150x150 covers fine.
    const size = width <= 64 ? 50 : width <= 256 ? 150 : 500;
    return url.replace(/\b(50x50|150x150|500x500)\b/, `${size}x${size}`);
  }
  if (url.startsWith('https://images.unsplash.com/')) {
    const u = new URL(url);
    u.searchParams.set('w', String(width));
    return u.toString();
  }
  return url;
}

/**
 * False for what can't be shown as a cover: next/image throws (crashing the
 * whole page) on anything that isn't an absolute URL or root-relative path, and
 * JioSaavn occasionally returns junk like an HTML error page as an image URL.
 * (data: URLs are legit — uploaded avatars are stored that way.)
 * Also false for JioSaavn's stand-ins for a missing photo
 * (e.g. _i/3.0/artist-default-music.png), a nearly white square.
 */
export function isUsableImage(src?: string | null): src is string {
  return !!src && /^(\/|https?:\/\/|data:image\/)/.test(src) && !/jiosaavn\.com\/_i\/3\.0\/[^/]*default/.test(src);
}
