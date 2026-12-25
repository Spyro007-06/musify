export const JIOSAAVN_API = 'https://www.jiosaavn.com/api.php';

/**
 * Wraps fetch so calls to JioSaavn's api.php go to the Mumbai relay
 * (frontend/app/saavn/route.ts) instead; everything else is untouched.
 * JioSaavn serves a smaller catalog outside India, and this backend runs in
 * Singapore. jiosaavn-sdk fetches that one fixed URL through the global
 * fetch with no option to change it, hence wrapping fetch.
 */
export function viaSaavnProxy(realFetch: typeof fetch, proxyUrl: string, key?: string): typeof fetch {
  return (input, init) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
    if (!url.startsWith(`${JIOSAAVN_API}?`)) return realFetch(input, init);
    const headers = new Headers(init?.headers);
    if (key) headers.set('x-saavn-proxy-key', key);
    return realFetch(proxyUrl + url.slice(JIOSAAVN_API.length), { ...init, headers });
  };
}

/**
 * Removes the similar artists' bios from JioSaavn's artist answers. They are
 * plain text, but jiosaavn-sdk 1.0.0 runs JSON.parse on them, so a single one
 * failed the whole artist. Nothing here uses them.
 * SDK 1.1.x copes by itself, but needs ~7x the CPU per song to decrypt audio
 * links, which Render's free instance (0.1 CPU) can't spare.
 */
export function withoutSimilarBios(realFetch: typeof fetch): typeof fetch {
  return async (input, init) => {
    const res = await realFetch(input, init);
    if (!String(input).startsWith(`${JIOSAAVN_API}?__call=artist.getArtistPageDetails&`)) return res;
    const artist: any = await res.json();
    for (const similar of artist?.similarArtists ?? []) delete similar.bio;
    return Response.json(artist, { status: res.status });
  };
}
