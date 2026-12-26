/**
 * A song JioSaavn doesn't have is an answer, not an outage: it must not stop
 * playback for everyone else. Real SDK, real circuit breaker; only the network
 * is faked, with the answers JioSaavn gave on 26 December 2026.
 */
const catalog = ['K7pHpFNL', 'aRZbUYD7'];
let outage: Response | undefined;
let asked: string[] = [];

globalThis.fetch = (async (input: string) => {
  asked.push(input);
  if (outage) return outage.clone();
  const query = new URL(input).searchParams;
  switch (query.get('__call')) {
    case 'song.getDetails': {
      const ids = query.get('pids')!.split(',');
      if (ids.some((id) => id.length !== 8)) return Response.json({ status: 'failure', msg: 'something went wrong' });
      const songs = ids.filter((id) => catalog.includes(id)).map((id) => ({ id, title: 'Song' }));
      return Response.json(songs.length > 0 ? { songs } : { modules: {} });
    }
    case 'webapi.get':
      return Response.json([]);
    case 'webradio.createEntityStation':
      return Response.json({ stationid: 'station' });
    case 'webradio.getSong':
      return Response.json({ stationid: 'station', error: 'No new song found for current radio.' });
    default:
      return Response.json({ id: '1', title: 'Album', more_info: {} });
  }
}) as typeof fetch;

import { env } from '@config/env';
env.SAAVN_PROXY_URL = 'https://front.example/saavn'; // through the relay, as in production
// After those two: the service wraps the fetch it finds when it loads.
import { SaavnService } from '@services/saavn.service';
import { SaavnUpstreamError } from '@utils/SaavnUpstreamError';

const saavn = SaavnService.getInstance();
const GONE = 'K7pHpFNM';
const times = async (n: number, fn: (i: number) => Promise<unknown>) => {
  for (let i = 0; i < n; i++) await fn(i);
};

beforeEach(() => {
  outage = undefined;
  asked = [];
});

it('keeps playing for everyone else after plays of a missing song, and asks JioSaavn once per play', async () => {
  await times(10, async () => expect(await saavn.getTrackForStream(GONE)).toBeNull());
  expect(asked).toHaveLength(10); // no retries, and not remembered: it may be back next time
  expect(asked[0]).toMatch(/^https:\/\/front\.example\/saavn\?__call=song\.getDetails&/);
  expect(await saavn.getTrackForStream('K7pHpFNL')).toMatchObject({ id: 'K7pHpFNL' });
});

it('says a missing song is missing wherever it is looked up', async () => {
  await times(6, async () => expect(await saavn.getTrack(GONE)).toBeNull());
  expect(await saavn.getTracks([GONE])).toEqual([]);
  expect(await saavn.getSongByLinkToken('doesNotExist0')).toBeNull();
  expect(await saavn.getTrack('K7pHpFNL')).toMatchObject({ id: 'K7pHpFNL' });
});

it('leaves out an id in another format instead of losing the whole list', async () => {
  const songs = await saavn.getTracks(['K7pHpFNL', 'spotify:track:1', GONE, 'aRZbUYD7']);
  expect(songs.map((s) => s.id)).toEqual(catalog);
  asked = [];
  expect(await saavn.getTrackForStream('undefined')).toBeNull();
  expect(asked).toEqual([]);
});

it('gives a missing song an empty radio, and album pages keep loading', async () => {
  await times(6, async (i) => expect(await saavn.getSongSuggestions(`gone000${i}`)).toEqual([]));
  expect(await saavn.getAlbum('1')).toMatchObject({ id: '1' });
});

it.each([
  ['"something went wrong"', () => saavn.getTrackForStream('aRZbUYD7'), Response.json({ status: 'failure', msg: 'something went wrong' })],
  ['an error status with JSON', () => saavn.getTrack('aRZbUYD7'), Response.json({ error: 'overloaded' }, { status: 503 })],
  ['a refused request', () => saavn.getSongSuggestions('aRZbUYD7'), new Response('<HTML>Access Denied</HTML>', { status: 403 })],
])('still treats %s as an outage, and stops asking', async (_name, call, answer) => {
  outage = answer;
  await times(30, () => expect(call()).rejects.toBeInstanceOf(SaavnUpstreamError));
  asked = [];
  await expect(call()).rejects.toBeInstanceOf(SaavnUpstreamError);
  expect(asked).toEqual([]);
});
