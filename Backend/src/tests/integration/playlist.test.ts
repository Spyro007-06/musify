import '../setup/saavnMock';
import request from 'supertest';
import jwt from 'jsonwebtoken';
import app from '../../app';
import { getCsrfToken } from '../helpers/csrf';
import { prismaMock } from '../setup/prismaMock';
import { saavnMock } from '../setup/saavnMock';

const owner = {
  id: 'owner-1',
  supabaseId: 'supabase-owner-1',
  email: 'owner@example.com',
  username: 'owner',
  displayName: 'Owner',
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

const intruder = { ...owner, id: 'intruder-1', supabaseId: 'supabase-intruder-1', username: 'intruder' };

function bearerFor(user: typeof owner) {
  return `Bearer ${jwt.sign({ sub: user.supabaseId }, process.env.SUPABASE_JWT_SECRET!)}`;
}

async function authedPost(path: string, user: typeof owner, body: object) {
  const agent = request.agent(app);
  const csrfToken = await getCsrfToken(agent);
  prismaMock.user.findUnique.mockResolvedValue(user as any); // for the `authenticate` middleware lookup
  return agent.post(path).set('x-csrf-token', csrfToken).set('Authorization', bearerFor(user)).send(body);
}

async function authedDelete(path: string, user: typeof owner) {
  const agent = request.agent(app);
  const csrfToken = await getCsrfToken(agent);
  prismaMock.user.findUnique.mockResolvedValue(user as any);
  return agent.delete(path).set('x-csrf-token', csrfToken).set('Authorization', bearerFor(user));
}

describe('POST /api/playlists', () => {
  it('rejects an empty body (no title, no albumId) with 422', async () => {
    prismaMock.user.findUnique.mockResolvedValue(owner as any);
    const res = await authedPost('/api/playlists', owner, {});
    expect(res.status).toBe(422);
  });

  it('creates a playlist for the authenticated owner', async () => {
    prismaMock.playlist.create.mockResolvedValue({
      id: 'playlist-1',
      title: 'My Mix',
      description: null,
      coverUrl: null,
      isPublic: true,
      ownerId: owner.id,
    } as any);

    const res = await authedPost('/api/playlists', owner, { title: 'My Mix' });

    expect(res.status).toBe(201);
    expect(res.body.data.title).toBe('My Mix');
    expect(prismaMock.playlist.create).toHaveBeenCalledWith(
      expect.objectContaining({ data: expect.objectContaining({ ownerId: owner.id }) })
    );
  });

  it('rejects an unauthenticated request', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);
    const res = await agent.post('/api/playlists').set('x-csrf-token', csrfToken).send({ title: 'x' });
    expect(res.status).toBe(401);
  });
});

describe('DELETE /api/playlists/:id — ownership enforcement', () => {
  it('returns 404 when the playlist does not exist', async () => {
    prismaMock.playlist.findUnique.mockResolvedValue(null);
    const res = await authedDelete('/api/playlists/does-not-exist', owner);
    expect(res.status).toBe(404);
  });

  it("returns 403 when a non-owner tries to delete someone else's playlist", async () => {
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'playlist-1', ownerId: owner.id } as any);

    const res = await authedDelete('/api/playlists/playlist-1', intruder);

    expect(res.status).toBe(403);
    expect(prismaMock.playlist.delete).not.toHaveBeenCalled();
  });

  it('allows the owner to delete their own playlist', async () => {
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'playlist-1', ownerId: owner.id } as any);
    prismaMock.playlist.delete.mockResolvedValue({ id: 'playlist-1' } as any);

    const res = await authedDelete('/api/playlists/playlist-1', owner);

    expect(res.status).toBe(200);
    expect(prismaMock.playlist.delete).toHaveBeenCalledWith({ where: { id: 'playlist-1' } });
  });
});

describe('GET /api/playlists/:id — JioSaavn editorial playlists', () => {
  it('serves a JioSaavn playlist when the id is not one of ours', async () => {
    prismaMock.playlist.findUnique.mockResolvedValue(null);
    saavnMock.getPlaylist.mockResolvedValue({ id: '1134543272', title: 'Hot Hits Tamil', owner: 'MUSIFY', isPublic: true, tracks: [] });

    const res = await request(app).get('/api/playlists/1134543272');

    expect(res.status).toBe(200);
    expect(res.body.data).toMatchObject({ id: '1134543272', title: 'Hot Hits Tamil', owner: 'MUSIFY' });
  });

  it('still 404s when JioSaavn has no such playlist either', async () => {
    prismaMock.playlist.findUnique.mockResolvedValue(null);
    saavnMock.getPlaylist.mockResolvedValue(null);

    const res = await request(app).get('/api/playlists/does-not-exist');

    expect(res.status).toBe(404);
  });
});

describe('GET /api/playlists — only the signed-in user\'s playlists', () => {
  it("never includes other users' public playlists", async () => {
    prismaMock.user.findUnique.mockResolvedValue(owner as any);
    prismaMock.playlist.findMany.mockResolvedValue([]);
    prismaMock.likedTrack.findMany.mockResolvedValue([]);
    prismaMock.listeningHistory.findMany.mockResolvedValue([]);
    prismaMock.playlistTrack.findMany.mockResolvedValue([]);

    const res = await request(app).get('/api/playlists').set('Authorization', bearerFor(owner));

    expect(res.status).toBe(200);
    expect(prismaMock.playlist.findMany).toHaveBeenCalledWith(expect.objectContaining({ where: { ownerId: owner.id } }));
  });
});

describe('POST /api/playlists/import/spotify', () => {
  const PLAYLIST_ID = '37i9dQZF1DXcBWIGoYBM5M';
  const embedHtml = (entity: object) =>
    `<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify({
      props: { pageProps: { state: { data: { entity } } } },
    })}</script></html>`;
  const spotifyPage = {
    name: 'Road Trip',
    coverArt: { sources: [{ url: 'https://i.scdn.co/image/cover' }] },
    trackList: [
      { title: 'Hey Jude - Remastered 2015', subtitle: 'The Beatles', duration: 431000 },
      { title: 'Region Locked', subtitle: 'Someone', duration: 200000 },
      { title: 'Stay (with Justin Bieber)', subtitle: 'The Kid LAROI, Justin Bieber', duration: 141000 },
      { title: 'Hey Jude', subtitle: 'The Beatles', duration: 431000 },
    ],
  };
  let fetchSpy: jest.SpyInstance;

  const mockSpotify = (status: number, body = '') =>
    (fetchSpy = jest.spyOn(global, 'fetch').mockResolvedValue(new Response(body, { status })));

  afterEach(() => fetchSpy?.mockRestore());

  it('rejects an unauthenticated request', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);
    const res = await agent.post('/api/playlists/import/spotify').set('x-csrf-token', csrfToken).send({ url: 'x' });
    expect(res.status).toBe(401);
  });

  it('rejects a link from an app it cannot read, without fetching anything', async () => {
    mockSpotify(200);
    for (const url of ['https://example.com/foo', `https://evil.example/playlist/${PLAYLIST_ID}`, 'http://169.254.169.254/latest', 'not a link']) {
      const res = await authedPost('/api/playlists/import/link', owner, { url });
      expect(res.status).toBe(400);
    }
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it('reads a Deezer link through its public API and matches the songs', async () => {
    fetchSpy = jest.spyOn(global, 'fetch').mockResolvedValue(
      new Response(
        JSON.stringify({
          title: 'Top Worldwide',
          picture_xl: 'https://cdn.deezer.com/cover.jpg',
          nb_tracks: 3,
          tracks: { data: [{ title: 'Boston', artist: { name: 'Stella Lefty' }, duration: 170 }, { title: 'Nope', artist: { name: 'X' }, duration: 100 }] },
        })
      )
    );
    saavnMock.findSongByDuration.mockImplementation(async (query: string) => (query.startsWith('Boston') ? { id: 'saavn-boston' } : null));
    prismaMock.playlist.create.mockResolvedValue({ id: 'pl-dz', title: 'Top Worldwide', coverUrl: 'https://cdn.deezer.com/cover.jpg' } as any);

    const res = await authedPost('/api/playlists/import/link', owner, { url: 'https://www.deezer.com/en/playlist/3155776842' });

    expect(res.status).toBe(201);
    expect(fetchSpy).toHaveBeenCalledWith('https://api.deezer.com/playlist/3155776842', expect.objectContaining({ redirect: 'manual' }));
    expect(saavnMock.findSongByDuration).toHaveBeenCalledWith('Boston Stella Lefty', 170, 'Stella Lefty', 'Boston');
    expect(res.body.data).toMatchObject({ source: 'Deezer', total: 2, missing: 1, mayHaveMore: false, unmatched: [{ title: 'Nope' }] });
    expect((prismaMock.playlist.create.mock.calls[0][0] as any).data.description).toBe('Imported from Deezer.');
  });

  it('reads YouTube titles in either order, and the page again when it came without its songs', async () => {
    const page = (titles: string[]) =>
      `<script>var ytInitialData = ${JSON.stringify({
        contents: titles.map((content) => ({
          lockupViewModel: { contentType: 'LOCKUP_CONTENT_TYPE_VIDEO', metadata: { lockupMetadataViewModel: { title: { content } } } },
        })),
      })};</script>`;
    fetchSpy = jest
      .spyOn(global, 'fetch')
      .mockResolvedValueOnce(new Response(page([])))
      .mockResolvedValueOnce(new Response(page(['Shakira - Dai Dai', 'GUZARISH - SATINDER SARTAAJ', 'Movie - Nobody Has This'])));
    saavnMock.findSongByDuration.mockImplementation(async (_q: string, _d: number, _a: unknown, title: string) =>
      ['Dai Dai', 'GUZARISH'].includes(title) ? { id: title } : null
    );
    prismaMock.playlist.create.mockResolvedValue({ id: 'pl-yt', title: 'x', coverUrl: null } as any);

    const res = await authedPost('/api/playlists/import/link', owner, { url: 'https://music.youtube.com/playlist?list=PL1' });

    expect(res.status).toBe(201);
    expect(res.body.data).toMatchObject({ total: 3, added: 2, unmatched: [{ title: 'Nobody Has This' }] });
    // Read the other way around, the song has to be by that artist: a film's name alone isn't enough.
    expect(saavnMock.findSongByDuration).toHaveBeenCalledWith('GUZARISH SATINDER SARTAAJ', 0, 'SATINDER SARTAAJ', 'GUZARISH');
  });

  it("doesn't follow a redirect off the app's own hosts", async () => {
    fetchSpy = jest
      .spyOn(global, 'fetch')
      .mockResolvedValue(new Response(null, { status: 302, headers: { location: 'http://169.254.169.254/latest/meta-data' } }));
    const res = await authedPost('/api/playlists/import/link', owner, { url: 'https://gaana.com/playlist/some-list' });
    expect(res.status).toBe(400);
    expect(fetchSpy).toHaveBeenCalledTimes(1);
  });

  it('404s when Spotify has no such (public) playlist', async () => {
    mockSpotify(404);
    const res = await authedPost('/api/playlists/import/spotify', owner, { url: `https://open.spotify.com/playlist/${PLAYLIST_ID}` });
    expect(res.status).toBe(404);
    expect(prismaMock.playlist.create).not.toHaveBeenCalled();
  });

  it('matches songs on JioSaavn and saves them in Spotify order, reporting the misses', async () => {
    mockSpotify(200, embedHtml(spotifyPage));
    saavnMock.findSongByDuration.mockImplementation(async (query: string) =>
      query.startsWith('Hey Jude') ? { id: 'saavn-jude' } : query.startsWith('Stay') ? { id: 'saavn-stay' } : null
    );
    prismaMock.playlist.create.mockResolvedValue({ id: 'pl-1', title: 'Road Trip', coverUrl: 'https://i.scdn.co/image/cover' } as any);

    // Only the playlist id is used to build the fetch URL.
    const res = await authedPost('/api/playlists/import/spotify', owner, {
      url: `https://open.spotify.com/playlist/${PLAYLIST_ID}?si=abc`,
    });

    expect(res.status).toBe(201);
    expect(fetchSpy).toHaveBeenCalledWith(`https://open.spotify.com/embed/playlist/${PLAYLIST_ID}`, expect.anything());

    // Titles are cleaned and the first artist is searched, with duration and artist for matching.
    expect(saavnMock.findSongByDuration).toHaveBeenCalledWith('Hey Jude The Beatles', 431, 'The Beatles', 'Hey Jude');
    expect(saavnMock.findSongByDuration).toHaveBeenCalledWith('Stay The Kid LAROI', 141, 'The Kid LAROI', 'Stay');

    expect(res.body.data).toMatchObject({
      playlist: { id: 'pl-1', title: 'Road Trip', tracksCount: 2 },
      total: 4,
      unmatched: [{ title: 'Region Locked', artist: 'Someone' }],
    });
    expect(res.body.data.matched).toHaveLength(3);

    const { data } = prismaMock.playlist.create.mock.calls[0][0] as any;
    expect(data).toMatchObject({ title: 'Road Trip', coverUrl: 'https://i.scdn.co/image/cover', ownerId: owner.id });
    // Duplicate "Hey Jude" saved once; Spotify order kept as positions.
    expect(data.tracks.create).toEqual([
      { trackId: 'saavn-jude', position: 0 },
      { trackId: 'saavn-stay', position: 1 },
    ]);
  });

  it('refuses to create an empty playlist when nothing matches', async () => {
    mockSpotify(200, embedHtml(spotifyPage));
    saavnMock.findSongByDuration.mockResolvedValue(null);
    const res = await authedPost('/api/playlists/import/spotify', owner, { url: `spotify:playlist:${PLAYLIST_ID}` });
    expect(res.status).toBe(422);
    expect(prismaMock.playlist.create).not.toHaveBeenCalled();
  });

  it('treats a JioSaavn failure on one song as a miss, not a failed import', async () => {
    mockSpotify(200, embedHtml(spotifyPage));
    saavnMock.findSongByDuration.mockImplementation(async (query: string) => {
      if (query.startsWith('Stay')) throw new Error('upstream down');
      return query.startsWith('Hey Jude') ? { id: 'saavn-jude' } : null;
    });
    prismaMock.playlist.create.mockResolvedValue({ id: 'pl-2', title: 'Road Trip', coverUrl: null } as any);
    const res = await authedPost('/api/playlists/import/spotify', owner, { url: `https://open.spotify.com/playlist/${PLAYLIST_ID}` });
    expect(res.status).toBe(201);
    expect(res.body.data.unmatched.map((t: any) => t.title)).toEqual(['Region Locked', 'Stay (with Justin Bieber)']);
  });

  it('with a playlistId, adds the songs to that playlist instead of creating one', async () => {
    mockSpotify(200, embedHtml(spotifyPage));
    saavnMock.findSongByDuration.mockImplementation(async (query: string) =>
      query.startsWith('Hey Jude') ? { id: 'saavn-jude' } : query.startsWith('Stay') ? { id: 'saavn-stay' } : null
    );
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'pl-mine', title: 'Mine', coverUrl: null, ownerId: owner.id } as any);
    prismaMock.playlistTrack.aggregate.mockResolvedValue({ _max: { position: 4 } } as any);
    prismaMock.playlistTrack.createMany.mockResolvedValue({ count: 1 }); // the other was already in it

    const res = await authedPost('/api/playlists/import/spotify', owner, {
      url: `https://open.spotify.com/playlist/${PLAYLIST_ID}`,
      playlistId: 'pl-mine',
    });

    expect(res.status).toBe(200);
    expect(res.body.data).toMatchObject({ playlist: { id: 'pl-mine', title: 'Mine' }, added: 1, total: 4 });
    expect(prismaMock.playlist.create).not.toHaveBeenCalled();
    const { data, skipDuplicates } = prismaMock.playlistTrack.createMany.mock.calls[0][0] as any;
    expect(skipDuplicates).toBe(true);
    expect(data).toEqual([
      { playlistId: 'pl-mine', trackId: 'saavn-jude', position: 5 },
      { playlistId: 'pl-mine', trackId: 'saavn-stay', position: 6 },
    ]);
  });

  it("refuses to import into someone else's playlist, before fetching Spotify", async () => {
    mockSpotify(200, embedHtml(spotifyPage));
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'pl-theirs', ownerId: 'someone-else' } as any);
    const res = await authedPost('/api/playlists/import/spotify', owner, {
      url: `https://open.spotify.com/playlist/${PLAYLIST_ID}`,
      playlistId: 'pl-theirs',
    });
    expect(res.status).toBe(403);
    expect(fetchSpy).not.toHaveBeenCalled();
    expect(prismaMock.playlistTrack.createMany).not.toHaveBeenCalled();
  });
});

describe('POST /api/playlists/:id/import/songs', () => {
  const TRACK_A = '4uLU6hMCjMI75M1A2tKUQC';
  const TRACK_GONE = '0000000000000000000000';
  const trackPage = (entity: object) =>
    `<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify({
      props: { pageProps: { state: { data: { entity } } } },
    })}</script></html>`;
  let fetchSpy: jest.SpyInstance;

  beforeEach(() => {
    // A fresh Response per call: a body can only be read once.
    fetchSpy = jest.spyOn(global, 'fetch').mockImplementation(async (url: any) =>
      String(url).endsWith(TRACK_A)
        ? new Response(trackPage({ title: 'Never Gonna Give You Up', artists: [{ name: 'Rick Astley' }], duration: 213000 }))
        : new Response('', { status: 404 })
    );
    prismaMock.user.findUnique.mockResolvedValue(owner as any);
  });
  afterEach(() => fetchSpy.mockRestore());

  it("refuses to add to someone else's playlist, without looking anything up", async () => {
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'pl-1', ownerId: owner.id } as any);
    prismaMock.user.findUnique.mockResolvedValue(intruder as any);
    const res = await authedPost('/api/playlists/pl-1/import/songs', intruder, { spotifyIds: [TRACK_A] });
    expect(res.status).toBe(403);
    expect(fetchSpy).not.toHaveBeenCalled();
    expect(prismaMock.playlistTrack.createMany).not.toHaveBeenCalled();
  });

  it('rejects batches over 25 songs (validation error)', async () => {
    const songs = Array.from({ length: 26 }, (_, i) => ({ title: `Song ${i}`, artist: '' }));
    const res = await authedPost('/api/playlists/pl-1/import/songs', owner, { songs });
    expect(res.status).toBe(422);
  });

  it('resolves Spotify links and screenshot rows, then appends the matches', async () => {
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'pl-1', ownerId: owner.id } as any);
    saavnMock.findSongByDuration.mockImplementation(async (query: string) =>
      query.startsWith('Never Gonna') ? { id: 'saavn-rick' } : query.startsWith('Tum Hi Ho') ? { id: 'saavn-tum' } : null
    );
    prismaMock.playlistTrack.createMany.mockResolvedValue({ count: 2 });
    prismaMock.playlistTrack.aggregate.mockResolvedValue({ _max: { position: 9 } } as any);

    const res = await authedPost('/api/playlists/pl-1/import/songs', owner, {
      spotifyIds: [TRACK_A, TRACK_GONE],
      songs: [{ title: 'Tum Hi Ho', artist: 'Arijit Singh' }, { title: 'Unknown Song', artist: '' }],
    });

    expect(res.status).toBe(200);
    expect(fetchSpy).toHaveBeenCalledWith(`https://open.spotify.com/embed/track/${TRACK_A}`, expect.anything());
    // Spotify songs keep their duration; screenshot rows have none (0 = title + artist match).
    expect(saavnMock.findSongByDuration).toHaveBeenCalledWith('Never Gonna Give You Up Rick Astley', 213, 'Rick Astley', 'Never Gonna Give You Up');
    expect(saavnMock.findSongByDuration).toHaveBeenCalledWith('Tum Hi Ho Arijit Singh', 0, 'Arijit Singh', 'Tum Hi Ho');

    const { data, skipDuplicates } = prismaMock.playlistTrack.createMany.mock.calls[0][0] as any;
    expect(skipDuplicates).toBe(true);
    // Appended after the playlist's current last track (position 9).
    expect(data).toEqual([
      { playlistId: 'pl-1', trackId: 'saavn-rick', position: 10 },
      { playlistId: 'pl-1', trackId: 'saavn-tum', position: 11 },
    ]);

    expect(res.body.data.added).toBe(2);
    expect(res.body.data.unmatched.map((t: any) => t.title)).toEqual([`Spotify track ${TRACK_GONE}`, 'Unknown Song']);
  });
});

describe('POST /api/playlists/import/screenshot', () => {
  it('501s with a clear message while GEMINI_API_KEY is not set (503 would mean "retry")', async () => {
    prismaMock.user.findUnique.mockResolvedValue(owner as any);
    const res = await authedPost('/api/playlists/import/screenshot', owner, { mimeType: 'image/png', data: 'aGVsbG8=' });
    expect(res.status).toBe(501);
    expect(res.body.message).toMatch(/GEMINI_API_KEY/);
  });

  it('rejects anything that is not base64 image data (validation error)', async () => {
    prismaMock.user.findUnique.mockResolvedValue(owner as any);
    const res = await authedPost('/api/playlists/import/screenshot', owner, { mimeType: 'text/html', data: '<svg>' });
    expect(res.status).toBe(422);
  });
});

describe('POST /api/playlists/import/screenshot — Gemini overloads', () => {
  const { env } = jest.requireActual('@config/env');
  const geminiOk = (songs: object[]) =>
    new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: JSON.stringify(songs) }] } }] }));
  const overloaded = () => new Response('{"error":{"code":503,"message":"high demand"}}', { status: 503 });
  let fetchSpy: jest.SpyInstance;

  beforeEach(() => {
    env.GEMINI_API_KEY = 'test-key';
    prismaMock.user.findUnique.mockResolvedValue(owner as any);
  });
  afterEach(() => {
    delete env.GEMINI_API_KEY;
    fetchSpy.mockRestore();
  });

  it('falls back to the next model when one is overloaded', async () => {
    fetchSpy = jest
      .spyOn(global, 'fetch')
      .mockImplementation(async (url: any) =>
        String(url).includes('/gemini-flash-lite-latest:') ? overloaded() : geminiOk([{ title: 'Tum Hi Ho', artist: 'Arijit Singh' }])
      );
    const res = await authedPost('/api/playlists/import/screenshot', owner, { mimeType: 'image/jpeg', data: 'aGVsbG8=' });
    expect(res.status).toBe(200);
    expect(res.body.data.songs).toEqual([{ title: 'Tum Hi Ho', artist: 'Arijit Singh' }]);
    expect(fetchSpy.mock.calls.map(([u]) => String(u).match(/models\/([^:]+)/)?.[1])).toEqual([
      'gemini-flash-lite-latest',
      'gemini-flash-latest',
    ]);
  });

  it('answers 503 "busy" (so the client waits and retries) after two rounds of overloads', async () => {
    fetchSpy = jest.spyOn(global, 'fetch').mockImplementation(async () => overloaded());
    const res = await authedPost('/api/playlists/import/screenshot', owner, { mimeType: 'image/jpeg', data: 'aGVsbG8=' });
    expect(res.status).toBe(503);
    expect(res.body.message).toMatch(/busy/);
    expect(fetchSpy).toHaveBeenCalledTimes(4);
  });

  it('reads up to 4 images in one Gemini call, in order', async () => {
    fetchSpy = jest.spyOn(global, 'fetch').mockResolvedValue(geminiOk([{ title: 'A', artist: 'X' }, { title: 'B', artist: 'Y' }]));
    const images = ['aGVsbG8=', 'd29ybGQ=', 'Zm9v'].map((data) => ({ mimeType: 'image/jpeg', data }));
    const res = await authedPost('/api/playlists/import/screenshot', owner, { images });
    expect(res.status).toBe(200);
    expect(res.body.data.songs).toHaveLength(2);
    expect(fetchSpy).toHaveBeenCalledTimes(1);
    const parts = JSON.parse(String((fetchSpy.mock.calls[0][1] as RequestInit).body)).contents[0].parts;
    expect(parts.slice(1).map((p: any) => p.inline_data.data)).toEqual(['aGVsbG8=', 'd29ybGQ=', 'Zm9v']);
  });

  it('rejects more than 4 images per call', async () => {
    const images = Array.from({ length: 5 }, () => ({ mimeType: 'image/jpeg', data: 'aGVsbG8=' }));
    const res = await authedPost('/api/playlists/import/screenshot', owner, { images });
    expect(res.status).toBe(422);
  });

  it('does not retry a request Gemini rejects outright (e.g. a bad key)', async () => {
    fetchSpy = jest.spyOn(global, 'fetch').mockImplementation(async () => new Response('{"error":{"code":403}}', { status: 403 }));
    const res = await authedPost('/api/playlists/import/screenshot', owner, { mimeType: 'image/jpeg', data: 'aGVsbG8=' });
    expect(res.status).toBe(502);
    expect(fetchSpy).toHaveBeenCalledTimes(1);
  });
});

async function authedPut(path: string, user: typeof owner, body: object) {
  const agent = request.agent(app);
  const csrfToken = await getCsrfToken(agent);
  prismaMock.user.findUnique.mockResolvedValue(user as any);
  return agent.put(path).set('x-csrf-token', csrfToken).set('Authorization', bearerFor(user)).send(body);
}

describe('PUT /api/playlists/:id — edit details', () => {
  it('renames the owner\'s playlist and clears an emptied description', async () => {
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'playlist-1', ownerId: owner.id } as any);
    prismaMock.playlist.update.mockResolvedValue({ id: 'playlist-1', title: 'Road Trip', description: null, isPublic: false } as any);

    const res = await authedPut('/api/playlists/playlist-1', owner, { title: 'Road Trip', description: '  ', isPublic: false });

    expect(res.status).toBe(200);
    expect(res.body.data).toEqual({ id: 'playlist-1', title: 'Road Trip', description: null, isPublic: false });
    expect(prismaMock.playlist.update).toHaveBeenCalledWith({
      where: { id: 'playlist-1' },
      data: expect.objectContaining({ title: 'Road Trip', description: null, isPublic: false, slug: expect.any(String) }),
    });
  });

  it("forbids editing someone else's playlist", async () => {
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'playlist-1', ownerId: owner.id } as any);
    const res = await authedPut('/api/playlists/playlist-1', intruder, { title: 'Mine now' });
    expect(res.status).toBe(403);
    expect(prismaMock.playlist.update).not.toHaveBeenCalled();
  });

  it('rejects an empty title with 422', async () => {
    const res = await authedPut('/api/playlists/playlist-1', owner, { title: '' });
    expect(res.status).toBe(422);
  });
});

describe('PUT /api/playlists/:id/tracks/order', () => {
  beforeEach(() => {
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'playlist-1', ownerId: owner.id } as any);
    prismaMock.playlistTrack.findMany.mockResolvedValue([{ trackId: 'a' }, { trackId: 'b' }, { trackId: 'c' }] as any);
  });

  it('saves a permutation of the current tracks in one statement', async () => {
    prismaMock.$executeRaw.mockResolvedValue(3);
    const res = await authedPut('/api/playlists/playlist-1/tracks/order', owner, { trackIds: ['c', 'a', 'b'] });
    expect(res.status).toBe(200);
    expect(prismaMock.$executeRaw).toHaveBeenCalledTimes(1);
    expect(prismaMock.$executeRaw.mock.calls[0].slice(1)).toEqual([['c', 'a', 'b'], 'playlist-1']);
  });

  it.each([
    ['a missing track', ['c', 'a']],
    ['an unknown track', ['c', 'a', 'z']],
    ['a duplicate', ['a', 'a', 'b', 'c']],
  ])('409s on %s instead of half-saving', async (_label, trackIds) => {
    const res = await authedPut('/api/playlists/playlist-1/tracks/order', owner, { trackIds });
    expect(res.status).toBe(409);
    expect(prismaMock.$executeRaw).not.toHaveBeenCalled();
  });
});

describe('POST /api/playlists/:id/tracks — position', () => {
  it('appends after the current last track', async () => {
    prismaMock.playlist.findUnique.mockResolvedValue({ id: 'playlist-1', ownerId: owner.id } as any);
    saavnMock.getTrack.mockResolvedValue({ id: 'new' } as any);
    prismaMock.playlistTrack.findUnique.mockResolvedValue(null);
    prismaMock.playlistTrack.aggregate.mockResolvedValue({ _max: { position: 4 } } as any);
    prismaMock.playlistTrack.create.mockResolvedValue({} as any);

    const res = await authedPost('/api/playlists/playlist-1/tracks', owner, { trackId: 'new' });

    expect(res.status).toBe(200);
    expect(prismaMock.playlistTrack.create).toHaveBeenCalledWith({ data: { playlistId: 'playlist-1', trackId: 'new', position: 5 } });
  });
});
