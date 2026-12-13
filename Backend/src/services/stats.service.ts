import { prisma } from '@config/database';
import { SaavnService } from './saavn.service';
import { MusicService } from './music.service';
import { withCache } from '@utils/cache';
import { logger } from '@utils/logger';

const TOP_N = 5;
/** The same song "finished" twice within this long, with the same listening time, is one play reported twice (two open tabs, say). */
const DUPLICATE_MS = 30_000;
const CATALOG_BATCH = 100;

export interface ListeningStats {
  month: string; // YYYY-MM
  minutesListened: number;
  plays: number;
  skips: number;
  uniqueTracks: number;
  uniqueArtists: number;
  topTracks: { track: any; plays: number }[];
  topArtists: { id: string; name: string; image: string | null; plays: number }[];
  topLanguages: { name: string; plays: number }[];
}

/**
 * [start, end) of a "YYYY-MM" month in the listener's time zone, given as
 * minutes east of UTC (India: 330). In UTC, a play at 1 a.m. IST on the 1st
 * would count toward the month before.
 */
export function monthRange(month: string, tzOffsetMinutes = 0): { start: Date; end: Date } {
  const [y, m] = month.split('-').map(Number);
  const shift = tzOffsetMinutes * 60_000;
  return { start: new Date(Date.UTC(y, m - 1, 1) - shift), end: new Date(Date.UTC(y, m, 1) - shift) };
}

export const currentMonth = (tzOffsetMinutes = 0) => new Date(Date.now() + tzOffsetMinutes * 60_000).toISOString().slice(0, 7);

/** Drops rows repeating an earlier one: same song, same listening time, within DUPLICATE_MS. Rows in time order. */
export function withoutDuplicates<T extends { trackId: string; timestamp: Date }>(rows: T[], seconds: (row: T) => number): T[] {
  const kept = new Map<string, { at: number; seconds: number }>();
  return rows.filter((row) => {
    const at = row.timestamp.getTime();
    const prev = kept.get(row.trackId);
    if (prev && at - prev.at < DUPLICATE_MS && prev.seconds === seconds(row)) return false;
    kept.set(row.trackId, { at, seconds: seconds(row) });
    return true;
  });
}

export interface YearInReview {
  year: number;
  /** First local day with a listen or skip this year, YYYY-MM-DD: history may start mid-year. */
  firstListen: string | null;
  minutesListened: number;
  plays: number;
  skips: number;
  uniqueTracks: number;
  uniqueArtists: number;
  /** Artists heard this year but never before it; null when there's no history from before the year to compare with. */
  newArtists: number | null;
  topTracks: { track: any; plays: number }[];
  topArtists: { id: string; name: string; image: string | null; plays: number }[];
  topLanguages: { name: string; plays: number }[];
  /** All 12 months, minutes as the stats page shows them for that month. */
  months: { month: string; minutes: number; plays: number }[];
  peakMonth: string | null;
  /** Most consecutive local days with at least one finished song. */
  longestStreak: { days: number; start: string; end: string } | null;
  /** Finished songs by local hour: morning 5-12, afternoon 12-17, evening 17-21, night 21-5. */
  timeOfDay: Record<TimeOfDay, number>;
}

export type TimeOfDay = 'morning' | 'afternoon' | 'evening' | 'night';

/** [start, end) of a calendar year in the listener's time zone (see monthRange). */
export function yearRange(year: number, tzOffsetMinutes = 0): { start: Date; end: Date } {
  return { start: monthRange(`${year}-01`, tzOffsetMinutes).start, end: monthRange(`${year + 1}-01`, tzOffsetMinutes).start };
}

const DAY_MS = 86_400_000;
const partOfDay = (hour: number): TimeOfDay => (hour >= 5 && hour < 12 ? 'morning' : hour >= 12 && hour < 17 ? 'afternoon' : hour >= 17 && hour < 21 ? 'evening' : 'night');

type PlayRow = { trackId: string; artistId: string | null; genre: string | null; sessionDuration: number | null; timestamp: Date };
type SkipRow = { trackId: string; skipTime: number; timestamp: Date };

/**
 * The year's numbers that need no catalog lookups, from its rows (in time
 * order). Duplicates are dropped month by month and minutes rounded month by
 * month, exactly as getMonthlyStats does, so the year adds up to its months.
 */
export function summarizeYear(year: number, playRows: PlayRow[], skipRows: SkipRow[], tzOffsetMinutes = 0) {
  const local = (d: Date) => new Date(d.getTime() + tzOffsetMinutes * 60_000).toISOString();
  const inMonth = <T extends { timestamp: Date }>(rows: T[], month: string) => rows.filter((r) => local(r.timestamp).startsWith(month));

  const plays: PlayRow[] = [];
  let skips = 0;
  const months = Array.from({ length: 12 }, (_, i) => {
    const month = `${year}-${String(i + 1).padStart(2, '0')}`;
    const p = withoutDuplicates(inMonth(playRows, month), (r) => r.sessionDuration ?? 0);
    const s = withoutDuplicates(inMonth(skipRows, month), (r) => r.skipTime);
    plays.push(...p);
    skips += s.length;
    const seconds = p.reduce((sum, r) => sum + (r.sessionDuration ?? 0), 0) + s.reduce((sum, r) => sum + r.skipTime, 0);
    return { month, minutes: Math.round(seconds / 60), plays: p.length };
  });

  const peak = months.reduce((best, m) => (m.minutes > best.minutes ? m : best), months[0]);

  let longestStreak: YearInReview['longestStreak'] = null;
  const days = [...new Set(plays.map((p) => local(p.timestamp).slice(0, 10)))].sort();
  for (let i = 0, runStart = 0; i < days.length; i++) {
    if (i > 0 && Date.parse(days[i]) - Date.parse(days[i - 1]) !== DAY_MS) runStart = i;
    const length = i - runStart + 1;
    if (!longestStreak || length > longestStreak.days) longestStreak = { days: length, start: days[runStart], end: days[i] };
  }

  const timeOfDay: Record<TimeOfDay, number> = { morning: 0, afternoon: 0, evening: 0, night: 0 };
  for (const p of plays) timeOfDay[partOfDay(Number(local(p.timestamp).slice(11, 13)))]++;

  const first = [playRows[0]?.timestamp, skipRows[0]?.timestamp].filter((d): d is Date => !!d).sort((a, b) => +a - +b)[0];

  return {
    plays,
    skips,
    months,
    minutesListened: months.reduce((sum, m) => sum + m.minutes, 0),
    peakMonth: peak.minutes > 0 ? peak.month : null,
    longestStreak,
    timeOfDay,
    firstListen: first ? local(first).slice(0, 10) : null,
  };
}

/** Ids ranked by how often they appear, ties broken by first appearance. */
function rank(ids: (string | null)[]): { id: string; plays: number }[] {
  const counts = new Map<string, number>();
  for (const id of ids) if (id) counts.set(id, (counts.get(id) ?? 0) + 1);
  return [...counts].map(([id, plays]) => ({ id, plays })).sort((a, b) => b.plays - a.plays);
}

export class StatsService {
  /**
   * A month of listening: completed plays (history rows with completedSong)
   * plus time spent before skipping. Skips also leave a history row, but
   * without a duration or artist, so they're counted from SkippedSongs.
   */
  public static async getMonthlyStats(userId: string, month?: string, tzOffsetMinutes = 0): Promise<ListeningStats> {
    const thisMonth = currentMonth(tzOffsetMinutes);
    month ??= thisMonth;
    // A finished month never changes; the current one is cached briefly.
    const stats = await withCache(
      `stats:v2:${userId}:${month}:${tzOffsetMinutes}`,
      month < thisMonth ? 30 * 24 * 3600 : 10 * 60,
      () => this.compute(userId, month, tzOffsetMinutes)
    );
    return this.withLikes(stats, userId);
  }

  /** The year in review ("Wrapped"), counted the way getMonthlyStats counts a month. */
  public static async getYearInReview(userId: string, year?: number, tzOffsetMinutes = 0): Promise<YearInReview> {
    const thisYear = Number(currentMonth(tzOffsetMinutes).slice(0, 4));
    year ??= thisYear;
    const stats = await withCache(
      `wrapped:v1:${userId}:${year}:${tzOffsetMinutes}`,
      year < thisYear ? 30 * 24 * 3600 : 10 * 60,
      () => this.computeYear(userId, year, tzOffsetMinutes)
    );
    return this.withLikes(stats, userId);
  }

  // Like state changes independently of the period, so it's applied after the cache.
  private static async withLikes<T extends { topTracks: { track: any; plays: number }[] }>(stats: T, userId: string): Promise<T> {
    const liked = await MusicService.populateLikes(stats.topTracks.map((t) => t.track), userId);
    return { ...stats, topTracks: stats.topTracks.map((t, i) => ({ ...t, track: liked[i] })) };
  }

  private static async rows(userId: string, start: Date, end: Date) {
    const timestamp = { gte: start, lt: end };
    return Promise.all([
      prisma.listeningHistory.findMany({
        where: { userId, timestamp, completedSong: true },
        select: { trackId: true, artistId: true, genre: true, sessionDuration: true, timestamp: true },
        orderBy: { timestamp: 'asc' },
      }),
      prisma.skippedSongs.findMany({
        where: { userId, timestamp },
        select: { trackId: true, skipTime: true, timestamp: true },
        orderBy: { timestamp: 'asc' },
      }),
    ]);
  }

  /** Catalog songs by id, cached, in batches. */
  private static async catalog(ids: string[]): Promise<Map<string, any>> {
    const saavn = SaavnService.getInstance();
    const batches = await Promise.all(
      Array.from({ length: Math.ceil(ids.length / CATALOG_BATCH) }, (_, i) =>
        saavn.getTracksCached(ids.slice(i * CATALOG_BATCH, (i + 1) * CATALOG_BATCH))
      )
    );
    return new Map<string, any>(batches.flat().map((t: any) => [t.id, t]));
  }

  // Who sings the song (see mapTrack's performers): history rows only keep
  // the first-listed artist, often the composer or lyricist.
  private static artistsOf(play: { trackId: string; artistId: string | null }, byId: Map<string, any>): (string | null)[] {
    const credited: { id: string }[] | undefined = byId.get(play.trackId)?.performers ?? byId.get(play.trackId)?.artists;
    return (credited?.length ? credited.map((a) => a.id) : [play.artistId]).filter((id) => id !== 'unknown-artist');
  }

  /** Top songs and artists of a set of plays. */
  private static async topLists(plays: { trackId: string; artistId: string | null }[]) {
    const trackRank = rank(plays.map((p) => p.trackId));
    const byId = await this.catalog(trackRank.map((t) => t.id));
    const artistRank = rank(plays.flatMap((p) => this.artistsOf(p, byId)));

    const saavn = SaavnService.getInstance();
    const artists = await Promise.all(
      artistRank.slice(0, TOP_N).map(async ({ id, plays: count }) => {
        try {
          const artist = await saavn.getArtist(id);
          return artist ? { id, name: artist.name as string, image: (artist.image as string) ?? null, plays: count } : null;
        } catch (err) {
          logger.warn(`Stats: couldn't load artist ${id}:`, err);
          return null;
        }
      })
    );

    return {
      artistIds: artistRank.map((a) => a.id),
      uniqueTracks: trackRank.length,
      uniqueArtists: artistRank.length,
      topTracks: trackRank.slice(0, TOP_N).filter((t) => byId.has(t.id)).map((t) => ({ track: byId.get(t.id), plays: t.plays })),
      topArtists: artists.filter((a): a is NonNullable<typeof a> => a !== null),
    };
  }

  private static async compute(userId: string, month: string, tzOffsetMinutes: number): Promise<ListeningStats> {
    const { start, end } = monthRange(month, tzOffsetMinutes);
    const [playRows, skipRows] = await this.rows(userId, start, end);
    const plays = withoutDuplicates(playRows, (p) => p.sessionDuration ?? 0);
    const skips = withoutDuplicates(skipRows, (s) => s.skipTime);

    const seconds =
      plays.reduce((sum, p) => sum + (p.sessionDuration ?? 0), 0) + skips.reduce((sum, s) => sum + s.skipTime, 0);
    const { uniqueTracks, uniqueArtists, topTracks, topArtists } = await this.topLists(plays);
    const languageRank = rank(plays.map((p) => p.genre?.toLowerCase() ?? null));

    return {
      month,
      minutesListened: Math.round(seconds / 60),
      plays: plays.length,
      skips: skips.length,
      uniqueTracks,
      uniqueArtists,
      topTracks,
      topArtists,
      topLanguages: languageRank.slice(0, TOP_N).map((l) => ({ name: l.id, plays: l.plays })),
    };
  }

  private static async computeYear(userId: string, year: number, tzOffsetMinutes: number): Promise<YearInReview> {
    const { start, end } = yearRange(year, tzOffsetMinutes);
    const [[playRows, skipRows], earlier] = await Promise.all([
      this.rows(userId, start, end),
      // Every song finished before the year, for which artists are new this year.
      prisma.listeningHistory.findMany({
        where: { userId, completedSong: true, timestamp: { lt: start } },
        select: { trackId: true, artistId: true },
        distinct: ['trackId'],
      }),
    ]);
    const { plays, ...summary } = summarizeYear(year, playRows, skipRows, tzOffsetMinutes);
    const { artistIds, ...top } = await this.topLists(plays);
    // Language is all the catalog knows about a song's "genre"; "unknown" isn't one.
    const languageRank = rank(plays.map((p) => p.genre?.toLowerCase() ?? null).filter((l) => l !== 'unknown'));

    let newArtists: number | null = null;
    if (earlier.length > 0) {
      const byId = await this.catalog(earlier.map((p) => p.trackId));
      const heardBefore = new Set(earlier.flatMap((p) => this.artistsOf(p, byId)));
      newArtists = artistIds.filter((id) => !heardBefore.has(id)).length;
    }

    return {
      year,
      ...summary,
      plays: plays.length,
      ...top,
      newArtists,
      topLanguages: languageRank.slice(0, TOP_N).map((l) => ({ name: l.id, plays: l.plays })),
    };
  }
}
