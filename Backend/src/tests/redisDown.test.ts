import type { AddressInfo } from 'net';

/** Redis configured, but nothing answers at its address. */
describe('with Redis unreachable', () => {
  const realFetch = global.fetch;
  const redisCalls = jest.fn();

  beforeEach(() => {
    jest.resetModules();
    redisCalls.mockReset().mockRejectedValue(new TypeError('fetch failed'));
    global.fetch = ((url: any, init: any) => (String(url).includes('redis.test') ? redisCalls(url, init) : realFetch(url, init))) as any;
    process.env.UPSTASH_REDIS_REST_URL = 'https://redis.test';
    process.env.UPSTASH_REDIS_REST_TOKEN = 'test-token';
  });
  afterEach(() => {
    global.fetch = realFetch;
    delete process.env.UPSTASH_REDIS_REST_URL;
    delete process.env.UPSTASH_REDIS_REST_TOKEN;
  });

  it('caches in memory, and leaves Redis alone until the cooldown ends', async () => {
    const { withCache } = await import('@utils/cache');
    const fn = jest.fn().mockResolvedValue('a');

    expect(await withCache('k', 60, fn)).toBe('a');
    const tries = redisCalls.mock.calls.length;
    expect(tries).toBe(2); // the read and its one retry

    expect(await withCache('k', 60, fn)).toBe('a');
    expect(fn).toHaveBeenCalledTimes(1);
    expect(redisCalls).toHaveBeenCalledTimes(tries);

    const now = jest.spyOn(Date, 'now').mockReturnValue(Date.now() + 31_000);
    await withCache('k', 60, fn);
    now.mockRestore();
    expect(redisCalls.mock.calls.length).toBeGreaterThan(tries);
  });

  it('keeps limiting requests from memory instead of failing them', async () => {
    const { userHourlyLimiter } = await import('../middlewares/rateLimiter');
    const express = (await import('express')).default;
    const app = express();
    app.get('/', userHourlyLimiter('test', 2, 'Slow down.'), (_req, res) => { res.send('ok'); });
    const server = app.listen(0);
    try {
      const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/`;
      const statuses = [];
      for (let i = 0; i < 3; i++) statuses.push((await realFetch(url)).status);
      expect(statuses).toEqual([200, 200, 429]);
    } finally {
      server.close();
    }
  });
});

describe('with Redis answering', () => {
  const realFetch = global.fetch;
  const saved = new Map<string, unknown>();

  beforeEach(() => {
    jest.resetModules();
    saved.clear();
    // Upstash over HTTP: commands as arrays, one alone or several together, answers base64-encoded.
    const run = ([command, ...args]: string[]) => {
      if (command.toLowerCase() === 'set') saved.set(args[0], args[1]);
      const read = (key: string) => (saved.has(key) ? Buffer.from(String(saved.get(key))).toString('base64') : null);
      const name = command.toLowerCase();
      return { result: name === 'get' ? read(args[0]) : name === 'mget' ? args.map(read) : 'OK' };
    };
    global.fetch = (async (_url: any, init: any) => {
      const body = JSON.parse(init.body);
      return new Response(JSON.stringify(Array.isArray(body[0]) ? body.map(run) : run(body)));
    }) as any;
    process.env.UPSTASH_REDIS_REST_URL = 'https://redis.test';
    process.env.UPSTASH_REDIS_REST_TOKEN = 'test-token';
  });
  afterEach(() => {
    global.fetch = realFetch;
    delete process.env.UPSTASH_REDIS_REST_URL;
    delete process.env.UPSTASH_REDIS_REST_TOKEN;
  });

  it('shares a call still running, and finds saved songs again after a restart', async () => {
    const { withCache, withSongCache, clearMemoryCache } = await import('@utils/cache');
    const fn = jest.fn(async () => 'page');
    expect(await Promise.all([withCache('artist', 60, fn), withCache('artist', 60, fn)])).toEqual(['page', 'page']);
    expect(fn).toHaveBeenCalledTimes(1);

    const fetchSongs = jest.fn(async (ids: string[]) => ids.map((id) => ({ id })));
    await withSongCache(['a', 'b'], 60, fetchSongs);
    await new Promise((resolve) => setTimeout(resolve, 20)); // the writes aren't waited for
    clearMemoryCache(); // as a restart does
    expect(await withSongCache(['c', 'b', 'a'], 60, fetchSongs)).toEqual([{ id: 'c' }, { id: 'b' }, { id: 'a' }]);
    expect(fetchSongs).toHaveBeenLastCalledWith(['c']);
  });
});
