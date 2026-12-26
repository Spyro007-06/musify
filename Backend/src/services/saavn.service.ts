import { SearchService, SongService, DiscoverService, ArtistService, AlbumService, PlaylistService } from 'jiosaavn-sdk';
import { logger } from '@utils/logger';
import { resilientCall } from '@utils/resilience';
import { SaavnUpstreamError } from '@utils/SaavnUpstreamError';
import { withCache } from '@utils/cache';
import { redis, redisEnabled } from '@config/redis';
import { dedupeById } from '@utils/dedupe';
import { env } from '@config/env';
import { viaSaavnProxy, withoutSimilarBios } from '@utils/saavnProxy';
import { unescapeHtml } from '@utils/unescapeHtml';
import { fixMojibake } from '@utils/fixMojibake';

// Route jiosaavn-sdk's requests through the Mumbai relay when configured
// (see utils/saavnProxy.ts for why). Installed once, before any SDK call.
if (env.SAAVN_PROXY_URL) {
  globalThis.fetch = viaSaavnProxy(globalThis.fetch, env.SAAVN_PROXY_URL, env.SAAVN_PROXY_KEY);
}
// Outside the relay's wrapper, so it sees the SDK's own URL.
globalThis.fetch = withoutSimilarBios(globalThis.fetch);

/**
 * Per-operation circuit breakers, so a burst of failures in one feature
 * (e.g. search) doesn't also fail-fast every other feature (track lookup,
 * artist pages, streaming) for the duration of that breaker's cooldown.
 * Cooldown/threshold config stays centralized in resilientCall/getBreaker
 * (resilience.ts) — only the breaker *name* (and therefore its state)
 * differs per call site here.
 */
const SAAVN_BREAKER = {
  SEARCH: 'jiosaavn:search', // searchSongs/Albums/Artists/Playlists — search, suggestions, genre/mood/vibe queries
  TRACK: 'jiosaavn:track', // getSongByIds — track lookup
  ARTIST: 'jiosaavn:artist', // getArtistById — artist profile, top tracks, albums, related artists
  STREAM: 'jiosaavn:stream', // the specific call backing playback — isolated from browsing a track's details
  CATALOG: 'jiosaavn:catalog', // charts, new releases, album lookup, playlist lookup
} as const;

/** "A, B, C and more": the artists appearing on the most tracks, like Spotify's playlist subtitles. */
export function topArtistsLine(tracks: { artists?: { name: string }[] }[], max = 3): string {
  const counts = new Map<string, number>();
  for (const t of tracks) {
    for (const a of t.artists || []) {
      if (a.name && a.name !== 'Unknown Artist') counts.set(a.name, (counts.get(a.name) || 0) + 1);
    }
  }
  const names = [...counts.entries()].sort((a, b) => b[1] - a[1]).slice(0, max).map(([name]) => name);
  if (names.length === 0) return '';
  return counts.size > max ? `${names.join(', ')} and more` : names.join(', ');
}

/**
 * Runs a batch of independent Saavn calls in parallel. If at least one
 * succeeds, returns the successful results (a partial failure among many
 * queries shouldn't fail the whole request). Only throws — as a classified
 * upstream failure — when every call in the batch failed, since that's the
 * signal the upstream itself is down rather than "no results for this
 * particular sub-query".
 */
async function allOrThrow<T>(promises: Promise<T>[], errorMessage: string): Promise<Awaited<T>[]> {
  if (promises.length === 0) return [];
  const settled = await Promise.allSettled(promises);
  const fulfilled: Awaited<T>[] = [];
  let firstFailureReason: unknown;
  for (const result of settled) {
    if (result.status === 'fulfilled') {
      fulfilled.push(result.value);
    } else if (firstFailureReason === undefined) {
      firstFailureReason = result.reason;
    }
  }
  if (fulfilled.length === 0) {
    throw new SaavnUpstreamError(errorMessage, firstFailureReason);
  }
  return fulfilled;
}

// Editorial playlists the app surfaces itself (home rows, top hits) must be
// a real listen, not a 5-song stub. Search results carry the count, so this
// costs no extra calls; a result without one is dropped.
const MIN_PLAYLIST_SONGS = 30;
const hasEnoughSongs = (p: any) => Number(p?.songCount) >= MIN_PLAYLIST_SONGS;

/**
 * JioSaavn's search results occasionally contain the exact same track twice
 * under different ids (seen live: three identical "Raga of Revenge /
 * Anirudh Ravichander / 2:11" rows for one search). Dedupe by id first (the
 * common case), then by a normalized title+artist+duration signature so a
 * different-id-but-identical-content duplicate doesn't slip through either.
 */
export class SaavnService {
  private static instance: SaavnService;
  private searchService = new SearchService();
  private songService = new SongService();
  private discoverService = new DiscoverService();
  private artistService = new ArtistService();
  private albumService = new AlbumService();
  private playlistService = new PlaylistService();

  private constructor() {
    logger.info('🎶 JioSaavn API Service initialized (zero configuration required)');
  }

  public static getInstance(): SaavnService {
    if (!SaavnService.instance) {
      SaavnService.instance = new SaavnService();
    }
    return SaavnService.instance;
  }

  // ─── Mappings ─────────────────────────────────────────────────────────────

  private mapTrack(item: any) {
    if (!item) return null;
    const artwork = item.image?.[item.image.length - 1]?.url || item.image?.[item.image.length - 1]?.link || null;
    const audioUrl = item.downloadUrl?.[item.downloadUrl.length - 1]?.url || item.downloadUrl?.[item.downloadUrl.length - 1]?.link || null;
    
    // Normalize artists structure
    let trackArtists: any[] = [];
    if (item.artists?.primary) {
      trackArtists = item.artists.primary.map((a: any) => ({ id: a.id, name: unescapeHtml(a.name) }));
    } else if (item.artists?.all) {
      trackArtists = item.artists.all.filter((a: any) => a.role === 'primary_artists' || a.role === 'singer').map((a: any) => ({ id: a.id, name: unescapeHtml(a.name) }));
    } else if (typeof item.primaryArtists === 'string') {
      trackArtists = item.primaryArtists.split(',').map((name: string) => ({
        id: name.trim().toLowerCase().replace(/\s+/g, '-'),
        name: unescapeHtml(name.trim())
      }));
    }

    // JioSaavn sometimes lists an artist with a blank name, which showed as ", Kabilan, …".
    trackArtists = trackArtists.filter((a) => a.name);
    if (trackArtists.length === 0) {
      trackArtists = [{ id: 'unknown-artist', name: 'Unknown Artist' }];
    }

    // Who you hear, for crediting listening stats: JioSaavn's "primary"
    // list mixes in composers and lyricists, often first ("Mithoon, Arijit
    // Singh" for Tum Hi Ho). The singers when it lists them, otherwise the
    // primary artists minus lyric-only credits.
    const roles = new Map<string, Set<string>>();
    for (const a of item.artists?.all ?? []) roles.set(a.id, (roles.get(a.id) ?? new Set()).add(a.role));
    const singers = [...roles].filter(([, r]) => r.has('singer')).map(([id]) => id);
    const lyricOnly = (id: string) => roles.get(id)?.has('lyricist') && !roles.get(id)?.has('music');
    const performerIds = singers.length > 0 ? singers : trackArtists.filter((a) => !lyricOnly(a.id)).map((a) => a.id);
    const names = new Map<string, string>((item.artists?.all ?? []).map((a: any) => [a.id, unescapeHtml(a.name)]));
    const photos = new Map<string, string | undefined>((item.artists?.all ?? []).map((a: any) => [a.id, a.image?.[a.image.length - 1]?.url]));
    const performers = performerIds.length > 0
      ? performerIds.map((id) => ({ id, name: names.get(id) ?? trackArtists.find((a) => a.id === id)?.name ?? '', image: photos.get(id) }))
      : trackArtists;

    return {
      id: item.id,
      title: unescapeHtml(item.name || item.title),
      duration: item.duration ? Math.round(Number(item.duration)) : 180,
      artwork,
      audioUrl,
      artists: trackArtists,
      performers,
      album: item.album ? {
        id: item.album.id,
        title: unescapeHtml(item.album.name || item.album.title || ''),
        artwork,
        releaseYear: item.year ? parseInt(String(item.year), 10) : undefined,
        type: 'album',
      } : undefined,
      playCount: item.playCount ? Number(item.playCount) : 0,
      genre: item.language || undefined,
      // undefined when the source didn't say (search results), so callers only skip on an explicit false.
      hasLyrics: typeof item.hasLyrics === 'boolean' ? item.hasLyrics : undefined,
    };
  }

  private mapAlbum(item: any) {
    if (!item) return null;
    // JioSaavn returns images in different formats depending on the endpoint
    let artwork: string | null = null;
    if (Array.isArray(item.image) && item.image.length > 0) {
      artwork = item.image[item.image.length - 1]?.url || item.image[item.image.length - 1]?.link || null;
    } else if (typeof item.image === 'string' && item.image) {
      artwork = item.image;
    }
    // Force 500x500 resolution if we got a URL
    if (artwork) {
      artwork = artwork.replace(/50x50|150x150/g, '500x500');
    }
    
    let albumArtist = { id: 'various-artists', name: 'Various Artists' };
    if (item.artists?.primary?.[0]) {
      albumArtist = { id: item.artists.primary[0].id, name: unescapeHtml(item.artists.primary[0].name) };
    } else if (item.artists?.[0]) {
      albumArtist = { id: item.artists[0].id, name: unescapeHtml(item.artists[0].name) };
    }

    return {
      id: item.id,
      title: unescapeHtml(item.name || item.title),
      artist: albumArtist,
      artwork,
      releaseYear: item.year ? parseInt(String(item.year), 10) : undefined,
      tracksCount: item.songCount ? Number(item.songCount) : 0,
      type: item.type || 'album',
      genre: item.language || undefined,
      tracks: item.songs ? dedupeById(item.songs.map((t: any) => this.mapTrack(t))) : []
    };
  }

  private mapArtist(item: any) {
    if (!item) return null;
    const image = item.image?.[item.image.length - 1]?.url || item.image?.[item.image.length - 1]?.link || null;
    
    // Parse followers count
    let followers = 0;
    if (item.followerCount) followers = parseInt(String(item.followerCount), 10);
    else if (item.fanCount) followers = parseInt(String(item.fanCount), 10);

    const name = unescapeHtml(item.name || '');

    // JioSaavn sends a bio as titled sections, for the few artists that have one.
    const sections: any[] = Array.isArray(item.bio) ? item.bio : [];
    const bio = sections
      .map((s) => ({ title: unescapeHtml(s?.title).trim(), text: unescapeHtml(s?.text).trim() }))
      .filter((s) => s.text)
      .map((s) => (s.title ? `${s.title}\n${s.text}` : s.text))
      .join('\n\n')
      .replace(/\r/g, '');

    return {
      id: item.id,
      name,
      image,
      followers: isNaN(followers) ? 0 : followers,
      isVerified: item.isVerified || false,
      genres: item.dominantLanguage ? [item.dominantLanguage] : [],
      bio: fixMojibake(bio) || `Official profile of ${name} on Musify.`
    };
  }

  // ─── Public API ───────────────────────────────────────────────────────────

  public async getTrendingTracks(languages?: string[], artists?: string[]): Promise<any[]> {
    const cacheKey = `saavn:trending:v2:${(languages || []).sort().join(',')}:${(artists || []).sort().join(',')}`;
    // 6 h window: the shuffled order stays put across visits within a day.
    return withCache(cacheKey, 21600, () => this.getTrendingTracksUncached(languages, artists));
  }

  /**
   * The songs on each language's chart playlists ("Tamil: India Superhits Top
   * 50", "Trending Tamil Songs"), which JioSaavn keeps current. A "<lang> hits"
   * song search holds only about 10-20 different songs, re-uploads aside: too
   * few for the home screen to look different twice.
   */
  private async getChartTracks(languages: string[]): Promise<any[]> {
    const lists = await allOrThrow(
      languages.flatMap((lang) =>
        [`${lang} top 50`, `trending ${lang}`, `latest ${lang}`].map(async (query) => {
          const found: any = await resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchPlaylists({ query, page: 0, limit: 10 }));
          const chart = (found?.results || []).find(hasEnoughSongs);
          return chart ? (await this.getPlaylist(chart.id))?.tracks ?? [] : [];
        })
      ),
      'JioSaavn charts are currently unavailable.'
    );
    const wanted = new Set(languages.map((l) => l.toLowerCase()));
    return dedupeById(lists.flat().filter((t: any) => wanted.has((t.genre || '').toLowerCase())));
  }

  private async getTrendingTracksUncached(languages?: string[], artists?: string[]): Promise<any[]> {
    if (languages && languages.length > 0 && (!artists || artists.length === 0)) {
      try {
        const chartTracks = await this.getChartTracks(languages.slice(0, 4));
        // A different 60 of them each cache window.
        if (chartTracks.length > 0) return chartTracks.sort(() => Math.random() - 0.5).slice(0, 60);
      } catch (error) {
        logger.error('Failed to fetch language charts — falling back to keyword search:', error);
      }
    }

    if ((languages && languages.length > 0) || (artists && artists.length > 0)) {
      const preferredLangsLower = (languages || []).map(l => l.toLowerCase());
      const artistQueries = (artists || []).slice(0, 3);
      const languageQueries = (languages || []).map(lang => `${lang} hits`).slice(0, 2);
      const queries = [...languageQueries, ...artistQueries];

      const searchPromises = queries.map(q =>
        resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchSongs({ query: q, page: 0, limit: 50 }))
      );
      const results = await allOrThrow(searchPromises, 'JioSaavn search is currently unavailable.');

      const rawTracks: any[] = [];

        results.forEach(res => {
          if (res.results) {
            res.results.forEach((song: any) => {
              const mapped = this.mapTrack(song);
              if (mapped) rawTracks.push(mapped);
            });
          }
        });

        const tracks = dedupeById(rawTracks);

        // Strict Filter: Must match selected languages and selected artists
        const filteredTracks = tracks.filter(track => {
          if (!track) return false;
          if (languages && languages.length > 0) {
            const trackLang = (track.genre || '').toLowerCase();
            if (!preferredLangsLower.some(l => trackLang.includes(l) || l.includes(trackLang))) {
              return false;
            }
          }
          if (artists && artists.length > 0) {
            const preferredArtistsLower = artists.map(a => a.toLowerCase());
            const trackArtists = (track.artists || []).map((a: any) => a.name.toLowerCase());
            if (!trackArtists.some((name: string) => 
              preferredArtistsLower.some(pref => name.includes(pref) || pref.includes(name))
            )) {
              return false;
            }
          }
          return true;
        });

      // JioSaavn's own ranking for a given query is static — without this,
      // "trending" would show the exact same tracks in the exact same order
      // on every cache refresh, forever. Shuffled once per cache window
      // (see getTrendingTracks's withCache), not per request.
      return filteredTracks.sort(() => Math.random() - 0.5);
    }

    try {
      const charts = await resilientCall(SAAVN_BREAKER.CATALOG, () => this.discoverService.getCharts());
      if (charts && charts.length > 0) {
        const firstChart = charts[0];
        const playlist = await resilientCall(SAAVN_BREAKER.CATALOG, () =>
          this.playlistService.getPlaylistById({ id: firstChart.id, page: 0, limit: 50 })
        );
        if (playlist && playlist.songs) {
          return dedupeById(playlist.songs.map((s: any) => this.mapTrack(s))).sort(() => Math.random() - 0.5);
        }
      }
      return [];
    } catch (error) {
      logger.error('❌ JioSaavn failed to fetch trending tracks (charts):', error);
      throw new SaavnUpstreamError('JioSaavn is currently unavailable.', error);
    }
  }

  public async getNewReleases(languages?: string[], artists?: string[]): Promise<any[]> {
    const cacheKey = `saavn:new-releases:${(languages || []).sort().join(',')}:${(artists || []).sort().join(',')}`;
    return withCache(cacheKey, 600, () => this.getNewReleasesUncached(languages, artists));
  }

  private async getNewReleasesUncached(languages?: string[], artists?: string[]): Promise<any[]> {
    if ((languages && languages.length > 0) || (artists && artists.length > 0)) {
      const preferredLangsLower = (languages || []).map(l => l.toLowerCase());

      // The real new-releases chart already carries an accurate language tag
      // and genuine release recency, unlike a "<language> new release"
      // keyword search, which matches loosely and can surface years-old
      // catalog items under a section titled "fresh ... just dropped".
      // Artist filtering has no chart equivalent, so that case still falls
      // through to the keyword search below.
      if (languages && languages.length > 0 && (!artists || artists.length === 0)) {
        try {
          const chart = await resilientCall(SAAVN_BREAKER.CATALOG, () => this.discoverService.getNewReleases({ limit: 50 }));
          const chartAlbums = (chart || [])
            .map((a: any) => this.mapAlbum(a))
            .filter((album: any) => {
              if (!album) return false;
              const albumLang = (album.genre || '').toLowerCase();
              return preferredLangsLower.some(l => albumLang.includes(l) || l.includes(albumLang));
            });
          if (chartAlbums.length > 0) {
            return chartAlbums.sort((a: any, b: any) => (b.releaseYear || 0) - (a.releaseYear || 0));
          }
        } catch (error) {
          logger.error('Failed to fetch language-filtered new-releases chart — falling back to keyword search:', error);
        }
      }

      const artistQueries = (artists || []).slice(0, 3);
      // "<language> new release" is a weak query on JioSaavn's search and
      // mostly returns nothing — "<language> <current year>" reliably
      // surfaces albums actually released this year instead.
      const currentYear = new Date().getFullYear();
      const languageQueries = (languages || []).map(lang => `${lang} ${currentYear}`).slice(0, 2);
      const queries = [...languageQueries, ...artistQueries];

      const searchPromises = queries.map(q =>
        resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchAlbums({ query: q, page: 0, limit: 30 }))
      );
      const results = await allOrThrow(searchPromises, 'JioSaavn search is currently unavailable.');

      const albums: any[] = [];
        const seen = new Set<string>();

        results.forEach(res => {
          if (res.results) {
            res.results.forEach((alb: any) => {
              const mapped = this.mapAlbum(alb);
              if (mapped && !seen.has(mapped.id)) {
                seen.add(mapped.id);
                albums.push(mapped);
              }
            });
          }
        });

        // Strict Filter: Must match selected languages and selected artists
        const filteredAlbums = albums.filter(album => {
          if (!album) return false;
          if (languages && languages.length > 0) {
            const albumLang = (album.genre || '').toLowerCase();
            if (!preferredLangsLower.some(l => albumLang.includes(l) || l.includes(albumLang))) {
              return false;
            }
          }
          if (artists && artists.length > 0) {
            const preferredArtistsLower = artists.map(a => a.toLowerCase());
            const albumArtist = (album.artist?.name || '').toLowerCase();
            const albumTracksArtists = (album.tracks || []).flatMap((t: any) => (t.artists || []).map((a: any) => a.name.toLowerCase()));
            const allArtists = [albumArtist, ...albumTracksArtists];

            if (!allArtists.some((name: string) => 
              preferredArtistsLower.some(pref => name.includes(pref) || pref.includes(name))
            )) {
              return false;
            }
          }
          return true;
        });

        // Keyword search has no notion of recency, so without sorting a
        // years-old album can outrank something that actually just
        // dropped — sort what "New Releases" shows to match what the
        // section title promises.
        filteredAlbums.sort((a, b) => (b.releaseYear || 0) - (a.releaseYear || 0));

      return filteredAlbums;
    }

    try {
      const newReleases = await resilientCall(SAAVN_BREAKER.CATALOG, () => this.discoverService.getNewReleases());
      return newReleases && newReleases.length > 0 ? newReleases.map((a: any) => this.mapAlbum(a)).filter(Boolean) : [];
    } catch (error) {
      logger.error('❌ JioSaavn failed to fetch new releases:', error);
      throw new SaavnUpstreamError('JioSaavn is currently unavailable.', error);
    }
  }

  public async getRecommendedTracks(): Promise<any[]> {
    // Simply fetch trending tracks from the default charts as recommendations
    return this.getTrendingTracks();
  }

  public async getRecommendationsByGenres(genres: string[], limit = 20): Promise<any[]> {
    if (genres.length === 0) return [];
    try {
      // Search each genre independently rather than joining them into one
      // literal query string — "rock rap" as a single search term mostly
      // surfaces tracks literally titled "Rock Rap" instead of a blend of
      // rock and rap music. Cap to 3 genres per call (a user can favourite
      // far more) and interleave the per-genre results round-robin, so a
      // multi-genre pick returns a genuine mix rather than one genre's
      // results followed by another's.
      const queries = genres.slice(0, 3);
      const searchPromises = queries.map((genre) =>
        resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchSongs({ query: genre, page: 0, limit }))
      );
      const results = await allOrThrow(searchPromises, 'JioSaavn search is currently unavailable.');
      const perGenreTracks = results.map((res) => (res.results || []).map((s: any) => this.mapTrack(s)));

      const interleaved: any[] = [];
      const maxLen = Math.max(0, ...perGenreTracks.map((t) => t.length));
      for (let i = 0; i < maxLen; i++) {
        for (const list of perGenreTracks) {
          if (list[i]) interleaved.push(list[i]);
        }
      }

      return dedupeById(interleaved)
        .sort(() => Math.random() - 0.5)
        .slice(0, limit);
    } catch (error) {
      logger.error('❌ JioSaavn recommendations by genres failed:', error);
      throw new SaavnUpstreamError('JioSaavn search is currently unavailable.', error);
    }
  }

  /** Genuinely not-found: call succeeded, no such track. Upstream failure: throws SaavnUpstreamError. */
  public async getTrack(id: string): Promise<any> {
    try {
      const songs = await resilientCall(SAAVN_BREAKER.TRACK, () => this.songService.getSongByIds({ songIds: id }));
      return songs && songs.length > 0 ? this.mapTrack(songs[0]) : null;
    } catch (error) {
      logger.error(`❌ JioSaavn getTrack failed for ID ${id}:`, error);
      throw new SaavnUpstreamError(`JioSaavn is currently unavailable (track ${id}).`, error);
    }
  }

  /** Same distinction as getTrack: only throws on a genuine upstream failure, not on missing ids. */
  public async getTracks(ids: string[]): Promise<any[]> {
    if (ids.length === 0) return [];
    try {
      const songIdsParam = ids.join(',');
      const songs = await resilientCall(SAAVN_BREAKER.TRACK, () => this.songService.getSongByIds({ songIds: songIdsParam }));
      if (!songs) return [];
      // Preserve input order
      const mapped = songs.map((s: any) => this.mapTrack(s)).filter(Boolean);
      return ids.map(id => mapped.find((t: any) => t && t.id === id)).filter(Boolean);
    } catch (error) {
      logger.error('❌ JioSaavn getTracks failed:', error);
      throw new SaavnUpstreamError('JioSaavn is currently unavailable.', error);
    }
  }

  /**
   * Cache-aside variant of getTracks, for background/batch callers (the
   * processMusicMetadata job) where a few hours of staleness is fine —
   * unlike getTrack/getTracks, which stay live-only for user-facing reads.
   *
   * Batches cache misses through getTracks (one upstream call, missing ids
   * just omitted from its result) rather than one getTrack call per id —
   * deliberately not built on withCache per-id like getTrendingTracks does,
   * because getTrack (unlike getTracks) can't distinguish "no such track"
   * from a real upstream failure for a single id, so N parallel per-id
   * calls means one bad id in a batch throws and (via Promise.all) fails
   * every other track in it too. Missing ids here are simply left out of
   * the result, matching getTracks' own behavior.
   */
  public async getTracksCached(ids: string[], ttlSeconds = 21600): Promise<any[]> {
    if (ids.length === 0) return [];

    const cached = new Map<string, any>();
    if (redisEnabled) {
      await Promise.all(
        ids.map(async (id) => {
          try {
            const hit = await redis!.get<any>(`saavn:track:${id}`);
            if (hit) cached.set(id, hit);
          } catch (err) {
            logger.warn(`Redis cache read failed for track "${id}", will re-fetch:`, err);
          }
        })
      );
    }

    const misses = ids.filter((id) => !cached.has(id));
    const fetched = misses.length > 0 ? await this.getTracks(misses) : [];

    if (redisEnabled && fetched.length > 0) {
      await Promise.all(
        fetched.map((track: any) =>
          redis!.set(`saavn:track:${track.id}`, track, { ex: ttlSeconds }).catch((err) => {
            logger.warn(`Redis cache write failed for track "${track.id}":`, err);
          })
        )
      );
    }

    for (const track of fetched) cached.set(track.id, track);

    // Preserve input order; ids that were never found (by either path) are simply omitted.
    return ids.map((id) => cached.get(id)).filter(Boolean);
  }

  /**
   * Serves playback specifically (GET /tracks/:id/stream) under its own
   * breaker, isolated from browsing a track's details (getTrack) — a
   * playback outage and a "view details" outage are different severities
   * and shouldn't trip each other's breaker.
   */
  public async getTrackForStream(id: string): Promise<any> {
    try {
      // Cached: the stream URLs are plain, unsigned CDN paths, and every
      // listener hitting play shouldn't each cost a JioSaavn round trip.
      return await withCache(`saavn:stream:${id}`, 21600, async () => {
        const songs = await resilientCall(SAAVN_BREAKER.STREAM, () => this.songService.getSongByIds({ songIds: id }));
        return songs && songs.length > 0 ? this.mapTrack(songs[0]) : null;
      });
    } catch (error) {
      logger.error(`❌ JioSaavn getTrackForStream failed for ID ${id}:`, error);
      throw new SaavnUpstreamError(`JioSaavn streaming is currently unavailable (track ${id}).`, error);
    }
  }

  public async getAlbum(id: string): Promise<any> {
    try {
      const album = await resilientCall(SAAVN_BREAKER.CATALOG, () => this.albumService.getAlbumById(id));
      return this.mapAlbum(album);
    } catch (error) {
      logger.error(`❌ JioSaavn getAlbum failed for ID ${id}:`, error);
      throw new SaavnUpstreamError(`JioSaavn is currently unavailable (album ${id}).`, error);
    }
  }

  public async getArtist(id: string): Promise<any> {
    try {
      const artist = await resilientCall(SAAVN_BREAKER.ARTIST, () =>
        this.artistService.getArtistById({
          artistId: id,
          page: 0,
          songCount: 1,
          albumCount: 1,
          sortBy: 'popularity',
          sortOrder: 'desc'
        })
      );
      return this.mapArtist(artist);
    } catch (error) {
      logger.error(`❌ JioSaavn getArtist failed for ID ${id}:`, error);
      throw new SaavnUpstreamError(`JioSaavn is currently unavailable (artist ${id}).`, error);
    }
  }

  public async getArtistTopTracks(id: string): Promise<any[]> {
    try {
      const artist = await resilientCall(SAAVN_BREAKER.ARTIST, () =>
        this.artistService.getArtistById({
          artistId: id,
          page: 0,
          songCount: 20,
          albumCount: 1,
          sortBy: 'popularity',
          sortOrder: 'desc'
        })
      );
      return artist.topSongs ? dedupeById(artist.topSongs.map((s: any) => this.mapTrack(s))) : [];
    } catch (error) {
      logger.error(`❌ JioSaavn getArtistTopTracks failed for ID ${id}:`, error);
      throw new SaavnUpstreamError(`JioSaavn is currently unavailable (artist ${id}).`, error);
    }
  }

  public async getArtistAlbums(id: string): Promise<any[]> {
    try {
      const artist = await resilientCall(SAAVN_BREAKER.ARTIST, () =>
        this.artistService.getArtistById({
          artistId: id,
          page: 0,
          songCount: 1,
          albumCount: 15,
          sortBy: 'popularity',
          sortOrder: 'desc'
        })
      );
      return artist.topAlbums ? artist.topAlbums.map((a: any) => this.mapAlbum(a)).filter(Boolean) : [];
    } catch (error) {
      logger.error(`❌ JioSaavn getArtistAlbums failed for ID ${id}:`, error);
      throw new SaavnUpstreamError(`JioSaavn is currently unavailable (artist ${id}).`, error);
    }
  }

  /** The artist's newest catalog songs, unmapped: release alerts read their copyright line. */
  public async getArtistLatestSongs(id: string): Promise<any[]> {
    try {
      const page = await resilientCall(SAAVN_BREAKER.ARTIST, () =>
        this.artistService.getArtistSongs({ artistId: id, page: 0, sortBy: 'latest', sortOrder: 'desc' })
      );
      return page.songs ?? [];
    } catch (error) {
      logger.error(`❌ JioSaavn getArtistLatestSongs failed for ID ${id}:`, error);
      throw new SaavnUpstreamError(`JioSaavn is currently unavailable (artist ${id}).`, error);
    }
  }

  public async getRelatedArtists(id: string): Promise<any[]> {
    try {
      const artist = await resilientCall(SAAVN_BREAKER.ARTIST, () =>
        this.artistService.getArtistById({
          artistId: id,
          page: 0,
          songCount: 1,
          albumCount: 1,
          sortBy: 'popularity',
          sortOrder: 'desc'
        })
      );
      return artist.similarArtists ? artist.similarArtists.map((a: any) => this.mapArtist(a)).filter(Boolean).slice(0, 5) : [];
    } catch (error) {
      logger.error(`❌ JioSaavn getRelatedArtists failed for ID ${id}:`, error);
      throw new SaavnUpstreamError(`JioSaavn is currently unavailable (artist ${id}).`, error);
    }
  }

  public async getCategories(): Promise<any[]> {
    // Return standard categories with pleasant gradients
    return [
      { id: 'hindi', name: 'Hindi Hits', cover: 'https://images.unsplash.com/photo-1518609878373-06d740f60d8b?w=400&q=80', gradient: 'from-[#4720ca] to-[#0b0b0f]' },
      { id: 'punjabi', name: 'Punjabi Beats', cover: 'https://images.unsplash.com/photo-1516450360452-9312f5e86fc7?w=400&q=80', gradient: 'from-[#1ed760] to-[#0b0b0f]' },
      { id: 'tamil', name: 'Tamil Melodies', cover: 'https://images.unsplash.com/photo-1506157786151-b8491531f063?w=400&q=80', gradient: 'from-[#ff6584] to-[#0b0b0f]' },
      { id: 'english', name: 'International Pop', cover: 'https://images.unsplash.com/photo-1483412033650-1015ddeb83d1?w=400&q=80', gradient: 'from-[#8cbeff] to-[#0b0b0f]' }
    ];
  }

  // Cached for 6 h so the home page's playlist rows stay the same across
  // visits within a day (Spotify-style), instead of re-querying on every load.
  public async getMoodPlaylists(moodId: string): Promise<any[]> {
    return withCache(`saavn:mood:v3:${moodId.toLowerCase()}`, 21600, () => this.getMoodPlaylistsUncached(moodId));
  }

  /**
   * JioSaavn's song radio: playable songs similar to the seed (same language
   * and scene). Deterministic per seed, so cached — callers get variety by
   * moving the seed along with what's being played.
   */
  public async getSongSuggestions(songId: string, limit = 20): Promise<any[]> {
    return withCache(`saavn:suggestions:${songId}:${limit}`, 21600, async () => {
      try {
        const songs = await resilientCall(SAAVN_BREAKER.CATALOG, () =>
          this.songService.getSongSuggestions({ songId, limit })
        );
        return dedupeById((songs || []).map((s: any) => this.mapTrack(s)));
      } catch (error) {
        logger.error(`❌ JioSaavn getSongSuggestions failed for ${songId}:`, error);
        throw new SaavnUpstreamError(`JioSaavn is currently unavailable (suggestions for ${songId}).`, error);
      }
    });
  }

  /** The song behind a jiosaavn.com song link (the token is its last path segment). */
  public async getSongByLinkToken(token: string): Promise<any | null> {
    try {
      const songs = await resilientCall(SAAVN_BREAKER.TRACK, () => this.songService.getSongByLink(token));
      return this.mapTrack(songs?.[0]);
    } catch (error) {
      logger.error(`❌ JioSaavn getSongByLink failed for ${token}:`, error);
      throw new SaavnUpstreamError('JioSaavn is currently unavailable.', error);
    }
  }

  /** A playlist from a jiosaavn.com link (the token is its last path segment), or null if there's none. */
  public async getPlaylistByLinkToken(token: string, limit: number): Promise<{ title: string; cover: string | null; total: number; tracks: any[] } | null> {
    try {
      const p = await resilientCall(SAAVN_BREAKER.CATALOG, () => this.playlistService.getPlaylistByLink({ token, page: 0, limit }));
      if (!p) return null;
      return {
        title: unescapeHtml(p.name || ''),
        cover: p.image?.[p.image.length - 1]?.url || null,
        total: Number(p.songCount) || p.songs?.length || 0,
        tracks: dedupeById((p.songs || []).map((s: any) => this.mapTrack(s))),
      };
    } catch (error) {
      logger.error(`❌ JioSaavn getPlaylistByLink failed for ${token}:`, error);
      throw new SaavnUpstreamError('JioSaavn is currently unavailable.', error);
    }
  }

  /** A JioSaavn editorial playlist with its tracks, or null if it doesn't exist. */
  public async getPlaylist(id: string): Promise<any | null> {
    return withCache(`saavn:playlist:${id}`, 3600, async () => {
      try {
        const p = await resilientCall(SAAVN_BREAKER.CATALOG, () =>
          this.playlistService.getPlaylistById({ id, page: 0, limit: 50 })
        );
        if (!p) return null;
        return {
          id: p.id,
          title: unescapeHtml(p.name || ''),
          description: unescapeHtml(p.description || ''),
          cover: p.image?.[p.image.length - 1]?.url || null,
          tracksCount: p.songCount ? Number(p.songCount) : p.songs?.length || 0,
          owner: 'MUSIFY',
          isPublic: true,
          tracks: dedupeById((p.songs || []).map((s: any) => this.mapTrack(s))),
        };
      } catch (error) {
        logger.error(`❌ JioSaavn getPlaylist failed for ${id}:`, error);
        throw new SaavnUpstreamError(`JioSaavn is currently unavailable (playlist ${id}).`, error);
      }
    });
  }

  private async getMoodPlaylistsUncached(moodId: string): Promise<any[]> {
    try {
      // Find charts or playlists related to this mood. A deeper pool than one
      // row shows, so the home screen can rotate which ones appear — and
      // deeper still, since the too-short ones are dropped.
      const searchPlaylists = await resilientCall(SAAVN_BREAKER.SEARCH, () =>
        this.searchService.searchPlaylists({ query: moodId, page: 0, limit: 50 })
      );
      return (searchPlaylists.results || [])
        .filter(hasEnoughSongs)
        .slice(0, 30)
        .map((p: any) => this.mapPlaylistSummary(p, `${moodId} playlist`));
    } catch (error) {
      logger.error(`❌ JioSaavn getMoodPlaylists failed for ${moodId}:`, error);
      throw new SaavnUpstreamError('JioSaavn search is currently unavailable.', error);
    }
  }

  private mapPlaylistSummary(p: any, fallbackDescription: string) {
    return {
      id: p.id,
      title: unescapeHtml(p.name || ''),
      description: unescapeHtml(p.subtitle || p.description || fallbackDescription),
      cover: p.image?.[p.image.length - 1]?.url || null,
      tracksCount: p.songCount ? Number(p.songCount) : 10,
      owner: 'MUSIFY',
      isPublic: true,
    };
  }

  /**
   * "Today's biggest hits": JioSaavn's current chart playlists for a
   * language. Its charts endpoint is Hindi-only and a plain "<lang> hits"
   * search returns decade collections (Tamil 1990s...), so this runs a few
   * targeted searches and keeps the top result(s) of each.
   */
  public async getTopHitsPlaylists(language: string): Promise<any[]> {
    const lang = language.toLowerCase();
    const year = new Date().getFullYear();
    return withCache(`saavn:top-hits:v7:${lang}:${year}`, 21600, async () => {
      // [query, how many of its top results to keep] — more than one row
      // shows, so the home screen can rotate which ones appear.
      const plan: [string, number][] = [
        [`${lang} top 50`, 1],
        [`trending ${lang}`, 6],
        [`${lang} hits ${year}`, 10],
        [`latest ${lang}`, 4],
        [`${lang} viral`, 3],
        [`${lang} chartbusters`, 4],
      ];
      const batches = await allOrThrow(
        plan.map(([query, keep]) =>
          resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchPlaylists({ query, page: 0, limit: 30 })).then(
            (r: any) => (r.results || []).filter(hasEnoughSongs).slice(0, keep)
          )
        ),
        'JioSaavn search is currently unavailable.'
      );
      const playlists = dedupeById(batches.flat().map((p: any) => this.mapPlaylistSummary(p, `${language} hits`)));

      // Spotify-style subtitle: the artists the playlist features most.
      // Best-effort — a playlist whose details fail keeps its search subtitle.
      const details = await Promise.allSettled(playlists.map((p) => this.getPlaylist(p.id)));
      return playlists.map((p, i) => {
        const detail = details[i];
        const line = detail.status === 'fulfilled' && detail.value ? topArtistsLine(detail.value.tracks) : '';
        return line ? { ...p, description: line } : p;
      });
    });
  }

  public async search(query: string): Promise<any> {
    if (!query.trim()) {
      return { tracks: [], albums: [], artists: [], playlists: [] };
    }

    const [tracksRes, albumsRes, artistsRes, playlistsRes, allRes] = await Promise.allSettled([
      resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchSongs({ query, page: 0, limit: 10 })),
      resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchAlbums({ query, page: 0, limit: 10 })),
      resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchArtists({ query, page: 0, limit: 10 })),
      resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchPlaylists({ query, page: 0, limit: 10 })),
      // Only for the "Top result" card: JioSaavn's own best match across all types.
      resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchAll(query)),
    ]);

    if ([tracksRes, albumsRes, artistsRes, playlistsRes].every((r) => r.status === 'rejected')) {
      logger.error(`❌ JioSaavn search failed for query "${query}": all categories failed`);
      throw new SaavnUpstreamError('JioSaavn search is currently unavailable.', (tracksRes as PromiseRejectedResult).reason);
    }

    const value = <T,>(r: PromiseSettledResult<T>): T | undefined => (r.status === 'fulfilled' ? r.value : undefined);

    const tracks = dedupeById(value(tracksRes)?.results?.map((t: any) => this.mapTrack(t)) || []);
    return {
      tracks,
      albums: dedupeById(value(albumsRes)?.results?.map((a: any) => this.mapAlbum(a)) || []),
      artists: dedupeById(value(artistsRes)?.results?.map((a: any) => this.mapArtist(a)) || []),
      playlists: dedupeById(value(playlistsRes)?.results?.map((p: any) => ({
        id: p.id,
        title: unescapeHtml(p.name || ''),
        description: unescapeHtml(p.subtitle || p.description || ''),
        cover: p.image?.[p.image.length - 1]?.url || null,
        tracksCount: p.songCount ? Number(p.songCount) : 0,
        owner: 'MUSIFY',
        isPublic: true
      })) || []),
      top: await this.resolveTopResult(value(allRes)?.topQuery?.results?.[0], tracks),
    };
  }

  /**
   * First song result whose duration is within `toleranceSec` of the
   * expected one — picks the right version (radio edit vs extended) when
   * matching a track from another service — and, when `artist` is given,
   * credited to that artist, so a same-length cover doesn't slip through.
   * With no duration (screenshots, Gemini picks) the title has to match
   * instead, so another song by the same artist doesn't either.
   * Null when nothing fits.
   */
  public async findSongByDuration(query: string, durationSec: number, artist?: string, title?: string, toleranceSec = 5): Promise<any | null> {
    const res = await resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchSongs({ query, page: 0, limit: 5 }));
    const tracks = (res?.results || []).map((t: any) => this.mapTrack(t));
    const norm = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim();
    // Whole words, so "Kes" doesn't fit "Kesariya".
    // Doubled letters collapse: romanized Hindi spells "Aaya" and "Aya" both ways.
    const words = (s: string) => ` ${norm(s).replace(/[^\p{L}\p{N}]+/gu, ' ').replace(/(\p{L})\1+/gu, '$1').trim()} `;
    // Artists compare letters only: Spotify's "G. V. Prakash" is JioSaavn's "G.V. Prakash Kumar".
    const squash = (s: string) => words(s).replace(/ /g, '');
    const wanted = artist ? squash(artist) : '';
    const wantedTitle = !durationSec && title && words(title).trim() ? words(title) : '';
    // Extra words only in brackets ("Kesariya (From "Brahmastra")"), so "New York X Munbe Vaa" isn't "Munbe Vaa".
    const core = (s: string) => words(s.replace(/[([][^)\]]*[)\]]/g, ' '));
    // And a bracketed remix or lofi take only when the title asks for one.
    const unwantedVersion = (s: string) =>
      (words(s).match(/\b(mashup|remix|lo ?fi|slowed|reverb|instrumental|karaoke|cover)\b/g) ?? []).some((v) => !wantedTitle.includes(` ${v} `));
    // A title an app cut off ("Mudhal Nee Mudivum Nee…") goes on: "… Title Track".
    const cutOff = !!title?.endsWith('…');
    const titleFits = (s: string) =>
      (core(s) === core(title ?? '') || wantedTitle.includes(core(s)) || (cutOff && words(s).startsWith(wantedTitle))) &&
      !unwantedVersion(s);
    return tracks.find((t: any) =>
      t && (!durationSec || Math.abs(t.duration - durationSec) <= toleranceSec) &&
      (!wantedTitle || titleFits(t.title)) &&
      (!wanted || t.artists.some((a: any) => { const n = squash(a.name); return !!n && (n.includes(wanted) || wanted.includes(n)); }))
    ) ?? null;
  }

  /**
   * Turns JioSaavn's top match into the "Top result" card. A song needs a
   * full playable track: taken from the song results when it's there,
   * fetched otherwise. Best-effort — no card rather than a failed search.
   */
  private async resolveTopResult(item: any, tracks: any[]): Promise<any | null> {
    if (!item?.id || !['song', 'artist', 'album', 'playlist'].includes(item.type)) return null;
    const top = {
      type: item.type,
      id: item.id,
      title: unescapeHtml(item.title || ''),
      subtitle: unescapeHtml(item.description || ''),
      image: item.image?.[item.image.length - 1]?.url || null,
    };
    if (item.type !== 'song') return top;
    const track = tracks.find((t) => t.id === item.id) ?? (await this.getTrack(item.id).catch(() => null));
    return track ? { ...top, subtitle: track.artists.map((a: any) => a.name).join(', '), track } : null;
  }

  public async getRecommendations(languages: string[], artists: string[], limit = 20): Promise<any[]> {
    try {
      const preferredLangsLower = languages.map(l => l.toLowerCase());
      const artistQueries = artists.slice(0, 3);
      const languageQueries = languages.map(lang => `${lang} hits`).slice(0, 2);
      const searchQueries = [...languageQueries, ...artistQueries];

      if (searchQueries.length === 0) {
        searchQueries.push('hits');
      }

      const searchPromises = searchQueries.map(q =>
        resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchSongs({ query: q, page: 0, limit: 50 }))
      );
      const results = await allOrThrow(searchPromises, 'JioSaavn search is currently unavailable.');

      const rawTracks: any[] = [];

      results.forEach(res => {
        if (res.results) {
          res.results.forEach((item: any) => {
            const track = this.mapTrack(item);
            if (track) rawTracks.push(track);
          });
        }
      });

      const tracks = dedupeById(rawTracks);

      // Strict Filter: Must match selected languages and selected artists
      const filteredTracks = tracks.filter(track => {
        if (!track) return false;
        if (languages && languages.length > 0) {
          const trackLang = (track.genre || '').toLowerCase();
          if (!preferredLangsLower.some(l => trackLang.includes(l) || l.includes(trackLang))) {
            return false;
          }
        }
        if (artists && artists.length > 0) {
          const preferredArtistsLower = artists.map(a => a.toLowerCase());
          const trackArtists = (track.artists || []).map((a: any) => a.name.toLowerCase());
          if (!trackArtists.some((name: string) => 
            preferredArtistsLower.some(pref => name.includes(pref) || pref.includes(name))
          )) {
            return false;
          }
        }
        return true;
      });

      const shuffledTracks = filteredTracks.sort(() => Math.random() - 0.5);
      return shuffledTracks.slice(0, limit);
    } catch (error) {
      logger.error('❌ JioSaavn getRecommendations failed:', error);
      if (error instanceof SaavnUpstreamError) throw error;
      throw new SaavnUpstreamError('JioSaavn search is currently unavailable.', error);
    }
  }

  public async getSuggestions(query: string): Promise<string[]> {
    if (!query.trim()) return [];
    try {
      const results = await resilientCall(SAAVN_BREAKER.SEARCH, () => this.searchService.searchSongs({ query, page: 0, limit: 5 }));
      const names = results.results?.map((t: any) => unescapeHtml(t.name)) || [];
      return Array.from(new Set(names));
    } catch (error) {
      logger.error(`❌ JioSaavn getSuggestions failed for "${query}":`, error);
      throw new SaavnUpstreamError('JioSaavn search is currently unavailable.', error);
    }
  }
}
