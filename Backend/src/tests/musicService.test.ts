import './setup/saavnMock';
import { MusicService } from '@services/music.service';
import { prismaMock } from './setup/prismaMock';
import { saavnMock } from './setup/saavnMock';

const track = (overrides: Partial<any> = {}) => ({
  id: 'track-1',
  title: 'Test Song',
  genre: 'pop',
  artists: [{ id: 'artist-1', name: 'Test Artist' }],
  ...overrides,
});

describe('MusicService.getRecommended', () => {
  it('uses explicit favourite genres for a user who has not played or liked anything yet', async () => {
    prismaMock.genreAffinity.findMany.mockResolvedValue([
      { userId: 'user-1', genre: 'jazz', score: 10 } as any,
    ]);
    saavnMock.getRecommendationsByGenres.mockResolvedValue([track({ id: 'jazz-pick' })]);
    prismaMock.likedTrack.findMany.mockResolvedValue([]);
    prismaMock.listeningHistory.findMany.mockResolvedValue([]);
    prismaMock.skippedSongs.findMany.mockResolvedValue([]);
    prismaMock.dislikedSong.findMany.mockResolvedValue([]);

    const result = await MusicService.getRecommended('user-1');

    expect(saavnMock.getRecommendationsByGenres).toHaveBeenCalledWith(['jazz'], 20);
    expect(result.tracks.some((t: any) => t.id === 'jazz-pick')).toBe(true);
    expect(result.basis).toBe('taste');
    expect(saavnMock.getSongSuggestions).not.toHaveBeenCalled();
  });

  it('falls back to likes/history-derived recs when the user has no favourite genres', async () => {
    prismaMock.genreAffinity.findMany.mockResolvedValue([]);
    prismaMock.likedTrack.findMany.mockResolvedValue([{ userId: 'user-1', trackId: 'liked-1' } as any]);
    prismaMock.listeningHistory.findMany.mockResolvedValue([]);
    prismaMock.artistAffinity.findMany.mockResolvedValue([]);
    saavnMock.getTracks.mockResolvedValue([track({ id: 'liked-1', genre: 'hindi' })]);
    saavnMock.getRecommendations.mockResolvedValue([track({ id: 'history-based-pick' })]);

    const result = await MusicService.getRecommended('user-1');

    expect(saavnMock.getRecommendationsByGenres).not.toHaveBeenCalled();
    expect(result.tracks.some((t: any) => t.id === 'history-based-pick')).toBe(true);
    expect(result.personalized).toBe(true);
  });

  it('falls back to generic trending for a user with no genres, likes, or history', async () => {
    prismaMock.genreAffinity.findMany.mockResolvedValue([]);
    prismaMock.likedTrack.findMany.mockResolvedValue([]);
    prismaMock.listeningHistory.findMany.mockResolvedValue([]);
    prismaMock.artistAffinity.findMany.mockResolvedValue([]);
    saavnMock.getRecommendedTracks.mockResolvedValue([track({ id: 'generic-trending' })]);

    const result = await MusicService.getRecommended('user-1');

    expect(result.tracks.some((t: any) => t.id === 'generic-trending')).toBe(true);
    expect(result.personalized).toBe(false);
  });
});

describe('MusicService.getRecommended — from what the user plays', () => {
  const rows = (...ids: string[]) => ids.map((trackId) => ({ trackId })) as any;
  // Each seed's radio: 8 songs by 8 artists, named after the seed.
  const radioOf = (seed: string) =>
    Array.from({ length: 8 }, (_, i) =>
      track({ id: `${seed}-r${i}`, title: `${seed} radio ${i}`, genre: 'tamil', artists: [{ id: `${seed}-a${i}`, name: `${seed} ${i}` }] })
    );

  beforeEach(() => {
    // A saved language used to mean plain trending here, whatever the user played.
    prismaMock.userPreferences.findUnique.mockResolvedValue({ favouriteLanguages: ['Tamil'] } as any);
    prismaMock.listeningHistory.findMany.mockResolvedValue(rows('p1', 'p1', 'p2', 'skipped'));
    prismaMock.likedTrack.findMany.mockResolvedValue(rows('l1'));
    prismaMock.skippedSongs.findMany.mockResolvedValue(rows('skipped', 'p1-r0'));
    prismaMock.dislikedSong.findMany.mockResolvedValue(rows('p2-r0'));
  });

  it("is song radio around their plays and likes, without what they rejected, just played, or can't read as their language", async () => {
    saavnMock.getSongSuggestions.mockImplementation(async (seed: string) => [
      ...radioOf(seed),
      track({ id: 'p2', title: 'Just played', genre: 'tamil' }),
      track({ id: `${seed}-hindi`, title: `${seed} hindi`, genre: 'hindi' }),
    ]);

    const result = await MusicService.getRecommended('user-1');

    expect(saavnMock.getSongSuggestions.mock.calls.map(([seed]) => seed).sort()).toEqual(['l1', 'p1', 'p2']);
    expect(result).toMatchObject({ basis: 'history', personalized: true });
    const ids = result.tracks.map((t: any) => t.id);
    expect(ids).toHaveLength(22); // 3 x 8, minus the skipped and the disliked one
    for (const id of ['p1-r0', 'p2-r0', 'p2', 'l1-hindi']) expect(ids).not.toContain(id);
    expect(saavnMock.getTrendingTracks).not.toHaveBeenCalled();
  });

  it('draws from different songs of theirs on each visit', async () => {
    prismaMock.listeningHistory.findMany.mockResolvedValue(rows(...Array.from({ length: 40 }, (_, i) => `s${i}`)));
    saavnMock.getSongSuggestions.mockImplementation(async (seed: string) => radioOf(seed));

    const visits = [];
    for (let i = 0; i < 5; i++) visits.push((await MusicService.getRecommended('user-1')).tracks.map((t: any) => t.id).sort().join());

    expect(new Set(visits).size).toBeGreaterThan(1);
  });

  it('puts a song that several of their songs lead to first', async () => {
    saavnMock.getSongSuggestions.mockImplementation(async (seed: string) => [
      ...radioOf(seed),
      ...(seed === 'l1' ? [] : [track({ id: 'shared', title: 'Shared', genre: 'tamil', artists: [{ id: 'shared-a', name: 'Shared' }] })]),
    ]);

    expect((await MusicService.getRecommended('user-1')).tracks[0].id).toBe('shared');
  });

  it('still draws from a song they skipped once but finish more often', async () => {
    prismaMock.listeningHistory.findMany.mockResolvedValue(
      ['fav', 'fav', 'meh'].map((trackId) => ({ trackId, completedSong: true })) as any
    );
    prismaMock.likedTrack.findMany.mockResolvedValue([]);
    prismaMock.skippedSongs.findMany.mockResolvedValue(rows('fav', 'meh'));
    saavnMock.getSongSuggestions.mockResolvedValue([]);
    saavnMock.getTrendingTracks.mockResolvedValue([]);

    await MusicService.getRecommended('user-1');

    expect(saavnMock.getSongSuggestions.mock.calls.map(([seed]) => seed)).toEqual(['fav']);
  });

  it('draws the songs they finish lately over ones they only started long ago', async () => {
    const history = Array.from({ length: 200 }, (_, i) => ({ trackId: i < 60 ? `fav${i % 6}` : `old${i}`, completedSong: i < 60 }));
    prismaMock.listeningHistory.findMany.mockResolvedValue(history as any);
    prismaMock.likedTrack.findMany.mockResolvedValue([]);
    saavnMock.getSongSuggestions.mockImplementation(async (seed: string) => radioOf(seed));
    const random = jest.spyOn(Math, 'random').mockReturnValue(0.5);

    await MusicService.getRecommended('user-1');
    random.mockRestore();

    expect(saavnMock.getSongSuggestions.mock.calls.map(([seed]) => seed).sort()).toEqual(['fav0', 'fav1', 'fav2', 'fav3', 'fav4', 'fav5']);
  });

  it('falls back to trending in their language when the radio is too thin to fill the row', async () => {
    saavnMock.getSongSuggestions.mockRejectedValue(new Error('upstream down'));
    saavnMock.getTrendingTracks.mockResolvedValue([track({ id: 'trending-pick' })]);

    const result = await MusicService.getRecommended('user-1');

    expect(result.basis).toBe('language');
    expect(result.tracks.map((t: any) => t.id)).toEqual(['trending-pick']);
  });
});

describe('MusicService.getTrending — no saved language', () => {
  it('uses the charts of the languages they listen to, and searches a genre that has none', async () => {
    prismaMock.likedTrack.findMany.mockResolvedValue([]);
    prismaMock.genreAffinity.findMany.mockResolvedValue([{ genre: 'tamil' }] as any);
    saavnMock.getTrendingTracks.mockResolvedValue([track({ id: 'chart-pick' })]);
    expect((await MusicService.getTrending('user-1')).map((t: any) => t.id)).toEqual(['chart-pick']);
    expect(saavnMock.getTrendingTracks).toHaveBeenCalledWith(['tamil']);

    prismaMock.genreAffinity.findMany.mockResolvedValue([{ genre: 'rock' }] as any);
    saavnMock.getTrendingTracks.mockResolvedValue([]);
    saavnMock.getRecommendationsByGenres.mockResolvedValue([track({ id: 'rock-pick' })]);
    expect((await MusicService.getTrending('user-1')).map((t: any) => t.id)).toEqual(['rock-pick']);
  });
});

describe('MusicService.getRecentlyPlayed', () => {
  it('collapses repeated plays of the same track into a single, most-recent entry', async () => {
    // Newest first, matching the real query's orderBy — track-1 was played
    // twice, track-2 once.
    prismaMock.listeningHistory.findMany.mockResolvedValue([
      { trackId: 'track-1', timestamp: new Date('2026-01-03') },
      { trackId: 'track-2', timestamp: new Date('2026-01-02') },
      { trackId: 'track-1', timestamp: new Date('2026-01-01') },
    ] as any);
    saavnMock.getTracks.mockResolvedValue([track({ id: 'track-1' }), track({ id: 'track-2' })]);
    prismaMock.likedTrack.findMany.mockResolvedValue([]);

    const result = await MusicService.getRecentlyPlayed('user-1');

    expect(result.map((t: any) => t.id)).toEqual(['track-1', 'track-2']);
  });
});

describe('MusicService.getAutoplayTracks', () => {
  const songs = (...ids: string[]) => ids.map((id) => track({ id, title: `Song ${id}` }));

  beforeEach(() => {
    prismaMock.listeningHistory.findMany.mockResolvedValue([{ trackId: 'played' }] as any);
    prismaMock.skippedSongs.findMany.mockResolvedValue([{ trackId: 'skipped' }] as any);
    prismaMock.likedTrack.findMany.mockResolvedValue([]);
  });

  it('skips skipped and already-queued songs, and holds back heard ones while there are enough new', async () => {
    saavnMock.getSongSuggestions.mockResolvedValue(songs('played', 'seed', 'skipped', 'queued', 'n1', 'n2', 'n3', 'n4', 'n5'));

    const result = await MusicService.getAutoplayTracks('user-1', ['seed'], ['queued']);

    expect(saavnMock.getSongSuggestions).toHaveBeenCalledWith('seed');
    expect(result.map((t: any) => t.id)).toEqual(['n1', 'n2', 'n3', 'n4', 'n5']);
  });

  it('tops up from "Made For You" then trending, and backfills with heard songs so it never runs dry', async () => {
    saavnMock.getSongSuggestions.mockResolvedValue(songs('played', 'n1'));
    const feed = jest
      .spyOn(MusicService, 'getRecommended')
      .mockResolvedValue({ tracks: songs('skipped', 'n1', 'f1'), personalized: true, basis: 'history' });
    const trending = jest.spyOn(MusicService, 'getTrending').mockResolvedValue(songs('f1', 't1'));

    const result = await MusicService.getAutoplayTracks('user-1', ['seed'], []);

    expect(result.map((t: any) => t.id)).toEqual(['n1', 'f1', 't1', 'played']);
    feed.mockRestore();
    trending.mockRestore();
  });
});

describe('MusicService.getRecommended — mood check-in', () => {
  it('serves the active mood in the user\'s languages before any other signal', async () => {
    prismaMock.userPreferences.findUnique.mockResolvedValue({ favouriteLanguages: ['Hindi', 'Tamil'] } as any);
    prismaMock.moodHistory.findFirst.mockResolvedValue({ mood: 'workout' } as any);
    saavnMock.getRecommendationsByGenres.mockResolvedValue([track({ id: 'gym-pick' })]);
    prismaMock.likedTrack.findMany.mockResolvedValue([]);

    const result = await MusicService.getRecommended('user-1');

    expect(saavnMock.getRecommendationsByGenres).toHaveBeenCalledWith(['hindi workout', 'tamil workout'], 40);
    expect(result).toMatchObject({ basis: 'mood', mood: 'workout', personalized: true });
    expect(result.tracks.map((t: any) => t.id)).toEqual(['gym-pick']);
    expect(prismaMock.genreAffinity.findMany).not.toHaveBeenCalled();
  });
});
