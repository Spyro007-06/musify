import '../setup/saavnMock';
import request from 'supertest';
import jwt from 'jsonwebtoken';
import app from '../../app';
import { prismaMock } from '../setup/prismaMock';
import { saavnMock } from '../setup/saavnMock';
import { getCsrfToken } from '../helpers/csrf';
import { SaavnUpstreamError } from '@utils/SaavnUpstreamError';

const user = {
  id: 'user-1',
  supabaseId: 'supabase-user-1',
  email: 'user@example.com',
  username: 'user',
  displayName: 'User',
  avatarUrl: null,
  bio: null,
  role: 'USER',
  isVerified: true,
  isActive: true,
  isPremium: false,
  premiumUntil: null,
  createdAt: new Date(),
  updatedAt: new Date(),
  deletedAt: null,
};

const authHeader = () => `Bearer ${jwt.sign({ sub: user.supabaseId }, process.env.SUPABASE_JWT_SECRET!)}`;

const track = (overrides: Partial<any> = {}) => ({
  id: 'track-1',
  title: 'Test Song',
  duration: 180,
  artwork: 'https://example.com/art.jpg',
  audioUrl: 'https://example.com/audio.mp3',
  artists: [{ id: 'artist-1', name: 'Test Artist' }],
  genre: 'pop',
  playCount: 1000,
  ...overrides,
});

describe('GET /api/music/trending', () => {
  it('returns correctly shaped track data without requiring auth', async () => {
    saavnMock.getTrendingTracks.mockResolvedValue([track()]);
    prismaMock.likedTrack.findMany.mockResolvedValue([]);

    const res = await request(app).get('/api/music/trending');

    expect(res.status).toBe(200);
    expect(res.body.data).toEqual([
      expect.objectContaining({ id: 'track-1', title: 'Test Song', isLiked: false }),
    ]);
  });

  it('marks a track as liked when the (optional) authenticated user has liked it', async () => {
    saavnMock.getTrendingTracks.mockResolvedValue([track()]);
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    prismaMock.likedTrack.findMany.mockResolvedValue([{ trackId: 'track-1' } as any]);

    const res = await request(app).get('/api/music/trending').set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(res.body.data[0].isLiked).toBe(true);
  });

  it('populateLikes: a rejected like-lookup degrades to isLiked:false, not a 500 — the underlying track data is preserved', async () => {
    saavnMock.getTrendingTracks.mockResolvedValue([track()]);
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    prismaMock.likedTrack.findMany.mockRejectedValue(new Error('db hiccup'));

    const res = await request(app).get('/api/music/trending').set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(res.body.data).toEqual([
      expect.objectContaining({ id: 'track-1', title: 'Test Song', isLiked: false }),
    ]);
  });
});

describe('GET /api/music/new-releases', () => {
  it('returns correctly shaped album data', async () => {
    saavnMock.getNewReleases.mockResolvedValue([
      { id: 'album-1', title: 'Test Album', artist: { id: 'a1', name: 'Artist' }, tracks: [] },
    ]);

    const res = await request(app).get('/api/music/new-releases');

    expect(res.status).toBe(200);
    expect(res.body.data).toEqual([expect.objectContaining({ id: 'album-1', title: 'Test Album' })]);
  });
});

describe('GET /api/music/recommended', () => {
  it('returns correctly shaped track data for an anonymous request', async () => {
    saavnMock.getRecommendedTracks.mockResolvedValue([track()]);
    const res = await request(app).get('/api/music/recommended');
    expect(res.status).toBe(200);
    expect(Array.isArray(res.body.data.tracks)).toBe(true);
    expect(res.body.data.tracks[0]).toEqual(expect.objectContaining({ id: 'track-1' }));
    expect(res.body.data.personalized).toBe(false);
  });

  it('for an authenticated user, derives signals from their own history/likes/follows before recommending', async () => {
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    prismaMock.genreAffinity.findMany.mockResolvedValue([]); // no favourite genres -> falls through to history/likes signals
    prismaMock.likedTrack.findMany.mockResolvedValue([{ trackId: 'track-1' } as any]);
    prismaMock.listeningHistory.findMany.mockResolvedValue([]);
    prismaMock.artistAffinity.findMany.mockResolvedValue([]);
    saavnMock.getTracks.mockResolvedValue([track({ genre: 'hindi' })]);
    saavnMock.getRecommendations.mockResolvedValue([track({ id: 'rec-1' })]);

    const res = await request(app).get('/api/music/recommended').set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(saavnMock.getRecommendations).toHaveBeenCalledWith(['hindi'], ['Test Artist'], 20);
    expect(res.body.data.tracks[0].id).toBe('rec-1');
    expect(res.body.data.personalized).toBe(true);
  });

  it('falls back to generic recommendations when signal-derivation throws, instead of erroring the request', async () => {
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    // Once for the signal-derivation Promise.all (should be caught internally and fall back)...
    prismaMock.likedTrack.findMany.mockRejectedValueOnce(new Error('db hiccup'));
    // ...then populateLikes() makes its own separate likedTrack.findMany call on the fallback path.
    prismaMock.likedTrack.findMany.mockResolvedValueOnce([]);
    saavnMock.getRecommendedTracks.mockResolvedValue([track({ id: 'fallback-1' })]);

    const res = await request(app).get('/api/music/recommended').set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(res.body.data.tracks[0].id).toBe('fallback-1');
    expect(res.body.data.personalized).toBe(false);
  });

  it('FIXED: a transient DB failure while annotating isLiked degrades to isLiked:false instead of failing the whole response', async () => {
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    saavnMock.getRecommendedTracks.mockResolvedValue([track()]);
    prismaMock.likedTrack.findMany.mockRejectedValue(new Error('db hiccup')); // every call rejects, including populateLikes'

    const res = await request(app).get('/api/music/recommended').set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(res.body.data.tracks[0]).toEqual(expect.objectContaining({ id: 'track-1', isLiked: false }));
  });
});

describe('GET /api/music/tracks/:id', () => {
  it('returns 404 (not a 500) when Saavn has no such track', async () => {
    saavnMock.getTrack.mockResolvedValue(null);
    const res = await request(app).get('/api/music/tracks/does-not-exist');
    expect(res.status).toBe(404);
    expect(res.body.success).toBe(false);
  });

  it('returns the track when found', async () => {
    saavnMock.getTrack.mockResolvedValue(track());
    const res = await request(app).get('/api/music/tracks/track-1');
    expect(res.status).toBe(200);
    expect(res.body.data.id).toBe('track-1');
  });
});

describe('GET /api/music/tracks/:trackId/stream', () => {
  it('logs a play in ListeningHistory for an authenticated user and returns the stream url', async () => {
    saavnMock.getTrackForStream.mockResolvedValue(track({ audioUrl: 'https://example.com/stream.mp3' }));
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    prismaMock.listeningHistory.create.mockResolvedValue({} as any);

    const res = await request(app).get('/api/music/tracks/track-1/stream').set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(res.body.data.url).toBe('https://example.com/stream.mp3');
    expect(prismaMock.listeningHistory.create).toHaveBeenCalledWith(
      expect.objectContaining({ data: expect.objectContaining({ userId: user.id, trackId: 'track-1' }) })
    );
  });

  it('does not log a play for an unauthenticated request', async () => {
    saavnMock.getTrackForStream.mockResolvedValue(track());
    const res = await request(app).get('/api/music/tracks/track-1/stream');
    expect(res.status).toBe(200);
    expect(prismaMock.listeningHistory.create).not.toHaveBeenCalled();
  });

  it('degrades to a clean 404 (not a crash) when the external source has no track', async () => {
    saavnMock.getTrackForStream.mockResolvedValue(null);
    const res = await request(app).get('/api/music/tracks/gone/stream');
    expect(res.status).toBe(404);
    expect(res.body.success).toBe(false);
  });

  it('degrades to a 503 (not a 404) when the external source itself is failing, not just missing this track', async () => {
    saavnMock.getTrackForStream.mockRejectedValue(new SaavnUpstreamError('JioSaavn streaming is currently unavailable.'));
    const res = await request(app).get('/api/music/tracks/track-1/stream');
    expect(res.status).toBe(503);
    expect(res.body.success).toBe(false);
  });
});

async function authedAgent() {
  const agent = request.agent(app);
  const csrfToken = await getCsrfToken(agent);
  prismaMock.user.findUnique.mockResolvedValue(user as any);
  return { agent, csrfToken, authHeader: authHeader() };
}

describe('POST/DELETE /api/music/tracks/:trackId/like — toggle + idempotency + auth boundary', () => {
  it('rejects like/unlike without auth', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);
    const likeRes = await agent.post('/api/music/tracks/track-1/like').set('x-csrf-token', csrfToken);
    const unlikeRes = await agent.delete('/api/music/tracks/track-1/like').set('x-csrf-token', csrfToken);
    expect(likeRes.status).toBe(401);
    expect(unlikeRes.status).toBe(401);
  });

  it('likes a track: creates a LikedTrack row', async () => {
    saavnMock.getTrack.mockResolvedValue(track());
    prismaMock.likedTrack.findUnique.mockResolvedValue(null);
    prismaMock.likedTrack.create.mockResolvedValue({} as any);
    const { agent, csrfToken, authHeader: h } = await authedAgent();

    const res = await agent.post('/api/music/tracks/track-1/like').set('x-csrf-token', csrfToken).set('Authorization', h);

    expect(res.status).toBe(200);
    expect(prismaMock.likedTrack.create).toHaveBeenCalledTimes(1);
  });

  it('liking an already-liked track is idempotent — no duplicate create, no error', async () => {
    saavnMock.getTrack.mockResolvedValue(track());
    prismaMock.likedTrack.findUnique.mockResolvedValue({ id: 'like-1' } as any); // already liked
    const { agent, csrfToken, authHeader: h } = await authedAgent();

    const res = await agent.post('/api/music/tracks/track-1/like').set('x-csrf-token', csrfToken).set('Authorization', h);

    expect(res.status).toBe(200);
    expect(prismaMock.likedTrack.create).not.toHaveBeenCalled();
  });

  it('unlikes a previously-liked track', async () => {
    prismaMock.likedTrack.findUnique.mockResolvedValue({ id: 'like-1' } as any);
    prismaMock.likedTrack.delete.mockResolvedValue({} as any);
    const { agent, csrfToken, authHeader: h } = await authedAgent();

    const res = await agent.delete('/api/music/tracks/track-1/like').set('x-csrf-token', csrfToken).set('Authorization', h);

    expect(res.status).toBe(200);
    expect(prismaMock.likedTrack.delete).toHaveBeenCalledWith({ where: { id: 'like-1' } });
  });

  it('was liked, now unliked: deletes the LikedTrack row and returns 200', async () => {
    prismaMock.likedTrack.findUnique.mockResolvedValue({ id: 'like-1' } as any);
    prismaMock.likedTrack.delete.mockResolvedValue({} as any);
    const { agent, csrfToken, authHeader: h } = await authedAgent();

    const res = await agent.delete('/api/music/tracks/track-1/like').set('x-csrf-token', csrfToken).set('Authorization', h);

    expect(res.status).toBe(200);
    expect(prismaMock.likedTrack.delete).toHaveBeenCalledWith({ where: { id: 'like-1' } });
  });

  it('was not liked: unliking is an idempotent no-op — 200, not 404, no delete call', async () => {
    prismaMock.likedTrack.findUnique.mockResolvedValue(null);
    const { agent, csrfToken, authHeader: h } = await authedAgent();

    const res = await agent.delete('/api/music/tracks/track-1/like').set('x-csrf-token', csrfToken).set('Authorization', h);

    expect(res.status).toBe(200);
    expect(prismaMock.likedTrack.delete).not.toHaveBeenCalled();
  });
});

describe('GET /api/music/liked and /api/music/recently-played — auth + ordering', () => {
  it('rejects both without auth', async () => {
    const liked = await request(app).get('/api/music/liked');
    const recent = await request(app).get('/api/music/recently-played');
    expect(liked.status).toBe(401);
    expect(recent.status).toBe(401);
  });

  it('recently-played queries ListeningHistory ordered newest-first', async () => {
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    prismaMock.listeningHistory.findMany.mockResolvedValue([]);

    const res = await request(app).get('/api/music/recently-played').set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(prismaMock.listeningHistory.findMany).toHaveBeenCalledWith(
      expect.objectContaining({ where: { userId: user.id }, orderBy: { timestamp: 'desc' } })
    );
  });
});

describe('external Saavn failures degrade to a clean error response, not a crash', () => {
  it('an unexpected rejection from the Saavn layer becomes a normal 500, not an unhandled exception', async () => {
    saavnMock.getTrack.mockRejectedValue(new Error('unexpected mapping bug'));
    const res = await request(app).get('/api/music/tracks/track-1');
    expect(res.status).toBe(500);
    expect(res.body.success).toBe(false);
  });

  it('trending falls back to an empty list rather than erroring when Saavn returns nothing usable', async () => {
    saavnMock.getTrendingTracks.mockResolvedValue([]);
    const res = await request(app).get('/api/music/trending');
    expect(res.status).toBe(200);
    expect(res.body.data).toEqual([]);
  });
});

describe('GET /api/music/albums/:id and /api/music/albums', () => {
  it('returns 404 for an unknown album', async () => {
    saavnMock.getAlbum.mockResolvedValue(null);
    const res = await request(app).get('/api/music/albums/unknown');
    expect(res.status).toBe(404);
  });

  it('leaves the album itself alone: everyone gets the same one from the cache, but not the same likes', async () => {
    const album = { id: 'a1', title: 'Album', tracks: [track()] };
    saavnMock.getAlbum.mockResolvedValue(album);
    const res = await request(app).get('/api/music/albums/a1');
    expect(res.body.data.tracks[0].isLiked).toBe(false);
    expect(album.tracks[0]).not.toHaveProperty('isLiked');
  });

  it('returns a paginated albums list', async () => {
    saavnMock.getNewReleases.mockResolvedValue([{ id: 'a1' }, { id: 'a2' }]);
    const res = await request(app).get('/api/music/albums').query({ page: 1 });
    expect(res.status).toBe(200);
    expect(res.body.meta).toEqual(expect.objectContaining({ page: 1, total: 2 }));
  });
});

describe('GET /api/music/liked, /api/music/categories, /api/music/recommendations', () => {
  it('liked songs requires auth and returns the user\'s liked tracks', async () => {
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    prismaMock.likedTrack.findMany.mockResolvedValue([{ trackId: 'track-1' } as any]);
    saavnMock.getTracks.mockResolvedValue([track()]);

    const res = await request(app).get('/api/music/liked').set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(res.body.data[0]).toEqual(expect.objectContaining({ id: 'track-1', isLiked: true }));
  });

  it('categories does not require auth', async () => {
    saavnMock.getCategories.mockResolvedValue([{ id: 'hindi', name: 'Hindi Hits' }]);
    const res = await request(app).get('/api/music/categories');
    expect(res.status).toBe(200);
    expect(res.body.data.length).toBeGreaterThan(0);
  });

  it('recommendations passes language/artist filters through and respects the limit param', async () => {
    saavnMock.getRecommendations.mockResolvedValue([track()]);
    const res = await request(app).get('/api/music/recommendations').query({ languages: 'hindi', limit: '5' });
    expect(res.status).toBe(200);
    expect(saavnMock.getRecommendations).toHaveBeenCalledWith(['hindi'], [], 5);
  });
});

describe('GET /api/music/mood/:mood', () => {
  it('passes the requested mood through to the catalog source', async () => {
    saavnMock.getMoodPlaylists.mockResolvedValue([{ id: 'p1', title: 'Chill Vibes' }]);

    const res = await request(app).get('/api/music/mood/chill');

    expect(res.status).toBe(200);
    expect(saavnMock.getMoodPlaylists).toHaveBeenCalledWith('chill');
    expect(res.body.data).toEqual([expect.objectContaining({ id: 'p1' })]);
  });
});

describe('GET /api/music/shared-link', () => {
  let fetchSpy: jest.SpyInstance;
  const shared = (url: string) => request(app).get('/api/music/shared-link').query({ url });

  beforeEach(() => {
    fetchSpy = jest.spyOn(global, 'fetch').mockImplementation(async (input: any) =>
      String(input).startsWith('https://www.youtube.com/oembed')
        ? new Response(JSON.stringify({ title: 'Shakira, Burna Boy - Dai Dai (Official Video)', author_name: 'shakiraVEVO' }))
        : new Response('', { status: 404 })
    );
  });
  afterEach(() => fetchSpy.mockRestore());

  it('reads a YouTube song link through oEmbed and finds it in the catalog', async () => {
    saavnMock.findSongByDuration.mockResolvedValue(track({ id: 'saavn-daidai', title: 'Dai Dai' }));

    const res = await shared('https://youtu.be/fcnDmrtj6Sk?si=abc');

    expect(res.status).toBe(200);
    expect(fetchSpy.mock.calls[0][0]).toBe(
      `https://www.youtube.com/oembed?format=json&url=${encodeURIComponent('https://www.youtube.com/watch?v=fcnDmrtj6Sk')}`
    );
    // Video title cleaned to the song; the guessed artist only steers the search.
    expect(saavnMock.findSongByDuration).toHaveBeenCalledWith('Dai Dai Shakira', 0, undefined, 'Dai Dai');
    expect(res.body.data).toMatchObject({ kind: 'song', song: { title: 'Dai Dai', artist: 'Shakira' }, track: { id: 'saavn-daidai' } });
  });

  it('says so when the song is not in the catalog', async () => {
    saavnMock.findSongByDuration.mockResolvedValue(null);
    const res = await shared('https://music.youtube.com/watch?v=fcnDmrtj6Sk');
    expect(res.status).toBe(200);
    expect(res.body.data).toMatchObject({ kind: 'song', track: null });
  });

  it('reports playlist links for the client to import, without fetching anything', async () => {
    for (const url of [
      'https://music.youtube.com/playlist?list=PL4fGSI1pDJn6puJdseH2Rt9sMvt9E2M4i',
      'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=1',
      'https://www.jiosaavn.com/featured/trending-today/I3kvhipIy73uCJW60TJk1Q__',
    ]) {
      const res = await shared(url);
      expect(res.body.data).toEqual({ kind: 'playlist' });
    }
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it('plays a JioSaavn song link as is: no search needed', async () => {
    saavnMock.getSongByLinkToken.mockResolvedValue(track({ id: 'aRZbUYD7', title: 'Tum Hi Ho' }));
    saavnMock.getTrack.mockResolvedValue(track({ id: 'aRZbUYD7', title: 'Tum Hi Ho' }));

    const res = await shared('https://www.jiosaavn.com/song/tum-hi-ho/EToxUyFpcwQ');

    expect(saavnMock.getSongByLinkToken).toHaveBeenCalledWith('EToxUyFpcwQ');
    expect(saavnMock.findSongByDuration).not.toHaveBeenCalled();
    expect(res.body.data).toMatchObject({ kind: 'song', track: { id: 'aRZbUYD7' } });
  });

  it('refuses links it cannot read, without fetching them', async () => {
    for (const url of ['https://www.instagram.com/reel/C1abc/', 'https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy', 'http://youtu.be/fcnDmrtj6Sk', 'not a link']) {
      const res = await shared(url);
      expect(res.status).toBe(400);
    }
    expect(fetchSpy).not.toHaveBeenCalled();
  });
});

describe('lyrics translation and lyric search', () => {
  const { env } = jest.requireActual('@config/env');

  afterEach(() => {
    delete env.GEMINI_API_KEY;
    jest.restoreAllMocks();
  });

  it('need sign-in: both call Gemini, a shared quota', async () => {
    expect((await request(app).get('/api/music/tracks/t1/lyrics/translation')).status).toBe(401);
    expect((await request(app).get('/api/music/lyrics-search').query({ q: 'tum hi ho ab' })).status).toBe(401);
  });

  it('lyric search: Gemini names the songs, the catalog finds them (artist only steers the search)', async () => {
    env.GEMINI_API_KEY = 'test-key';
    const songs = [
      { title: 'Tum Hi Ho', artist: 'Arijit Singh' },
      { title: 'Made Up Song', artist: 'Nobody' },
    ];
    jest
      .spyOn(global, 'fetch')
      .mockResolvedValue(new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: JSON.stringify({ songs }) }] } }] })));
    saavnMock.findSongByDuration.mockImplementation(async (_q: string, _d: number, _a: unknown, title: string) =>
      title === 'Tum Hi Ho' ? track({ id: 'aRZbUYD7', title: 'Tum Hi Ho' }) : null
    );
    prismaMock.user.findUnique.mockResolvedValue(user as any);

    const res = await request(app).get('/api/music/lyrics-search').query({ q: 'hum tere bin ab reh nahi sakte' }).set('Authorization', authHeader());

    expect(res.status).toBe(200);
    expect(res.body.data).toEqual([expect.objectContaining({ id: 'aRZbUYD7' })]);
    expect(saavnMock.findSongByDuration).toHaveBeenCalledWith('Tum Hi Ho Arijit Singh', 0, undefined, 'Tum Hi Ho');
  });

  it('lyric search wants a few words, not one', async () => {
    prismaMock.user.findUnique.mockResolvedValue(user as any);
    const res = await request(app).get('/api/music/lyrics-search').query({ q: 'love' }).set('Authorization', authHeader());
    expect(res.status).toBe(400);
  });
});
