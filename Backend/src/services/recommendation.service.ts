import { prisma } from '@config/database';
import { SaavnService } from './saavn.service';
import { MusicService } from './music.service';
import { logger } from '@utils/logger';
import { dedupeById } from '@utils/dedupe';
import { withCache } from '@utils/cache';
import { getPrecomputedScores } from './recommendation/engine';
import { diversifyByArtist } from './recommendation/diversify';
import { contentBasedScore, type AffinityMaps } from './recommendation/contentBased';

export class RecommendationService {
  // Dedupes concurrent cold-cache dashboard requests for the same user so a
  // burst of requests (e.g. several tabs, or just page-load + a retry)
  // doesn't fan out into N independent copies of the same expensive
  // candidate-pool/scoring work. Found via load testing: a cold cache with
  // even a handful of concurrent requests multiplied external API calls
  // and DB queries by the concurrency level.
  private static inFlightDashboardRequests = new Map<string, Promise<any[]>>();

  private static saavn = SaavnService.getInstance();

  /**
   * Sync user preferences from onboarding
   */
  public static async updateUserPreferences(
    userId: string,
    preferences: {
      favouriteGenres?: string[];
      favouriteArtists?: string[];
      favouriteLanguages?: string[];
      favouriteAlbums?: string[];
      favouriteMoods?: string[];
    }
  ): Promise<void> {
    const { favouriteGenres, favouriteArtists, favouriteLanguages, favouriteAlbums, favouriteMoods } = preferences;

    const queries: any[] = [
      prisma.userPreferences.upsert({
        where: { userId },
        // Genres/artists are kept as picked (what Settings shows) and also
        // boost the learned affinities below, which recommendations read.
        update: {
          favouriteLanguages: favouriteLanguages || [],
          favouriteAlbums: favouriteAlbums || [],
          favouriteMoods: favouriteMoods || [],
          favouriteGenres: favouriteGenres || [],
          favouriteArtists: favouriteArtists || [],
        },
        create: {
          userId,
          favouriteLanguages: favouriteLanguages || [],
          favouriteAlbums: favouriteAlbums || [],
          favouriteMoods: favouriteMoods || [],
          favouriteGenres: favouriteGenres || [],
          favouriteArtists: favouriteArtists || [],
        },
      })
    ];

    if (favouriteGenres && favouriteGenres.length > 0) {
      for (const genre of favouriteGenres) {
        queries.push(
          prisma.genreAffinity.upsert({
            where: { userId_genre: { userId, genre: genre.toLowerCase() } },
            update: { score: { increment: 5.0 } },
            create: { userId, genre: genre.toLowerCase(), score: 10.0 },
          })
        );
      }
    }

    if (favouriteArtists && favouriteArtists.length > 0) {
      for (const artist of favouriteArtists) {
        queries.push(
          prisma.artistAffinity.upsert({
            where: { userId_artistId: { userId, artistId: artist } },
            update: { score: { increment: 5.0 } },
            create: { userId, artistId: artist, score: 10.0 },
          })
        );
      }
    }

    await prisma.$transaction(queries);
    this.invalidateCache(userId).catch((err) => logger.error('Failed to invalidate recommendation cache:', err));
  }

  /**
   * What the user picked in Settings, as saved. Unlike getUserPreferences,
   * genres and artists aren't the learned affinities: listening fills those
   * (a track's "genre" is its language), so showing them as picks made
   * "tamil" a selected genre that no genre chip matched, and un-ticking
   * one never stuck.
   */
  public static async getSavedPreferences(userId: string) {
    const prefs = await prisma.userPreferences.findUnique({ where: { userId } });
    return {
      favouriteLanguages: prefs?.favouriteLanguages || [],
      favouriteAlbums: prefs?.favouriteAlbums || [],
      favouriteGenres: prefs?.favouriteGenres || [],
      favouriteArtists: prefs?.favouriteArtists || [],
      favouriteMoods: prefs?.favouriteMoods || [],
    };
  }

  /**
   * Preferences as recommendations use them: picks plus what listening taught
   * (genre and artist affinities).
   */
  public static async getUserPreferences(userId: string): Promise<any> {
    const prefs = await prisma.userPreferences.findUnique({
      where: { userId },
    });
    
    const genres = await prisma.genreAffinity.findMany({
      where: { userId },
      orderBy: { score: 'desc' }
    });
    
    const artists = await prisma.artistAffinity.findMany({
      where: { userId },
      orderBy: { score: 'desc' }
    });

    return {
      favouriteLanguages: prefs?.favouriteLanguages || [],
      favouriteAlbums: prefs?.favouriteAlbums || [],
      favouriteGenres: genres.map((g: any) => g.genre),
      favouriteArtists: artists.map((a: any) => a.artistId),
      favouriteMoods: prefs?.favouriteMoods || []
    };
  }

  /**
   * Log play history session
   */
  public static async logPlayHistory(
    userId: string,
    historyData: {
      trackId: string;
      albumId?: string;
      artistId?: string;
      genre?: string;
      device?: string;
      sessionDuration?: number;
      listenPercentage?: number;
      completedSong?: boolean;
      numberOfReplays?: number;
    }
  ): Promise<void> {
    const {
      trackId,
      albumId,
      artistId,
      genre,
      device,
      sessionDuration,
      listenPercentage,
      completedSong,
      numberOfReplays,
    } = historyData;
    const queries: any[] = [
      prisma.listeningHistory.create({
        data: {
          userId,
          trackId,
          albumId,
          artistId,
          genre,
          device,
          sessionDuration,
          listenPercentage,
          completedSong: completedSong || false,
          numberOfReplays: numberOfReplays || 0,
        },
      })
    ];

    if (artistId && completedSong) {
       queries.push(
         prisma.artistAffinity.upsert({
           where: { userId_artistId: { userId, artistId: artistId } },
           update: { score: { increment: 1.0 } },
           create: { userId, artistId: artistId, score: 1.0 },
         })
       );
    }

    if (genre && completedSong) {
       queries.push(
         prisma.genreAffinity.upsert({
           where: { userId_genre: { userId, genre: genre.toLowerCase() } },
           update: { score: { increment: 1.0 } },
           create: { userId, genre: genre.toLowerCase(), score: 1.0 },
         })
       );
    }

    await prisma.$transaction(queries);
    this.invalidateCache(userId).catch((err) => logger.error('Failed to invalidate recommendation cache:', err));
  }

  /**
   * Log like action
   */
  public static async logLike(userId: string, targetId: string, type: 'song' | 'album' | 'artist'): Promise<void> {
    const queries: any[] = [];
    if (type === 'song') {
      queries.push(
        prisma.likedTrack.upsert({
          where: { userId_trackId: { userId, trackId: targetId } },
          update: {},
          create: { userId, trackId: targetId },
        })
      );
    } else if (type === 'album') {
      queries.push(
        prisma.likedAlbum.upsert({
          where: { userId_albumId: { userId, albumId: targetId } },
          update: {},
          create: { userId, albumId: targetId },
        })
      );
    } else if (type === 'artist') {
      queries.push(
        prisma.artistAffinity.upsert({
          where: { userId_artistId: { userId, artistId: targetId } },
          update: { score: { increment: 10.0 }, isFollowed: true },
          create: { userId, artistId: targetId, score: 20.0, isFollowed: true },
        })
      );
    }

    await prisma.$transaction(queries);
    this.invalidateCache(userId).catch((err) => logger.error('Failed to invalidate recommendation cache:', err));
  }

  /**
   * Log dislike action
   */
  public static async logDislike(userId: string, trackId: string): Promise<void> {
    const queries = [
      prisma.dislikedSong.upsert({
        where: { userId_trackId: { userId, trackId } },
        update: {},
        create: { userId, trackId },
      }),
      prisma.likedTrack.deleteMany({ // deleteMany won't throw if not found
        where: { userId, trackId },
      }),
    ];

    await prisma.$transaction(queries);
    this.invalidateCache(userId).catch((err) => logger.error('Failed to invalidate recommendation cache:', err));
  }

  /**
   * Log skip action
   */
  public static async logSkip(userId: string, trackId: string, skipTime: number, duration: number): Promise<void> {
    const listenPercentage = duration > 0 ? (skipTime / duration) * 100 : 0;

    const queries = [
      prisma.listeningHistory.create({
        data: {
          userId,
          trackId,
          listenPercentage,
          completedSong: false,
        },
      }),
      prisma.skippedSongs.create({
        data: {
          userId,
          trackId,
          skipTime
        }
      }),
    ];

    await prisma.$transaction(queries);
    this.invalidateCache(userId).catch((err) => logger.error('Failed to invalidate recommendation cache:', err));
  }

  /**
   * Invalidate recommendation cache for user
   */
  public static async invalidateCache(userId: string): Promise<void> {
    await prisma.recommendationCache.deleteMany({
      where: { userId },
    });
  }

  /**
   * Metadata similarity scorer (0.0 to 1.0)
   */
  private static calculateSimilarity(trackA: any, trackB: any): number {
    if (!trackA || !trackB) return 0;
    let score = 0;

    const artistA = trackA.artists?.[0]?.name?.toLowerCase() || '';
    const artistB = trackB.artists?.[0]?.name?.toLowerCase() || '';
    if (artistA && artistB && (artistA.includes(artistB) || artistB.includes(artistA))) {
      score += 0.5;
    }

    const genreA = (trackA.genre || '').toLowerCase();
    const genreB = (trackB.genre || '').toLowerCase();
    if (genreA && genreB && (genreA.includes(genreB) || genreB.includes(genreA))) {
      score += 0.3;
    }

    if (trackA.album?.id && trackB.album?.id && trackA.album.id === trackB.album.id) {
      score += 0.2;
    }

    return score;
  }

  /**
   * Songs they haven't heard or liked yet: the scored pool and their song
   * radio taken in turns, best first.
   */
  public static async getRecommendedSongs(userId: string, limit = 50): Promise<any[]> {
    const [scored, radio, heard] = await Promise.all([
      this.getScoredPool(userId),
      this.getRadio(userId),
      this.getHeardTrackIds(userId),
    ]);
    const ranked = [...scored].sort((a, b) => b.score - a.score).map((s) => s.track).filter((t) => !heard.has(t.id));
    const unheardRadio = radio.filter((t) => !heard.has(t.id));
    const turns = Array.from({ length: Math.max(ranked.length, unheardRadio.length) }, (_, i) => [ranked[i], unheardRadio[i]]);
    const tracks = await MusicService.populateLikes(dedupeById(turns.flat()), userId);
    return diversifyByArtist(tracks.filter((t: any) => !t.isLiked), (t: any) => t.artists?.[0]?.id).slice(0, limit);
  }

  /** The song radio, cached like the scored pool: the Discover page's songs and artists rows share one draw. */
  private static getRadio(userId: string): Promise<any[]> {
    return withCache(`reco:radio:v1:${userId}`, 30 * 60, async () =>
      MusicService.getPersonalRadio(userId, await MusicService.getPreferredLanguages(userId))
    );
  }

  private static async getHeardTrackIds(userId: string): Promise<Set<string>> {
    const rows = await prisma.listeningHistory.findMany({ where: { userId }, select: { trackId: true }, distinct: ['trackId'] });
    return new Set(rows.map((r) => r.trackId));
  }

  /**
   * Same real candidate-pool + scoring pipeline as getRecommendedSongs,
   * but returns the lightweight {trackId, score, reason} shape
   * (score normalized to a 0-1 fraction) instead of discarding the score
   * the way getRecommendedSongs's Track[] return does. Exists for
   * AIService.getRecommendations, which needs the score/reason rather
   * than full track objects — not a second recommendation engine, just
   * exposing what scoreCandidates already computes.
   *
   * `genreKeywords`, if given, biases the candidate pool toward tracks
   * whose genre matches one of the keywords before scoring — falls back
   * to the full unfiltered pool if the filter would empty it (same
   * fallback-if-empty pattern already used for era filtering in
   * AIService.generatePlaylistFromPrompt).
   */
  public static async getRecommendedSongsWithScores(
    userId: string,
    limit = 20,
    genreKeywords?: string[]
  ): Promise<{ trackId: string; score: number; reason: string }[]> {
    const candidates = await this.getCandidatePool(userId);

    let pool = candidates;
    if (genreKeywords && genreKeywords.length > 0) {
      const filtered = candidates.filter((t: any) => {
        const genre = (t.genre || '').toLowerCase();
        return genreKeywords.some((kw) => genre.includes(kw));
      });
      if (filtered.length > 0) pool = filtered;
    }

    const scored = await this.scoreCandidates(userId, pool);
    return scored
      .sort((a, b) => b.score - a.score)
      .slice(0, limit)
      .map((s) => ({
        trackId: s.track.id,
        score: Math.round((s.score / 100) * 100) / 100,
        reason: s.reason,
      }));
  }

  /**
   * Recommended Albums
   */
  public static async getRecommendedAlbums(userId: string, limit = 10): Promise<any[]> {
    const prefs = await this.getUserPreferences(userId);
    const history = await prisma.listeningHistory.findMany({
      where: { userId, completedSong: true },
      take: 20,
      orderBy: { timestamp: 'desc' },
    });

    // favouriteArtists / h.artistId are Saavn artist IDs, not names — match by id.
    const artistIds = new Set<string>(prefs?.favouriteArtists || []);
    const languages = prefs?.favouriteLanguages || ['english', 'hindi'];

    history.forEach((h: any) => {
      if (h.artistId) artistIds.add(h.artistId);
    });

    const releases = await this.saavn.getNewReleases(languages);

    const scoredAlbums = releases.map(album => {
      let score = 0;
      if (album.artist?.id && artistIds.has(album.artist.id)) {
        score += 15;
      }

      if (prefs?.favouriteLanguages.some((lang: any) => (album.genre || '').toLowerCase().includes(lang.toLowerCase()))) {
        score += 5;
      }

      return { album, score };
    });

    return scoredAlbums
      .sort((a, b) => b.score - a.score)
      .map(s => s.album)
      .slice(0, limit);
  }

  /**
   * Recommended Artists: the singers on songs like the ones they play and like,
   * minus anyone they already hear, topped up from the charts in their language.
   * JioSaavn's own "similar artists" list is empty for most artists.
   */
  public static async getRecommendedArtists(userId: string, limit = 10): Promise<any[]> {
    const prefs = await this.getUserPreferences(userId);
    const [radio, recent, liked] = await Promise.all([
      this.getRadio(userId),
      MusicService.getRecentlyPlayed(userId, 1, 50),
      MusicService.getLikedSongs(userId, 1, 50),
    ]);

    const creditedOn = (track: any): any[] => [...(track.artists || []), ...(track.performers || [])];
    const known = new Set<string>(['unknown-artist', ...prefs.favouriteArtists, ...[...recent, ...liked].flatMap(creditedOn).map((a) => a.id)]);
    // New singers, those on the most songs first.
    const newSingers = (tracks: any[]): any[] => {
      const found = new Map<string, { artist: any; songs: number }>();
      for (const artist of tracks.flatMap((t) => t.performers || t.artists || [])) {
        // JioSaavn lists some singers without an id: no page to open.
        if (!artist.id || !artist.name || known.has(artist.id)) continue;
        const seen = found.get(artist.id);
        // The same singer has a photo on some songs and not on others.
        found.set(artist.id, { artist: seen?.artist.image ? seen.artist : artist, songs: (seen?.songs ?? 0) + 1 });
      }
      return [...found.values()].sort((a, b) => b.songs - a.songs).map((f) => f.artist);
    };

    const picks = newSingers(radio).slice(0, limit);
    if (picks.length < limit) {
      const picked = new Set(picks.map((a) => a.id));
      picks.push(...newSingers(await MusicService.getTrending(userId)).filter((a) => !picked.has(a.id)));
    }
    return picks.slice(0, limit);
  }

  /**
   * Flat discovery weekly list
   */
  public static async getDiscoverWeekly(userId: string): Promise<any[]> {
    return this.buildDiscoverWeekly(userId, await this.getScoredPool(userId));
  }

  /**
   * The scored candidate pool (up to ~9 Saavn calls and 6 Prisma queries,
   * ~10s), cached for 30 minutes. The Discover page asks for Recommended
   * Songs and Discover Weekly at once; they share this one computation.
   * Likes and listening history are still applied fresh by the callers.
   * Shared read-only: callers copy before sorting.
   */
  private static getScoredPool(userId: string): Promise<any[]> {
    return withCache(`reco:scored-pool:v1:${userId}`, 30 * 60, async () =>
      this.scoreCandidates(userId, await this.getCandidatePool(userId))
    );
  }

  /**
   * Shared by getDiscoverWeekly (which builds its own scored candidate
   * pool) and computeDashboardRecommendations' "Discover Weekly" section
   * (which already has one from earlier in the same computation) — avoids
   * a redundant getCandidatePool + scoreCandidates pass (up to ~9 Saavn
   * calls and 6 Prisma queries) when the caller already scored candidates
   * moments earlier in the same request.
   */
  private static async buildDiscoverWeekly(userId: string, scored: any[]): Promise<any[]> {
    const historyTrackIds = await this.getHeardTrackIds(userId);

    const discoveryTracks = diversifyByArtist(
      scored
        .filter(s => !historyTrackIds.has(s.track.id))
        .sort((a, b) => b.score - a.score)
        .map(s => s.track),
      (t: any) => t.artists?.[0]?.id
    ).slice(0, 30);

    return MusicService.populateLikes(discoveryTracks, userId);
  }

  /**
   * Main entrypoint for dynamic dashboard sections
   */
  public static async getDashboardRecommendations(userId: string): Promise<any[]> {
    const now = new Date();

    // 1. Check cache first
    const cached = await prisma.recommendationCache.findMany({
      where: { userId, expiresAt: { gt: now } },
    });

    if (cached.length > 0) {
      return cached.map(c => ({
        id: c.sectionType,
        ...c.cachedData as any,
      }));
    }

    // 2. Cache miss — join an in-flight computation for this user if one's
    // already running, instead of starting a duplicate.
    const inFlight = this.inFlightDashboardRequests.get(userId);
    if (inFlight) return inFlight;

    const computation = this.computeDashboardRecommendations(userId).finally(() => {
      this.inFlightDashboardRequests.delete(userId);
    });
    this.inFlightDashboardRequests.set(userId, computation);
    return computation;
  }

  private static async computeDashboardRecommendations(userId: string): Promise<any[]> {
    const prefs = await this.getUserPreferences(userId);
    const selectedLanguages = prefs?.favouriteLanguages || ['english'];
    const selectedArtists = prefs?.favouriteArtists || [];

    const candidates = await this.getCandidatePool(userId);
    const scored = await this.scoreCandidates(userId, candidates);
    const sections: any[] = [];

    const getDiverseTracksForSection = (
      filterFn: (s: any) => boolean,
      reasonGenerator: (s: any) => string,
      limit = 10
    ) => {
      const available = scored.filter(filterFn).map(c => ({ ...c }));
      const diverse: any[] = [];
      const artistCounts = new Map<string, number>();

      while (diverse.length < limit && available.length > 0) {
        available.forEach(item => {
          let penalty = 0;
          const trackArtists = item.track.artists || [];
          trackArtists.forEach((a: any) => {
            const count = artistCounts.get(a.name) || 0;
            penalty += (count * 15);
          });
          item.currentScore = item.score - penalty;
        });

        available.sort((a, b) => b.currentScore - a.currentScore);
        const picked = available.shift();
        if (!picked) break;

        const trackArtists = picked.track.artists || [];
        trackArtists.forEach((a: any) => {
          artistCounts.set(a.name, (artistCounts.get(a.name) || 0) + 1);
        });

        diverse.push({
          ...picked.track,
          reason: reasonGenerator(picked),
        });
      }
      return diverse;
    };

    const history = await prisma.listeningHistory.findMany({
      where: { userId },
      orderBy: { timestamp: 'desc' },
      take: 20,
    });
    
    // 1. Good Morning / Afternoon / Evening
    const hour = new Date().getHours();
    let timeTitle = 'Good Afternoon';
    let timeVibe = 'focus';
    if (hour >= 18 || hour < 4) {
      timeTitle = 'Good Evening';
      timeVibe = 'chill';
    } else if (hour >= 5 && hour < 12) {
      timeTitle = 'Good Morning';
      timeVibe = 'energy';
    }

    const timeTracks = getDiverseTracksForSection(
      (s) => {
        const g = (s.track.genre || '').toLowerCase();
        return timeVibe === 'energy' ? (g.includes('pop') || g.includes('dance')) : (g.includes('lofi') || g.includes('chill') || g.includes('acoustic'));
      },
      () => `Matches your ${timeTitle.split(' ')[1].toLowerCase()} vibe`,
      10
    );
    // Fallback if empty
    const finalTimeTracks = timeTracks.length > 0 ? timeTracks : getDiverseTracksForSection(() => true, () => 'Recommended for you', 10);
    sections.push({
      id: 'time-of-day',
      title: timeTitle,
      subtitle: 'Personalized picks to start right',
      type: 'tracks',
      items: await MusicService.populateLikes(finalTimeTracks, userId),
    });

    // 2. Recently Played
    if (history.length > 0) {
      const recentIds = Array.from(new Set(history.map((h: any) => h.trackId))) as string[];
      const recentTracks = await this.saavn.getTracks(recentIds.slice(0, 10));
      sections.push({
        id: 'recently-played',
        title: 'Recently Played',
        subtitle: 'Jump back in',
        type: 'tracks',
        items: await MusicService.populateLikes(recentTracks, userId),
      });
    }

    // 3. Because You Like...
    // getTopPlayedArtist and favouriteArtists both return a real Saavn artist
    // ID (see their own docs), not a name — match candidates by id, then
    // resolve the display name from whichever track actually matched, same
    // id-not-name fix already applied in getRecommendedAlbums/Artists.
    const topArtistId = await this.getTopPlayedArtist(userId);
    const targetArtistId = topArtistId || (selectedArtists.length > 0 ? selectedArtists[0] : null);
    if (targetArtistId) {
      let targetArtistName = targetArtistId;
      const artistRecs = getDiverseTracksForSection(
        (s) => {
          const trackArtists = s.track.artists || [];
          const match = trackArtists.find((a: any) => a.id === targetArtistId);
          if (match) targetArtistName = match.name;
          return !!match;
        },
        () => `Featuring ${targetArtistName}`,
        10
      );
      if (artistRecs.length > 0) {
        sections.push({
          id: 'because-you-like',
          title: `Because You Like ${targetArtistName}`,
          subtitle: 'Dive deeper into their sound',
          type: 'tracks',
          items: await MusicService.populateLikes(artistRecs, userId),
        });
      }
    }

    // 4. Continue Listening
    // A skip is also logged as an incomplete play; a skipped song isn't one to "continue".
    const rejectedIds = await this.getRejectedTrackIds(userId);
    const incomplete = history.filter((h: any) => h.completedSong === false && !rejectedIds.has(h.trackId));
    if (incomplete.length > 0) {
      const incIds = Array.from(new Set(incomplete.map((h: any) => h.trackId))) as string[];
      const incTracks = await this.saavn.getTracks(incIds.slice(0, 10));
      sections.push({
        id: 'continue-listening',
        title: 'Continue Listening',
        subtitle: 'Pick up where you left off',
        type: 'tracks',
        items: await MusicService.populateLikes(incTracks, userId),
      });
    }

    // 5. Hidden Gems (< 100k plays)
    const hiddenGems = getDiverseTracksForSection(
      (s) => s.track.playCount < 100000,
      () => 'Undiscovered masterpiece',
      10
    );
    if (hiddenGems.length > 0) {
      sections.push({
        id: 'hidden-gems',
        title: 'Hidden Gems',
        subtitle: 'Lesser known tracks tailored to your taste',
        type: 'tracks',
        items: await MusicService.populateLikes(hiddenGems, userId),
      });
    }

    // 6. Trending Near You (Trending + Language filter)
    const trendingLocal = getDiverseTracksForSection(
      (s) => s.isTrending && selectedLanguages.some((lang: string) => (s.track.genre || '').toLowerCase().includes(lang.toLowerCase())),
      () => 'Trending in your language',
      10
    );
    if (trendingLocal.length > 0) {
      sections.push({
        id: 'trending-near-you',
        title: 'Trending Near You',
        subtitle: 'Hot tracks right now',
        type: 'tracks',
        items: await MusicService.populateLikes(trendingLocal, userId),
      });
    }

    // 7. New Releases
    const freshReleases = getDiverseTracksForSection(
      (s) => s.isNewRelease === true,
      () => 'Brand new music',
      10
    );
    if (freshReleases.length > 0) {
      sections.push({
        id: 'new-releases',
        title: 'New Releases',
        subtitle: 'Fresh drops',
        type: 'tracks',
        items: await MusicService.populateLikes(freshReleases, userId),
      });
    }

    // 8. Discover Weekly — reuses the `scored` pool already built above
    // instead of rebuilding it (see buildDiscoverWeekly's docstring).
    const discoverTracks = await this.buildDiscoverWeekly(userId, scored);
    if (discoverTracks.length > 0) {
      sections.push({
        id: 'discover-weekly',
        title: 'Discover Weekly',
        subtitle: 'New tracks you have never heard',
        type: 'tracks',
        items: discoverTracks.slice(0, 10),
      });
    }

    await this.cacheDashboardSections(userId, sections);
    return sections;
  }

  /**
   * Helper to cache dashboard sections
   */
  private static async cacheDashboardSections(userId: string, sections: any[]): Promise<void> {
    const cacheExpires = new Date(Date.now() + 5 * 60 * 1000); // 5 minutes TTL
    for (const section of sections) {
      await prisma.recommendationCache.upsert({
        where: {
          userId_sectionType: { userId, sectionType: section.id },
        },
        update: {
          cachedData: {
            title: section.title,
            subtitle: section.subtitle,
            type: section.type,
            items: section.items,
          },
          expiresAt: cacheExpires,
        },
        create: {
          userId,
          sectionType: section.id,
          cachedData: {
            title: section.title,
            subtitle: section.subtitle,
            type: section.type,
            items: section.items,
          },
          expiresAt: cacheExpires,
        },
      });
    }
  }

  /**
   * Fetch candidates from multiple sources
   */
  private static async getCandidatePool(userId: string): Promise<any[]> {
    const candidates: any[] = [];
    const seen = new Set<string>();

    const addTrack = (track: any) => {
      if (track && !seen.has(track.id)) {
        seen.add(track.id);
        candidates.push(track);
      }
    };

    try {
      const prefs = await this.getUserPreferences(userId);
      const languages = prefs?.favouriteLanguages || [];
      const queryLangs = languages.length > 0 ? languages : ['english', 'hindi'];
      
      const trending = await this.saavn.getTrendingTracks(queryLangs);
      trending.forEach(addTrack);

      // Favourite genres never otherwise reach the candidate pool — scoring
      // alone can't surface a genre the trending/new-release pool doesn't
      // contain any tracks of. Seed the pool directly so updating genre
      // preferences actually changes what shows up, not just the ranking.
      const favouriteGenres = prefs?.favouriteGenres || [];
      const genreSeededIds = new Set<string>();
      if (favouriteGenres.length > 0) {
        const genreTracks = await this.saavn.getRecommendationsByGenres(favouriteGenres, 30);
        genreTracks.forEach((t: any) => { if (t) genreSeededIds.add(t.id); });
        genreTracks.forEach(addTrack);
      }

      const newReleases = await this.saavn.getNewReleases(queryLangs);
      newReleases.forEach((album: any) => {
        if (album.tracks) {
          album.tracks.forEach(addTrack);
        }
      });

      // The listener's own sources, side by side: one after another they took most of the wait. One that fails is
      // left out; the others still count.
      const own: (() => Promise<any[]>)[] = [
        async () => {
          const likes = await prisma.likedTrack.findMany({ where: { userId }, orderBy: { createdAt: 'desc' }, take: 20 });
          if (likes.length === 0) return [];
          const likedTracks = await this.saavn.getTracks(likes.map((l) => l.trackId));
          const genres = Array.from(new Set(likedTracks.map((t) => t.genre).filter(Boolean)));
          const artists = Array.from(new Set(likedTracks.flatMap((t) => t.artists?.map((a: any) => a.name) || [])));
          if (genres.length === 0 && artists.length === 0) return likedTracks;
          return [...likedTracks, ...(await this.saavn.getRecommendations(genres.slice(0, 3), artists.slice(0, 3), 30))];
        },
        async () => {
          const searches = await prisma.searchHistory.findMany({ where: { userId }, orderBy: { createdAt: 'desc' }, take: 5 });
          // Songs only: a full search asks JioSaavn five times.
          const found = await Promise.allSettled(searches.map((s) => this.saavn.getRecommendationsByGenres([s.query], 10)));
          return found.flatMap((r) => (r.status === 'fulfilled' ? r.value : []));
        },
        async () => {
          // Their strongest artists: a catalog id, or a name when typed in Settings.
          const topTracks = (prefs?.favouriteArtists || []).slice(0, 3).map(async (artist: string) => {
            if (/^\d+$/.test(artist)) return this.saavn.getArtistTopTracks(artist).catch(() => []);
            const [match] = (await this.saavn.search(artist)).artists || [];
            return match ? this.saavn.getArtistTopTracks(match.id) : [];
          });
          return (await Promise.all(topTracks)).flat();
        },
        async () => {
          // The learned model's own picks: scoring can only rank what's in the pool.
          const picks = await getPrecomputedScores(userId, 50);
          return picks.length > 0 ? this.saavn.getTracks(picks.map((p) => p.trackId)) : [];
        },
      ];
      for (const source of await Promise.allSettled(own.map((load) => load()))) {
        if (source.status === 'fulfilled') source.value.forEach(addTrack);
        else logger.warn('Song suggestions: one source failed and was left out:', source.reason);
      }

      // Filter candidates by preferred languages (strict requirement) —
      // genre-seeded tracks are exempt, since Saavn's "genre" field is
      // really a language tag and a real genre match shouldn't be thrown
      // out for happening to carry a different language tag.
      if (languages.length > 0) {
        const lowerLangs = languages.map((l: string) => l.toLowerCase());
        const filteredCandidates = candidates.filter(track => {
          if (genreSeededIds.has(track.id)) return true;
          const trackLang = (track.genre || '').toLowerCase();
          return lowerLangs.some((l: string) => trackLang.includes(l) || l.includes(trackLang));
        });
        return dedupeById(filteredCandidates);
      }
    } catch (err) {
      logger.error('Error generating candidate pool:', err);
    }

    return dedupeById(candidates);
  }

  /**
   * Deterministic Scoring Engine (Max 100 points)
   * - 35% Listening History
   * - 20% Favorite Genres
   * - 15% Favorite Artists
   * - 10% Liked Songs
   * - 10% Recently Played
   * - 5% Time of Day
   * - 5% Trending Songs
   */
  /**
   * Scores candidate tracks for a user.
   *
   * Primary signal is the precomputed blended CF + content-based score from
   * `RecommendationScores` (written periodically by the recommendation
   * cron — see src/jobs/recommendationCron.ts and RECOMMENDATIONS.md). This
   * is where the actual "learning" happens; nothing heavy runs in this
   * request path.
   *
   * Candidates outside the precomputed set (e.g. brand new tracks, or a
   * user the cron hasn't scored yet) fall back to a light live
   * content-based score. On top of whichever base score applies, we still
   * apply small real-time adjustments — liked/recently-played nudges, time
   * of day, and live trending — since those reflect "right now" rather than
   * a learned preference and don't belong in a periodically-refreshed model.
   */
  private static async scoreCandidates(userId: string, candidates: any[]): Promise<any[]> {
    const scored: any[] = [];

    try {
      const [precomputed, likes, recentlyPlayed, genreRows, artistRows] = await Promise.all([
        getPrecomputedScores(userId, 1000),
        prisma.likedTrack.findMany({ where: { userId } }),
        prisma.listeningHistory.findMany({
          where: { userId },
          orderBy: { timestamp: 'desc' },
          take: 50,
        }),
        prisma.genreAffinity.findMany({ where: { userId } }),
        prisma.artistAffinity.findMany({ where: { userId } }),
      ]);
      const rejectedIds = await this.getRejectedTrackIds(userId);

      const precomputedMap = new Map(precomputed.map((p) => [p.trackId, p]));
      const likedIds = new Set(likes.map((l) => l.trackId));
      const recentIds = new Set(recentlyPlayed.map((r: any) => r.trackId));
      const affinities: AffinityMaps = {
        genreAffinity: new Map(genreRows.map((g) => [g.genre.toLowerCase(), g.score])),
        artistAffinity: new Map(artistRows.map((a) => [a.artistId, a.score])),
      };

      const currentHour = new Date().getHours();
      const isMorning = currentHour >= 5 && currentHour < 12;
      const isEvening = currentHour >= 18 || currentHour < 5;

      // Live trending, kept as a real-time signal (last 24h), separate from the periodic model.
      const oneDayAgo = new Date(Date.now() - 24 * 60 * 60 * 1000);
      const trendingGroups = await prisma.listeningHistory.groupBy({
        by: ['trackId'],
        where: { timestamp: { gte: oneDayAgo } },
        _count: { trackId: true },
        orderBy: { _count: { trackId: 'desc' } },
        take: 100,
      });
      const globalTrendingIds = new Set(trendingGroups.map((g: any) => g.trackId));

      for (const track of candidates) {
        if (rejectedIds.has(track.id) && !likedIds.has(track.id)) continue;
        const precomputedEntry = precomputedMap.get(track.id);
        let baseScore: number; // 0..1
        let reason: string;

        if (precomputedEntry) {
          baseScore = precomputedEntry.score;
          reason = precomputedEntry.reason || 'Recommended for you';
        } else {
          const contentScore = contentBasedScore(track, affinities);
          baseScore = contentScore * 0.6; // discount vs. a model-backed pick
          reason = contentScore > 0 ? 'Matches your favorite genres and artists' : 'Popular pick for you';
        }

        let score = baseScore * 100;
        const reasons = [reason];

        if (likedIds.has(track.id)) {
          score += 10;
          reasons.unshift('From your liked songs');
        }
        if (recentIds.has(track.id)) {
          score += 5;
        }

        const genre = (track.genre || '').toLowerCase();
        if (isMorning && (genre.includes('pop') || genre.includes('energy') || genre.includes('workout') || genre.includes('dance'))) {
          score += 5;
          reasons.push('Great for your morning');
        } else if (isEvening && (genre.includes('lofi') || genre.includes('chill') || genre.includes('acoustic') || genre.includes('jazz'))) {
          score += 5;
          reasons.push('Perfect for the evening');
        }

        const isTrending = globalTrendingIds.has(track.id) || track.isTrending || track.playCount > 1000000;
        if (isTrending) {
          score += 5;
        }

        score = Math.min(100, Math.max(0, score));

        scored.push({
          track,
          score,
          reason: reasons[0] || 'Recommended for you',
          isNewRelease: track.year === new Date().getFullYear(),
          isTrending,
        });
      }
    } catch (err) {
      logger.error('Error scoring candidates:', err);
    }

    return scored;
  }

  /**
   * Tracks the user disliked or skipped: never offered back as a
   * recommendation (a like still wins, see scoreCandidates). Same rule the
   * smart queue already uses in MusicService.
   */
  private static async getRejectedTrackIds(userId: string): Promise<Set<string>> {
    const [disliked, skipped] = await Promise.all([
      prisma.dislikedSong.findMany({ where: { userId }, select: { trackId: true } }),
      prisma.skippedSongs.findMany({ where: { userId }, select: { trackId: true } }),
    ]);
    return new Set([...disliked, ...skipped].map((r) => r.trackId));
  }

  /**
   * Helper to fetch User top played artist
   */
  private static async getTopPlayedArtist(userId: string): Promise<string | null> {
    const history = await prisma.listeningHistory.findMany({
      where: { userId, completedSong: true },
      select: { artistId: true },
    });

    if (history.length === 0) return null;

    const counts = new Map<string, number>();
    history.forEach((h: any) => {
      if (h.artistId) {
        counts.set(h.artistId, (counts.get(h.artistId) || 0) + 1);
      }
    });

    let topArtist: string | null = null;
    let maxCount = 0;
    counts.forEach((count, artist) => {
      if (count > maxCount) {
        maxCount = count;
        topArtist = artist;
      }
    });

    return topArtist;
  }


  /**
   * Smart Queue Generator
   */
  public static async generateSmartQueue(
    userId: string,
    currentContext: { trackId: string, artistName: string, genre?: string, mood?: string }
  ): Promise<any[]> {
    const { trackId, artistName, genre, mood } = currentContext;
    const candidates: any[] = [];
    const seen = new Set<string>();

    const addTrack = (t: any) => {
      if (t && !seen.has(t.id) && t.id !== trackId) {
        seen.add(t.id);
        candidates.push(t);
      }
    };

    try {
      // 1. Fetch related artists tracks
      const searchRes = await this.saavn.search(artistName);
      if (searchRes.artists && searchRes.artists[0]) {
        const topTracks = await this.saavn.getArtistTopTracks(searchRes.artists[0].id);
        topTracks.forEach(addTrack);
        
        const related = await this.saavn.getRelatedArtists(searchRes.artists[0].id);
        for (const rel of related.slice(0, 3)) {
          const relTracks = await this.saavn.getArtistTopTracks(rel.id);
          relTracks.forEach(addTrack);
        }
      }

      // 2. Fetch genre/mood hits
      if (genre || mood) {
        const query = mood ? `${mood} ${genre || ''}` : `${genre} hits`;
        const genreSearch = await this.saavn.search(query.trim());
        if (genreSearch.tracks) {
          genreSearch.tracks.forEach(addTrack);
        }
      }

      // 3. User top recommended pool
      const pool = await this.getCandidatePool(userId);
      pool.forEach(addTrack);

      // --- Scoring ---
      const scored: any[] = [];
      const history = await prisma.listeningHistory.findMany({ where: { userId } });
      const historyIds = new Set(history.map((h: any) => h.trackId));
      const precomputedScores = new Map(
        (await getPrecomputedScores(userId, 1000)).map((p) => [p.trackId, p.score])
      );

      const oneDayAgo = new Date(Date.now() - 24 * 60 * 60 * 1000);
      const trendingGroups = await prisma.listeningHistory.groupBy({
        by: ['trackId'],
        where: { timestamp: { gte: oneDayAgo } },
        _count: { trackId: true },
        orderBy: { _count: { trackId: 'desc' } },
        take: 100,
      });
      const globalTrendingIds = new Set(trendingGroups.map((g: any) => g.trackId));

      for (const track of candidates) {
        let score = 0;
        const reasons = [];

        // Current Artist & Related (30%)
        const trackArtists = (track.artists || []).map((a: any) => a.name.toLowerCase());
        if (trackArtists.some((name: string) => name.includes(artistName.toLowerCase()) || artistName.toLowerCase().includes(name))) {
          score += 30;
          reasons.push(`Similar to ${artistName}`);
        } else {
           score += 10; // Related artist fallback
        }

        // Current Genre (25%)
        const trackGenre = (track.genre || '').toLowerCase();
        if (genre && (trackGenre.includes(genre.toLowerCase()) || genre.toLowerCase().includes(trackGenre))) {
          score += 25;
          reasons.push(`Matches current vibe`);
        }

        // Mood (15%)
        if (mood && (track.title.toLowerCase().includes(mood.toLowerCase()) || trackGenre.includes(mood.toLowerCase()))) {
          score += 15;
          reasons.push(`Matches your mood`);
        }

        // History Affinity (20%)
        if (historyIds.has(track.id)) {
          score += 20;
          reasons.push(`From your history`);
        }

        // Popularity (10%)
        if (globalTrendingIds.has(track.id) || track.playCount > 500000) {
          score += 10;
          if (reasons.length === 0) reasons.push(`Popular choice`);
        }

        // Learned baseline preference (up to +15), from the periodically-recomputed model
        const learnedScore = precomputedScores.get(track.id);
        if (learnedScore !== undefined) {
          score += learnedScore * 15;
        }

        scored.push({
          track,
          score,
          explanation: reasons[0] || 'Recommended next'
        });
      }

      // Anti-Repetition Penalty — recompute each artist's running penalty
      // before every pick (same pattern as the reference implementation in
      // computeDashboardRecommendations' getDiverseTracksForSection), so an
      // already-picked artist's remaining tracks actually drop in the
      // ranking instead of the penalty being calculated once against an
      // empty count map and then discarded.
      const finalQueue = [];
      const artistCounts = new Map<string, number>();
      const remaining = [...scored];

      while (finalQueue.length < 20 && remaining.length > 0) {
        remaining.forEach((item) => {
          let penalty = 0;
          const trackArtists = item.track.artists || [];
          trackArtists.forEach((a: any) => {
            const count = artistCounts.get(a.name) || 0;
            penalty += (count * 25); // -25 penalty for each previous play
          });
          item.currentScore = item.score - penalty;
        });

        remaining.sort((a, b) => b.currentScore - a.currentScore);
        const picked = remaining.shift();
        if (!picked) break;

        const trackArtists = picked.track.artists || [];
        trackArtists.forEach((a: any) => {
          artistCounts.set(a.name, (artistCounts.get(a.name) || 0) + 1);
        });

        finalQueue.push({
          ...picked.track,
          explanation: picked.explanation
        });
      }

      return await MusicService.populateLikes(finalQueue, userId);

    } catch (err) {
      return [];
    }
  }
}
