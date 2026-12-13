import './setup/saavnMock';
import { saavnMock } from './setup/saavnMock';
import { prismaMock } from './setup/prismaMock';
import { StatsService, summarizeYear, yearRange } from '@services/stats.service';

const IST = 330; // minutes east of UTC
const at = (iso: string) => new Date(iso);
const play = (iso: string, seconds = 180, trackId = 't1', genre: string | null = 'tamil') => ({
  trackId,
  artistId: 'a1',
  genre,
  sessionDuration: seconds,
  timestamp: at(iso),
});
const skip = (iso: string, skipTime = 30, trackId = 't9') => ({ trackId, skipTime, timestamp: at(iso) });

describe('yearRange', () => {
  it("starts and ends the year at the listener's midnight", () => {
    expect(yearRange(2026, 0)).toEqual({ start: at('2026-01-01T00:00:00Z'), end: at('2027-01-01T00:00:00Z') });
    // India: midnight on 1 January is 18:30 UTC on 31 December.
    expect(yearRange(2026, IST)).toEqual({ start: at('2025-12-31T18:30:00Z'), end: at('2026-12-31T18:30:00Z') });
    expect(yearRange(2026, -300)).toEqual({ start: at('2026-01-01T05:00:00Z'), end: at('2027-01-01T05:00:00Z') });
  });
});

describe('summarizeYear', () => {
  it('is empty, not made up, with no rows', () => {
    const s = summarizeYear(2026, [], [], IST);
    expect(s).toMatchObject({ plays: [], skips: 0, minutesListened: 0, peakMonth: null, longestStreak: null, firstListen: null });
    expect(s.timeOfDay).toEqual({ morning: 0, afternoon: 0, evening: 0, night: 0 });
    expect(s.months).toHaveLength(12);
  });

  it("puts plays in the listener's month and day, not UTC's", () => {
    // 19:00 UTC on 31 Jan is 00:30 on 1 Feb in India.
    const s = summarizeYear(2026, [play('2026-01-31T19:00:00Z')], [], IST);
    expect(s.months[0].plays).toBe(0);
    expect(s.months[1]).toEqual({ month: '2026-02', minutes: 3, plays: 1 });
    expect(s.firstListen).toBe('2026-02-01');
    expect(s.timeOfDay.night).toBe(1);
  });

  it('counts skipped time in minutes but not as plays, rounding month by month like the stats page', () => {
    // Two months of 90 s are 2 + 2 minutes on the stats page, so 4 for the year, not round(200 s / 60) = 3.
    const s = summarizeYear(2026, [play('2026-01-05T10:00:00Z', 90), play('2026-02-05T10:00:00Z', 90)], [skip('2026-03-01T10:00:00Z', 20)], 0);
    expect(s.months.slice(0, 3).map((m) => m.minutes)).toEqual([2, 2, 0]);
    expect(s.minutesListened).toBe(4);
    expect(s.plays).toHaveLength(2);
    expect(s.skips).toBe(1);
  });

  it('drops a play reported twice within 30 seconds, as the monthly stats do', () => {
    const s = summarizeYear(2026, [play('2026-05-01T10:00:00Z'), play('2026-05-01T10:00:10Z'), play('2026-05-01T10:10:00Z')], [], 0);
    expect(s.plays).toHaveLength(2);
    expect(s.minutesListened).toBe(6);
  });

  it('picks the month with the most minutes, the earlier one on a tie', () => {
    const s = summarizeYear(
      2026,
      [play('2026-03-01T10:00:00Z', 600), play('2026-07-01T10:00:00Z', 600), play('2026-09-01T10:00:00Z', 60)],
      [],
      0
    );
    expect(s.peakMonth).toBe('2026-03');
  });

  it('finds the longest run of consecutive local days, across a month end', () => {
    const s = summarizeYear(
      2026,
      [
        play('2026-01-10T10:00:00Z'),
        play('2026-01-30T10:00:00Z'),
        play('2026-01-31T10:00:00Z'),
        play('2026-01-31T12:00:00Z', 200, 't2'), // same day twice: still one day
        play('2026-02-01T10:00:00Z'),
        play('2026-02-05T10:00:00Z'),
      ],
      [],
      0
    );
    expect(s.longestStreak).toEqual({ days: 3, start: '2026-01-30', end: '2026-02-01' });
  });

  it('uses local days for streaks: 23:30 and 00:30 IST are two days', () => {
    const s = summarizeYear(2026, [play('2026-04-10T18:00:00Z'), play('2026-04-10T19:00:00Z')], [], IST);
    expect(s.longestStreak).toEqual({ days: 2, start: '2026-04-10', end: '2026-04-11' });
    expect(summarizeYear(2026, [play('2026-04-10T18:00:00Z'), play('2026-04-10T19:00:00Z')], [], 0).longestStreak?.days).toBe(1);
  });

  it('buckets the local hour into parts of the day', () => {
    // IST hours: 05:30 morning, 11:59 morning, 12:30 afternoon, 17:30 evening, 21:30 night, 04:30 night.
    const s = summarizeYear(
      2026,
      ['2026-06-01T00:00:00Z', '2026-06-01T06:29:00Z', '2026-06-01T07:00:00Z', '2026-06-01T12:00:00Z', '2026-06-01T16:00:00Z', '2026-06-01T23:00:00Z'].map(
        (iso, i) => play(iso, 180, `t${i}`)
      ),
      [],
      IST
    );
    expect(s.timeOfDay).toEqual({ morning: 2, afternoon: 1, evening: 1, night: 2 });
  });

  it('takes the first listen from a skip when it came before any finished song', () => {
    expect(summarizeYear(2026, [play('2026-09-21T10:00:00Z')], [skip('2026-09-20T10:00:00Z')], 0).firstListen).toBe('2026-09-20');
  });
});

describe('StatsService.getYearInReview', () => {
  const track = (id: string, performers: string[]) => ({ id, title: id, performers: performers.map((p) => ({ id: p })) });

  beforeEach(() => {
    prismaMock.likedTrack.findMany.mockResolvedValue([]);
    saavnMock.getArtist.mockImplementation(async (id: string) => ({ id, name: `Artist ${id}`, image: null }));
    saavnMock.getTracksCached.mockImplementation(async (ids: string[]) =>
      ids.map((id) => ({ t1: track('t1', ['x']), t2: track('t2', ['y', 'z']), old: track('old', ['x']) })[id]).filter(Boolean)
    );
  });

  it('asks only for this year, ranks by who sings, and counts artists not heard before the year', async () => {
    prismaMock.listeningHistory.findMany
      .mockResolvedValueOnce([play('2026-02-01T10:00:00Z', 180, 't1'), play('2026-02-02T10:00:00Z', 180, 't1'), play('2026-02-03T10:00:00Z', 180, 't2', 'unknown')] as any)
      .mockResolvedValueOnce([{ trackId: 'old', artistId: 'composer' }] as any);
    prismaMock.skippedSongs.findMany.mockResolvedValue([]);

    const s = await StatsService.getYearInReview('u1', 2026, IST);

    const thisYear = prismaMock.listeningHistory.findMany.mock.calls[0][0] as any;
    expect(thisYear.where).toEqual({ userId: 'u1', completedSong: true, timestamp: { gte: at('2025-12-31T18:30:00Z'), lt: at('2026-12-31T18:30:00Z') } });
    const before = prismaMock.listeningHistory.findMany.mock.calls[1][0] as any;
    expect(before.where).toEqual({ userId: 'u1', completedSong: true, timestamp: { lt: at('2025-12-31T18:30:00Z') } });

    expect(s.plays).toBe(3);
    expect(s.minutesListened).toBe(9);
    expect(s.topTracks.map((t) => [t.track.id, t.plays])).toEqual([['t1', 2], ['t2', 1]]);
    expect(s.topArtists.map((a) => [a.id, a.plays])).toEqual([['x', 2], ['y', 1], ['z', 1]]);
    expect(s.uniqueArtists).toBe(3);
    expect(s.newArtists).toBe(2); // x was heard last year
    expect(s.topLanguages).toEqual([{ name: 'tamil', plays: 2 }]); // "unknown" isn't a language
    expect(s.longestStreak?.days).toBe(3);
  });

  it("leaves newArtists null with no history from before the year to compare with", async () => {
    prismaMock.listeningHistory.findMany.mockResolvedValueOnce([play('2026-02-01T10:00:00Z')] as any).mockResolvedValueOnce([]);
    prismaMock.skippedSongs.findMany.mockResolvedValue([]);
    expect((await StatsService.getYearInReview('u1', 2026, 0)).newArtists).toBeNull();
  });
});
