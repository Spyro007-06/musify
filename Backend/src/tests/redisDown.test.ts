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
