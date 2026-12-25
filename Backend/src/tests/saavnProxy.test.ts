import { env } from '@config/env';
import { viaSaavnProxy, withoutSimilarBios } from '@utils/saavnProxy';

describe('viaSaavnProxy', () => {
  const ok = (..._args: any[]) => Promise.resolve(new Response('{}'));

  it('sends JioSaavn api.php calls to the relay, keeping the query and adding the key', async () => {
    const real = jest.fn(ok);
    const f = viaSaavnProxy(real as any, 'https://front.example/saavn', 'k1');
    await f('https://www.jiosaavn.com/api.php?__call=search.getResults&q=Starboy', { headers: { 'User-Agent': 'ua' } });
    const [url, init] = real.mock.calls[0] as any;
    expect(url).toBe('https://front.example/saavn?__call=search.getResults&q=Starboy');
    expect(new Headers(init.headers).get('x-saavn-proxy-key')).toBe('k1');
    expect(new Headers(init.headers).get('user-agent')).toBe('ua');
  });

  it('leaves every other request alone', async () => {
    const real = jest.fn(ok);
    const f = viaSaavnProxy(real as any, 'https://front.example/saavn');
    const other = { headers: { a: 'b' } };
    await f('https://open.spotify.com/embed/track/x', other);
    await f('https://www.jiosaavn.com/api.phpx?__call=a', other); // look-alike, not the API
    expect(real.mock.calls.map((c: any) => c[0])).toEqual(['https://open.spotify.com/embed/track/x', 'https://www.jiosaavn.com/api.phpx?__call=a']);
    expect(real.mock.calls[0][1]).toBe(other);
  });

  it('handles URL objects too (the SDK passes a string today)', async () => {
    const real = jest.fn(ok);
    await viaSaavnProxy(real as any, 'https://front.example/saavn')(new URL('https://www.jiosaavn.com/api.php?__call=x'));
    expect(real.mock.calls[0][0]).toBe('https://front.example/saavn?__call=x');
  });
});

describe('withoutSimilarBios', () => {
  const realFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = realFetch;
    env.SAAVN_PROXY_URL = undefined;
  });

  it('lets an artist load when a similar artist has a plain-text bio (real SDK, through the relay as in production)', async () => {
    const network = jest.fn(async (..._args: any[]) => Response.json({
      artistId: '457536',
      name: 'Ilaiyaraaja',
      similarArtists: [{ id: '455454', name: 'Kamal Haasan', bio: 'Kamal Haasan is an actor and singer.' }],
      topSongs: [{ id: 's1', title: 'Song' }],
      topAlbums: [{ id: 'al1', title: 'Album', more_info: {} }],
    }));
    globalThis.fetch = network as any;
    env.SAAVN_PROXY_URL = 'https://front.example/saavn';
    // Loaded here, not at the top: the service wraps the fetch it finds when it loads.
    const { SaavnService } = await import('@services/saavn.service');
    const saavn = SaavnService.getInstance();

    expect(await saavn.getArtist('457536')).toMatchObject({ id: '457536', name: 'Ilaiyaraaja' });
    expect(await saavn.getArtistTopTracks('457536')).toMatchObject([{ id: 's1' }]);
    expect(await saavn.getArtistAlbums('457536')).toMatchObject([{ id: 'al1' }]);
    expect(await saavn.getRelatedArtists('457536')).toMatchObject([{ id: '455454', name: 'Kamal Haasan' }]);
    expect(network.mock.calls[0][0]).toMatch(/^https:\/\/front\.example\/saavn\?__call=artist\./);
  });

  it('hands back every other answer untouched', async () => {
    const answer = new Response('not even JSON');
    const f = withoutSimilarBios((async () => answer) as any);
    expect(await f('https://www.jiosaavn.com/api.php?__call=search.getResults&q=x')).toBe(answer);
  });
});
