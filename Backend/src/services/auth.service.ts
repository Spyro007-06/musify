import { supabase, supabaseAdmin } from '@config/supabase';
import { prisma } from '@config/database';
import { ApiError } from '@utils/ApiError';
import { logger } from '@utils/logger';
import { HTTP_STATUS } from '@constants/httpCodes';
import { ERROR_MESSAGES } from '@constants/messages';
import { IUser } from '@interfaces/IUser';
import { signupSchema } from '@validators/auth.validator';
import { z } from 'zod';

type SignupInput = z.infer<typeof signupSchema>;

/** How long you can take to choose a new password after your code was checked. */
const RESET_TOKEN_SECONDS = 10 * 60;

export class AuthService {
  /**
   * Format a public users table row into the IUser interface
   */
  private static formatUser(user: any): IUser {
    return {
      id: user.id,
      supabaseId: user.supabaseId,
      email: user.email,
      username: user.username,
      displayName: user.displayName,
      avatarUrl: user.avatarUrl,
      bio: user.bio,
      role: user.role,
      isVerified: user.isVerified,
      isActive: user.isActive,
      isPremium: user.isPremium,
      premiumUntil: user.premiumUntil,
      createdAt: user.createdAt,
      updatedAt: user.updatedAt,
      deletedAt: user.deletedAt,
    };
  }

  /**
   * Sign up: creates a Supabase Auth user, then inserts a profile row.
   */
  public static async signup(input: SignupInput): Promise<{ user: IUser; session: any }> {
    // Check if email already exists in our public users table
    const existingEmail = await prisma.user.findUnique({
      where: { email: input.email },
    });
    if (existingEmail) {
      throw ApiError.conflict(ERROR_MESSAGES.EMAIL_ALREADY_EXISTS);
    }

    // Check if username already exists in our public users table
    const existingUsername = await prisma.user.findUnique({
      where: { username: input.username },
    });
    if (existingUsername) {
      throw ApiError.conflict(ERROR_MESSAGES.USERNAME_ALREADY_EXISTS);
    }

    // Create the auth user in Supabase Auth (handles email uniqueness + password hashing)
    const { data: authData, error: authError } = await supabaseAdmin.auth.admin.createUser({
      email: input.email,
      password: input.password,
      email_confirm: true, // auto-confirm for now; set false to require email verification
      user_metadata: {
        username: input.username,
        displayName: input.displayName || input.username,
        role: input.role,
      },
    });

    if (authError) {
      // Supabase's real message is "...has already been registered" — a plain
      // `.includes('already registered')` never matches it, which let a
      // duplicate-email signup (e.g. an orphaned Supabase Auth user with no
      // matching public.User row — the first check above only catches
      // duplicates that already have a public.User row) fall through to a
      // raw 500 that leaked Supabase's internal error message to the client.
      const lowerMessage = authError.message.toLowerCase();
      if (lowerMessage.includes('already') && lowerMessage.includes('registered')) {
        throw ApiError.conflict(ERROR_MESSAGES.EMAIL_ALREADY_EXISTS);
      }
      throw ApiError.internal(authError.message);
    }

    const supabaseUid = authData.user!.id;

    // From here on, a Supabase Auth user exists but signup isn't complete yet.
    // If anything below fails — a race-condition username collision that
    // slipped past the pre-check above, a DB blip, a failed sign-in — the
    // auth user must not be left behind: it permanently occupies this email,
    // so every retry would incorrectly report "already registered" while the
    // account itself never got a public.User row and can never log in.
    try {
      // Insert public profile row linked to Supabase Auth UID
      const user = await prisma.user.create({
        data: {
          supabaseId: supabaseUid,
          email: input.email,
          username: input.username,
          displayName: input.displayName || input.username,
          role: input.role,
          isVerified: true,
          isActive: true,
        },
      });

      // Sign the user in to get a session/tokens
      const { data: sessionData, error: sessionError } = await supabase.auth.signInWithPassword({
        email: input.email,
        password: input.password,
      });

      if (sessionError) {
        throw ApiError.internal(sessionError.message);
      }

      return {
        user: this.formatUser(user),
        session: sessionData.session,
      };
    } catch (err) {
      await supabaseAdmin.auth.admin.deleteUser(supabaseUid).catch(() => {
        // Best-effort cleanup — if this also fails, the original error below
        // still surfaces to the caller rather than being masked by it.
      });
      throw err;
    }
  }

  /**
   * Login with email or username + password.
   * Supabase Auth only supports email login natively, so we resolve username → email first.
   */
  public static async login(emailOrUsername: string, password: string): Promise<{ user: IUser; session: any }> {
    let email = emailOrUsername;

    // If the input doesn't look like an email, look up the email by username
    if (!emailOrUsername.includes('@')) {
      const byUsername = (username: string) =>
        prisma.user.findUnique({ where: { username }, select: { email: true, isActive: true, deletedAt: true } });
      // iPhones capitalise the first letter by themselves, at sign-up or at sign-in.
      const first = emailOrUsername.charAt(0);
      const flipped = first === first.toUpperCase() ? first.toLowerCase() : first.toUpperCase();
      const found = (await byUsername(emailOrUsername)) ?? (await byUsername(flipped + emailOrUsername.slice(1)));
      if (!found || found.deletedAt) {
        throw ApiError.unauthorized(ERROR_MESSAGES.INVALID_CREDENTIALS);
      }
      if (!found.isActive) {
        throw ApiError.forbidden(ERROR_MESSAGES.ACCOUNT_INACTIVE);
      }
      email = found.email;
    }

    // Authenticate via Supabase Auth
    const { data, error } = await supabase.auth.signInWithPassword({ email, password });

    if (error || !data.user) {
      throw ApiError.unauthorized(ERROR_MESSAGES.INVALID_CREDENTIALS);
    }

    // Fetch public profile
    const user = await prisma.user.findUnique({
      where: { supabaseId: data.user.id, deletedAt: null },
    });

    if (!user) {
      throw ApiError.unauthorized(ERROR_MESSAGES.USER_NOT_FOUND);
    }

    if (!user.isActive) {
      throw ApiError.forbidden(ERROR_MESSAGES.ACCOUNT_INACTIVE);
    }

    return {
      user: this.formatUser(user),
      session: data.session,
    };
  }

  /**
   * Emails a code for a new password. Supabase sends it, and answers the same
   * for an address without an account.
   */
  public static async sendPasswordResetCode(email: string): Promise<void> {
    const { error } = await supabase.auth.resetPasswordForEmail(email);
    if (!error) return;

    if (error.code === 'over_email_send_rate_limit') {
      throw ApiError.tooManyRequests(ERROR_MESSAGES.OTP_TOO_SOON);
    }
    // Without its message, which can contain the address. See "Password reset emails" in RUNBOOK.md.
    logger.error('Password reset email not sent', { code: error.code ?? error.name, status: error.status });
    throw new ApiError(HTTP_STATUS.SERVICE_UNAVAILABLE, ERROR_MESSAGES.OTP_NOT_SENT);
  }

  /**
   * Swaps the emailed code, which works once, for a token that sets a new
   * password. It is the access token of the session that Supabase opens.
   */
  public static async verifyResetCode(email: string, code: string): Promise<string> {
    const { data, error } = await supabase.auth.verifyOtp({ email, token: code, type: 'recovery' });
    if (error || !data.session) {
      throw ApiError.badRequest(ERROR_MESSAGES.OTP_INVALID);
    }
    return data.session.access_token;
  }

  /**
   * Sets a new password for whoever has a token from verifyResetCode, and logs them in.
   */
  public static async setNewPassword(
    resetToken: string,
    password: string
  ): Promise<{ user: IUser; session: any }> {
    // Fails once a password was set, because that ends the session: the token works once.
    const { data, error } = await supabase.auth.getUser(resetToken);
    // Every login has an access token. Only one from an emailed code may set a password.
    const claims = error ? null : (await supabase.auth.getClaims(resetToken)).data?.claims;
    const logins = (claims?.amr ?? []) as { method: string; timestamp: number }[];
    const oldest = Date.now() / 1000 - RESET_TOKEN_SECONDS;
    if (!data.user?.email || !logins.some((l) => l.method === 'otp' && l.timestamp > oldest)) {
      throw ApiError.badRequest(ERROR_MESSAGES.RESET_EXPIRED);
    }

    // Supabase logs out every device with this, the session from the code included.
    const { error: passwordError } = await supabaseAdmin.auth.admin.updateUserById(data.user.id, { password });
    if (passwordError) {
      throw passwordError.code === 'weak_password'
        ? ApiError.unprocessable(passwordError.message)
        : ApiError.internal(ERROR_MESSAGES.INTERNAL_SERVER_ERROR);
    }

    return this.login(data.user.email, password);
  }

  /**
   * Logout: invalidates the Supabase session.
   * Requires the user's access token to sign out from Supabase's side.
   */
  public static async logout(accessToken: string): Promise<void> {
    // Sign out the user by revoking their token in Supabase Auth
    const { error } = await supabaseAdmin.auth.admin.signOut(accessToken);

    if (error) {
      // Non-fatal — token may already be expired
      console.warn('Supabase signOut warning:', error.message);
    }
  }

  /**
   * Refresh session using a Supabase refresh token.
   *
   * Also returns the public profile, resolved from the same session's
   * supabaseId — the frontend's app-boot flow used to always follow this
   * with a separate GET /auth/me for it, adding a full sequential network
   * round trip to every cold load before the app could render. Fetching it
   * here means one round trip instead of two.
   */
  public static async refresh(refreshToken: string): Promise<{ accessToken: string; session: any; user: IUser | null }> {
    const { data, error } = await supabase.auth.refreshSession({ refresh_token: refreshToken });

    if (error || !data.session) {
      throw ApiError.unauthorized(ERROR_MESSAGES.REFRESH_TOKEN_INVALID);
    }

    let user: IUser | null = null;
    try {
      user = await this.getProfile(data.session.user.id);
    } catch {
      // Profile lookup failing shouldn't fail the refresh itself — the
      // frontend already falls back to its own GET /auth/me if user is null.
    }

    return {
      accessToken: data.session.access_token,
      session: data.session,
      user,
    };
  }

  /**
   * Get current user profile by their Supabase UID (from the verified JWT payload).
   */
  public static async getProfile(supabaseId: string): Promise<IUser> {
    const user = await prisma.user.findUnique({
      where: { supabaseId, deletedAt: null },
    });

    if (!user) {
      throw ApiError.notFound(ERROR_MESSAGES.USER_NOT_FOUND);
    }

    return this.formatUser(user);
  }
}
