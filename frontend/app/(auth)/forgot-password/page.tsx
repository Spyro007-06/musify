'use client';

import { Suspense, useState, useEffect, useRef } from 'react';
import Link from 'next/link';
import { Brand } from '@/components/layout/brand';
import { useRouter, useSearchParams } from 'next/navigation';
import { useAuth } from '@/hooks/use-auth';
import { toast } from '@/stores/toast-store';
import { ApiError } from '@/types/api';
import { Alert } from '@/components/ui/alert';
import { CODE_LENGTH, CodeInput } from '@/components/ui/code-input';
import { authApi } from '@/lib/api/auth';
import { passwordNeeds } from '@/lib/auth/password-needs';
import { savedResetEmail, saveResetEmail } from '@/lib/auth/reset-email';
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

  const emailField = useRef<HTMLInputElement>(null);
  const [email, setEmail] = useState(savedResetEmail);
  // Not `email` itself, or its first letter could already open the next step.
  const [sentTo, setSentTo] = useState(email);
  const [code, setCode] = useState('');
  const [resetToken, setResetToken] = useState('');
  const [password, setPassword] = useState('');
  const [isLoading, setIsLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // In the address, because a phone may reload the page while you look up the code in your mail app.
  const asked = searchParams.get('step');
  const step = asked === 'password' && resetToken ? 'password' : asked === 'code' && sentTo ? 'code' : 'email';
  // Not through the router: it waits for the server, and meanwhile the button could be tapped again.
  const showStep = (next: typeof step, change: 'pushState' | 'replaceState' = 'pushState') =>
    window.history[change](null, '', `/forgot-password?${query}&step=${next}`);
  const enterCode = () => {
    saveResetEmail(email);
    setSentTo(email);
    showStep('code');
  };

  const missing = passwordNeeds(password);

  useEffect(() => {
    if (!isInitializing && isAuthenticated) {
      router.replace(redirectUrl);
    }
  }, [isAuthenticated, isInitializing, router, redirectUrl]);

  // Loading ends here and not when the server answers, or the old button could be tapped again.
  useEffect(() => {
    setError(null);
    setCode('');
    setIsLoading(false);
  }, [step]);

  if (isAuthenticated) {
    return null;
  }

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (step === 'password' && missing.length > 0) {
      setError(`Password needs ${missing.join(', ')}`);
      return;
    }

    setIsLoading(true);
    setError(null);

    try {
      if (step === 'email') {
        await authApi.forgotPassword(email);
        enterCode();
      } else if (step === 'code') {
        const res = await authApi.verifyResetCode(sentTo, code);
        setResetToken(res.data?.resetToken ?? '');
        // Replaces the code's step: its code is used up, so there is no going back to it.
        showStep('password', 'replaceState');
      } else {
        await resetPassword({ resetToken, password }, redirectUrl);
        saveResetEmail('');
        toast.success('Your new password is set.');
      }
    } catch (err) {
      setError(
        err instanceof ApiError
          ? err.errors?.[0]?.message || err.message
          : "That didn't work. Please try again."
      );
      // Only a refused code is useless. Without a connection, it may still be right.
      if (err instanceof ApiError && err.status === 400) setCode('');
      setIsLoading(false);
    }
  };

  const page = {
    email: {
      title: 'Forgot your password?',
      subtitle: "We'll email you a code for a new one.",
      action: isLoading ? 'Sending...' : 'Send Code',
      isFilled: email !== '',
    },
    code: {
      title: 'Check your email.',
      // Musify doesn't say whether an address has an account.
      subtitle: `If ${sentTo} has an account, a code is on its way. Look in your spam folder too.`,
      action: isLoading ? 'Checking...' : 'Verify Code',
      isFilled: code.length === CODE_LENGTH,
    },
    password: {
      title: 'Choose a new password.',
      subtitle: 'Your code was right. One last step.',
      action: isLoading ? 'Saving...' : 'Set New Password',
      isFilled: password !== '',
    },
  }[step];

  return (
    <div className="w-full max-w-sm rounded-2xl border border-neutral-800 bg-surface p-6 sm:p-8 shadow-2xl">
      <Link href="/" aria-label="Musify home" className="mb-8 flex justify-center"><Brand /></Link>
      <h1 className="mb-2 text-center text-3xl font-bold text-neutral-50">{page.title}</h1>
      <p aria-live="polite" className="mb-7 break-words text-center text-sm text-neutral-400">{page.subtitle}</p>

      {error && (
        <div className="mb-4">
          <Alert variant="danger">{error}</Alert>
        </div>
      )}

      <form onSubmit={handleSubmit} className="space-y-4">
        {step === 'email' && (
          <div>
            <label htmlFor="reset-email" className={LABEL}>
              Email
            </label>
            <input
              ref={emailField}
              id="reset-email"
              type="email"
              required
              autoComplete="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              placeholder="you@example.com"
              disabled={isLoading}
              className={INPUT}
            />
          </div>
        )}

        {step === 'code' && (
          <div>
            <label htmlFor="reset-code" className={LABEL}>
              6-digit code
            </label>
            <CodeInput id="reset-code" value={code} onChange={setCode} />
          </div>
        )}

        {step === 'password' && (
          <>
            {/* Tells the browser which login the new password belongs to. */}
            <input type="email" autoComplete="username" value={sentTo} readOnly hidden />
            <div>
              <label htmlFor="reset-password" className={LABEL}>
                New Password
              </label>
              <input
                id="reset-password"
                type="password"
                autoComplete="new-password"
                // Never disabled: it opens while the code's step is still loading, and would not get the cursor.
                autoFocus
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="8+ chars, upper & lowercase, a number & symbol"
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
          disabled={isLoading || !page.isFilled}
          className="w-full rounded-full bg-brand-400 py-3 text-sm font-semibold text-black hover:bg-brand-300 transition-colors disabled:opacity-50 disabled:pointer-events-none"
        >
          {page.action}
        </button>
      </form>

      <p className="mt-4 text-center text-xs">
        <button
          type="button"
          onClick={() => {
            if (step !== 'email') showStep('email');
            else if (emailField.current?.reportValidity()) enterCode();
          }}
          disabled={isLoading}
          className={`${LINK} py-2 disabled:opacity-50`}
        >
          {step === 'email' ? 'I have a code' : 'Send a new code'}
        </button>
      </p>
      <p className="mt-1 text-center text-xs text-neutral-400">
        Remembered it?{' '}
        <Link href={`/login?${query}`} className={`${LINK} inline-block py-2`}>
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
