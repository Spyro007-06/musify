'use client';

import { Suspense, useState, useEffect } from 'react';
import Link from 'next/link';
import { Brand } from '@/components/layout/brand';
import { useRouter, useSearchParams } from 'next/navigation';
import { useAuth } from '@/hooks/use-auth';
import { toast } from '@/stores/toast-store';
import { ApiError } from '@/types/api';
import { Alert } from '@/components/ui/alert';
import { authApi } from '@/lib/api/auth';
import { passwordNeeds } from '@/lib/auth/password-needs';
import { safeRedirect } from '@/lib/auth/safe-redirect';

const LABEL = 'block text-sm font-medium text-neutral-400 mb-1';
const INPUT =
  'w-full rounded-md border border-neutral-700 bg-neutral-900 px-3 py-3 text-sm text-white placeholder:text-neutral-500 focus:outline-none focus:ring-1 focus:ring-brand-400 disabled:opacity-50';
const LINK = 'font-semibold text-white underline hover:text-neutral-200';

function ForgotPasswordForm() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const { resetPassword, isAuthenticated, isInitializing } = useAuth();

  const redirectUrl = safeRedirect(searchParams.get('redirect'));
  const query = `redirect=${encodeURIComponent(redirectUrl)}`;
  // In the address, because a phone may reload the page while you look up the code in your mail app.
  const hasCode = searchParams.get('step') === 'code';
  // Not through the router: it waits for the server, and meanwhile "Send Code" could be tapped again.
  const showStep = (step: 'email' | 'code') =>
    window.history.pushState(null, '', `/forgot-password?${query}&step=${step}`);

  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [password, setPassword] = useState('');
  const [isLoading, setIsLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const missing = passwordNeeds(password);

  useEffect(() => {
    if (!isInitializing && isAuthenticated) {
      router.replace(redirectUrl);
    }
  }, [isAuthenticated, isInitializing, router, redirectUrl]);

  useEffect(() => setError(null), [hasCode]);

  if (isAuthenticated) {
    return null;
  }

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (hasCode && missing.length > 0) {
      setError(`Password needs ${missing.join(', ')}`);
      return;
    }

    setIsLoading(true);
    setError(null);

    try {
      if (hasCode) {
        await resetPassword({ email, code: code.replace(/\s/g, ''), password }, redirectUrl);
        toast.success('Your new password is set.');
      } else {
        await authApi.forgotPassword(email);
        showStep('code');
      }
    } catch (err) {
      setError(
        err instanceof ApiError
          ? err.errors?.[0]?.message || err.message
          : "That didn't work. Please try again."
      );
    } finally {
      setIsLoading(false);
    }
  };

  const text = hasCode
    ? {
        title: 'Check your email.',
        // Musify doesn't say whether an address has an account.
        subtitle: 'If you have an account, a code is on its way. Look in your spam folder too.',
        action: isLoading ? 'Saving...' : 'Set New Password',
      }
    : {
        title: 'Forgot your password?',
        subtitle: "We'll email you a code for a new one.",
        action: isLoading ? 'Sending...' : 'Send Code',
      };

  return (
    <div className="w-full max-w-sm rounded-2xl border border-neutral-800 bg-surface p-6 sm:p-8 shadow-2xl">
      <Link href="/" aria-label="Musify home" className="mb-8 flex justify-center"><Brand /></Link>
      <h1 className="mb-2 text-center text-3xl font-bold text-neutral-50">{text.title}</h1>
      <p aria-live="polite" className="mb-7 text-center text-sm text-neutral-400">{text.subtitle}</p>

      {error && (
        <div className="mb-4">
          <Alert variant="danger">{error}</Alert>
        </div>
      )}

      <form onSubmit={handleSubmit} className="space-y-4">
        <div>
          <label htmlFor="reset-email" className={LABEL}>
            Email
          </label>
          <input
            id="reset-email"
            type="email"
            // Tells the browser which login the new password belongs to.
            autoComplete={hasCode ? 'username' : 'email'}
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            placeholder="you@example.com"
            disabled={isLoading}
            className={INPUT}
          />
        </div>

        {hasCode && (
          <>
            <div>
              <label htmlFor="reset-code" className={LABEL}>
                Code
              </label>
              <input
                id="reset-code"
                type="text"
                inputMode="numeric"
                autoComplete="one-time-code"
                autoFocus={email !== ''}
                value={code}
                onChange={(e) => setCode(e.target.value)}
                placeholder="The number from the email"
                disabled={isLoading}
                className={INPUT}
              />
            </div>

            <div>
              <label htmlFor="reset-password" className={LABEL}>
                New Password
              </label>
              <input
                id="reset-password"
                type="password"
                autoComplete="new-password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="8+ chars, upper & lowercase, a number & symbol"
                disabled={isLoading}
                aria-describedby="reset-password-hint"
                className={INPUT}
              />
              {password.length > 0 && (
                <p
                  id="reset-password-hint"
                  className={`mt-1.5 text-xs ${missing.length === 0 ? 'text-brand-400' : 'text-neutral-500'}`}
                >
                  {missing.length === 0 ? '✓ Strong enough' : `Still needs: ${missing.join(', ')}`}
                </p>
              )}
            </div>
          </>
        )}

        <button
          type="submit"
          disabled={isLoading || !email || (hasCode && (!code.trim() || !password))}
          className="w-full rounded-full bg-brand-400 py-3 text-sm font-semibold text-black hover:bg-brand-300 transition-colors disabled:opacity-50 disabled:pointer-events-none"
        >
          {text.action}
        </button>
      </form>

      <p className="mt-6 text-center text-xs">
        <button
          type="button"
          onClick={() => showStep(hasCode ? 'email' : 'code')}
          disabled={isLoading}
          className={`${LINK} disabled:opacity-50`}
        >
          {hasCode ? 'Send a new code' : 'I have a code'}
        </button>
      </p>
      <p className="mt-3 text-center text-xs text-neutral-400">
        Remembered it?{' '}
        <Link href={`/login?${query}`} className={LINK}>
          Log in
        </Link>
      </p>
    </div>
  );
}

export default function ForgotPasswordPage() {
  return (
    <div className="flex min-h-dvh items-center justify-center auth-backdrop px-4 py-10 text-neutral-50">
      <Suspense fallback={<div className="text-neutral-500 text-sm">Loading...</div>}>
        <ForgotPasswordForm />
      </Suspense>
    </div>
  );
}
