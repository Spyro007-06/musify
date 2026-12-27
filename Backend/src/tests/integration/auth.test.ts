import request from 'supertest';
import jwt from 'jsonwebtoken';
import app from '../../app';
import { getCsrfToken } from '../helpers/csrf';
import { prismaMock } from '../setup/prismaMock';
import { supabaseAdminAuthMock, supabaseAuthMock } from '../setup/supabaseMock';

const fakeDbUser = {
  id: 'user-1',
  supabaseId: 'supabase-uid-1',
  email: 'jane@example.com',
  username: 'jane',
  displayName: 'Jane',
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

describe('POST /api/auth/signup', () => {
  it('rejects a body missing required fields with 422', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);

    const res = await agent
      .post('/api/auth/signup')
      .set('x-csrf-token', csrfToken)
      .send({ email: 'not-an-email' });

    expect(res.status).toBe(422);
    expect(res.body.success).toBe(false);
  });

  it('rejects an attempt to self-assign role=ADMIN (privilege escalation)', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);

    const res = await agent
      .post('/api/auth/signup')
      .set('x-csrf-token', csrfToken)
      .send({
        email: 'attacker@example.com',
        username: 'attacker',
        password: 'password123',
        role: 'ADMIN',
      });

    // zod rejects the enum value entirely, rather than silently downgrading it
    expect(res.status).toBe(422);
  });

  it('creates a user on a valid signup and never leaks a plaintext password back', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);

    prismaMock.user.findUnique.mockResolvedValueOnce(null); // email check
    prismaMock.user.findUnique.mockResolvedValueOnce(null); // username check
    supabaseAdminAuthMock.createUser.mockResolvedValue({
      data: { user: { id: 'supabase-uid-1' } },
      error: null,
    });
    prismaMock.user.create.mockResolvedValue(fakeDbUser as any);
    supabaseAuthMock.signInWithPassword.mockResolvedValue({
      data: { session: { access_token: 'access-token', refresh_token: 'refresh-token', expires_in: 3600 } },
      error: null,
    });

    const res = await agent
      .post('/api/auth/signup')
      .set('x-csrf-token', csrfToken)
      .send({ email: 'jane@example.com', username: 'jane', password: 'password123' });

    expect(res.status).toBe(201);
    expect(res.body.success).toBe(true);
    expect(res.body.data.user.email).toBe('jane@example.com');
    expect(JSON.stringify(res.body)).not.toContain('password123');
  });

  it('returns 409 when the email is already registered', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);

    prismaMock.user.findUnique.mockResolvedValueOnce(fakeDbUser as any);

    const res = await agent
      .post('/api/auth/signup')
      .set('x-csrf-token', csrfToken)
      .send({ email: 'jane@example.com', username: 'jane', password: 'password123' });

    expect(res.status).toBe(409);
    expect(res.body.success).toBe(false);
  });

  it('rejects a POST without a valid CSRF token', async () => {
    const res = await request(app)
      .post('/api/auth/signup')
      .send({ email: 'jane@example.com', username: 'jane', password: 'password123' });

    expect(res.status).toBeGreaterThanOrEqual(400);
    expect(res.status).toBeLessThan(500);
  });

  it('FIXED: returns a clean 409 (not a 500 leaking the raw Supabase message) when Supabase Auth itself rejects the email as already registered', async () => {
    // Simulates an email that exists in Supabase Auth but has no matching
    // public.User row yet (e.g. an orphaned signup attempt) — the DB-side
    // findUnique checks both pass (no row found), so this can only be
    // caught via Supabase's own error message.
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);

    prismaMock.user.findUnique.mockResolvedValueOnce(null); // email check
    prismaMock.user.findUnique.mockResolvedValueOnce(null); // username check
    supabaseAdminAuthMock.createUser.mockResolvedValue({
      data: { user: null },
      error: { message: 'A user with this email address has already been registered' },
    });

    const res = await agent
      .post('/api/auth/signup')
      .set('x-csrf-token', csrfToken)
      .send({ email: 'orphaned@example.com', username: 'orphaned', password: 'password123' });

    expect(res.status).toBe(409);
    expect(res.body.success).toBe(false);
    expect(res.body.message).not.toContain('Supabase');
    expect(JSON.stringify(res.body)).not.toContain('A user with this email address');
    expect(prismaMock.user.create).not.toHaveBeenCalled();
  });
});

describe('POST /api/auth/login', () => {
  it('returns 401 for invalid credentials without leaking whether the email exists', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);

    supabaseAuthMock.signInWithPassword.mockResolvedValue({
      data: { user: null, session: null },
      error: { message: 'Invalid login credentials' },
    });

    const res = await agent
      .post('/api/auth/login')
      .set('x-csrf-token', csrfToken)
      .send({ email: 'jane@example.com', password: 'wrong-password' });

    expect(res.status).toBe(401);
  });

  it('logs in successfully and returns an access token', async () => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);

    supabaseAuthMock.signInWithPassword.mockResolvedValue({
      data: { user: { id: 'supabase-uid-1' }, session: { access_token: 'tok', refresh_token: 'refresh', expires_in: 3600 } },
      error: null,
    });
    prismaMock.user.findUnique.mockResolvedValue(fakeDbUser as any);

    const res = await agent
      .post('/api/auth/login')
      .set('x-csrf-token', csrfToken)
      .send({ email: 'jane@example.com', password: 'password123' });

    expect(res.status).toBe(200);
    expect(res.body.data.accessToken).toBe('tok');
  });

  it.each([
    ['Jane', 'jane'],
    ['jane', 'Jane'],
    ['jane', 'jane'],
  ])('finds the account when "%s" is typed for the username "%s"', async (typed, username) => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);

    supabaseAuthMock.signInWithPassword.mockResolvedValue({
      data: { user: { id: 'supabase-uid-1' }, session: { access_token: 'tok', refresh_token: 'refresh', expires_in: 3600 } },
      error: null,
    });
    prismaMock.user.findUnique.mockImplementation((async ({ where }: any) =>
      where.supabaseId || where.username === username ? { ...fakeDbUser, username } : null) as any);

    const res = await agent
      .post('/api/auth/login')
      .set('x-csrf-token', csrfToken)
      .send({ username: typed, password: 'password123' });

    expect(res.status).toBe(200);
    expect(supabaseAuthMock.signInWithPassword).toHaveBeenCalledWith({ email: 'jane@example.com', password: 'password123' });
  });
});

describe('resetting a password with an emailed code', () => {
  // Each test uses its own address: the limit counts per address.
  const post = async (path: string, body: object, ip = '203.0.113.1') => {
    const agent = request.agent(app);
    const csrfToken = await getCsrfToken(agent);
    return agent.post(`/api/auth/${path}`).set('x-csrf-token', csrfToken).set('x-forwarded-for', ip).send(body);
  };
  const wrongCode = { data: { user: null, session: null }, error: { code: 'otp_expired', status: 403 } };
  /** The access token of someone who logged in by this method. */
  const tokenFrom = (method: string, minutesAgo = 0) =>
    jwt.sign({ sub: 'supabase-uid-1', amr: [{ method, timestamp: Date.now() / 1000 - minutesAgo * 60 }] }, 'any');
  const rightCode = () => ({ data: { session: { access_token: tokenFrom('otp'), refresh_token: 'kept' } }, error: null });
  const jane = { data: { user: { id: 'supabase-uid-1', email: 'jane@example.com' } }, error: null };

  it('answers the same whether or not the email has an account', async () => {
    supabaseAuthMock.resetPasswordForEmail.mockResolvedValue({ data: {}, error: null });

    const res = await post('forgot-password', { email: 'maybe@example.com' });

    expect(res.status).toBe(200);
    expect(res.body.message).toMatch(/^If this email has an account/);
    expect(supabaseAuthMock.resetPasswordForEmail).toHaveBeenCalledWith('maybe@example.com');
  });

  it('says so when no email can be sent, without passing on what Supabase said', async () => {
    supabaseAuthMock.resetPasswordForEmail.mockResolvedValue({
      data: null,
      error: { code: 'email_address_not_authorized', status: 400, message: 'Email address "x@example.com" ...' },
    });
    const res = await post('forgot-password', { email: 'x@example.com' });
    expect(res.status).toBe(503);
    expect(JSON.stringify(res.body)).not.toContain('x@example.com');

    supabaseAuthMock.resetPasswordForEmail.mockResolvedValue({
      data: null,
      error: { code: 'over_email_send_rate_limit', status: 429 },
    });
    expect((await post('forgot-password', { email: 'x@example.com' })).status).toBe(429);
  });

  it.each(['verify-reset-code', 'reset-password'])('%s changes nothing for a wrong code', async (path) => {
    supabaseAuthMock.verifyOtp.mockResolvedValue(wrongCode);

    const res = await post(path, { email: `wrong-${path}@example.com`, code: '000000', password: 'N3w-password' });

    expect(res.status).toBe(400);
    expect(res.body.message).toBe('That code is wrong or has expired.');
    expect(res.body.data).toBeUndefined();
    expect(supabaseAdminAuthMock.updateUserById).not.toHaveBeenCalled();
  });

  it('swaps a right code for a token, without logging in yet', async () => {
    const right = rightCode();
    supabaseAuthMock.verifyOtp.mockResolvedValue(right);

    const res = await post('verify-reset-code', { email: 'jane@example.com', code: '123456' });

    expect(res.status).toBe(200);
    expect(res.body.data).toEqual({ resetToken: right.data.session.access_token });
    expect(String(res.headers['set-cookie'])).not.toContain('refreshToken');
    expect(supabaseAuthMock.verifyOtp).toHaveBeenCalledWith({
      email: 'jane@example.com',
      token: '123456',
      type: 'recovery',
    });
    expect(supabaseAdminAuthMock.updateUserById).not.toHaveBeenCalled();
  });

  it.each([
    ['new-password', { resetToken: tokenFrom('otp') }],
    ['reset-password', { email: 'jane@example.com', code: '123456' }],
  ])('%s sets the password of the account the code belongs to, and logs in', async (path, proof) => {
    supabaseAuthMock.verifyOtp.mockResolvedValue(rightCode());
    supabaseAuthMock.getUser.mockResolvedValue(jane);
    supabaseAdminAuthMock.updateUserById.mockResolvedValue({ data: {}, error: null });
    supabaseAuthMock.signInWithPassword.mockResolvedValue({
      data: { user: { id: 'supabase-uid-1' }, session: { access_token: 'tok', refresh_token: 'fresh', expires_in: 3600 } },
      error: null,
    });
    prismaMock.user.findUnique.mockResolvedValue(fakeDbUser as any);

    const res = await post(path, { ...proof, password: 'N3w-password' });

    expect(res.status).toBe(200);
    expect(res.body.data.accessToken).toBe('tok');
    expect(String(res.headers['set-cookie'])).toContain('refreshToken=fresh');
    expect(supabaseAdminAuthMock.updateUserById).toHaveBeenCalledWith('supabase-uid-1', { password: 'N3w-password' });
    expect(supabaseAuthMock.signInWithPassword).toHaveBeenCalledWith({
      email: 'jane@example.com',
      password: 'N3w-password',
    });
  });

  it.each([
    ['of an ordinary login', tokenFrom('password'), jane],
    ['from a code that was checked long ago', tokenFrom('otp', 11), jane],
    ['that has set a password already', tokenFrom('otp'), { data: { user: null }, error: { code: 'session_not_found' } }],
  ])('sets no password for a token %s', async (_which, resetToken, supabaseSays) => {
    supabaseAuthMock.getUser.mockResolvedValue(supabaseSays);

    const res = await post('new-password', { resetToken, password: 'N3w-password' });

    expect(res.status).toBe(400);
    expect(res.body.message).toBe('That took too long. Please ask for a new code.');
    expect(supabaseAdminAuthMock.updateUserById).not.toHaveBeenCalled();
  });

  it('does not use up the code when the password or the code cannot be right', async () => {
    const good = { email: 'early@example.com', code: '123456', password: 'N3w-password' };
    expect((await post('reset-password', { ...good, password: 'short' })).status).toBe(422);
    expect((await post('reset-password', { ...good, code: '12 34' })).status).toBe(422);
    expect((await post('verify-reset-code', { ...good, code: '12 34' })).status).toBe(422);
    expect(supabaseAuthMock.verifyOtp).not.toHaveBeenCalled();
  });

  it('stops guessing at one address, however many IPs it comes from', async () => {
    supabaseAuthMock.verifyOtp.mockResolvedValue(wrongCode);
    // Both ways to try a code count together.
    const guess = (n: number, email: string) =>
      post(
        n % 2 ? 'verify-reset-code' : 'reset-password',
        { email, code: String(100000 + n), password: 'N3w-password' },
        `198.51.100.${n}`
      );

    for (let n = 1; n <= 10; n++) expect((await guess(n, 'victim@example.com')).status).toBe(400);
    expect((await guess(11, 'Victim@Example.com')).status).toBe(429);
    expect(supabaseAuthMock.verifyOtp).toHaveBeenCalledTimes(10);
    expect((await guess(12, 'someone-else@example.com')).status).toBe(400);
  });
});

describe('GET /api/auth/me', () => {
  it('rejects a request with no Authorization header', async () => {
    const res = await request(app).get('/api/auth/me');
    expect(res.status).toBe(401);
  });

  it('rejects a malformed/invalid JWT', async () => {
    const res = await request(app).get('/api/auth/me').set('Authorization', 'Bearer not-a-real-jwt');
    expect(res.status).toBe(401);
  });

  it('returns the profile for a valid token', async () => {
    const token = jwt.sign({ sub: 'supabase-uid-1' }, process.env.SUPABASE_JWT_SECRET!);
    prismaMock.user.findUnique.mockResolvedValue(fakeDbUser as any);

    const res = await request(app).get('/api/auth/me').set('Authorization', `Bearer ${token}`);

    expect(res.status).toBe(200);
    expect(res.body.data.username).toBe('jane');
  });

  it('rejects a token for a deactivated account', async () => {
    const token = jwt.sign({ sub: 'supabase-uid-1' }, process.env.SUPABASE_JWT_SECRET!);
    prismaMock.user.findUnique.mockResolvedValue({ ...fakeDbUser, isActive: false } as any);

    const res = await request(app).get('/api/auth/me').set('Authorization', `Bearer ${token}`);

    expect(res.status).toBe(403);
  });
});
