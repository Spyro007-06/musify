'use client';

import { ReactNode, useEffect } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { QueryProvider } from './query-provider';
import { useAudio } from '@/hooks/use-audio';
import { useAuthStore } from '@/stores/auth-store';
import { usePlayerStore } from '@/stores/player-store';
import { authApi } from '@/lib/api/auth';
import { ApiError } from '@/types/api';
import { useCurrentUser } from '@/hooks/use-current-user';
import { clearCsrfToken } from '@/lib/auth/csrf';
import { clearSessionMarker, hadSession, markSessionActive } from '@/lib/auth/session-marker';
import { ToastViewport } from '@/components/ui/toast';
import { AppSplash } from '@/components/layout/app-splash';

function AudioEngineManager() {
  useAudio();

  useEffect(() => {
    usePlayerStore.getState().hydratePreferences();
  }, []);

  return null;
}

function ServiceWorkerRegistrar() {
  const router = useRouter();
  useEffect(() => {
    if (!('serviceWorker' in navigator)) return;
    navigator.serviceWorker.register('/sw.js').catch(() => {
      // Offline shell is a nice-to-have; a failed registration shouldn't affect the app.
    });
    // A tapped release alert (public/sw.js): open it in place, so the music keeps playing.
    const onMessage = (event: MessageEvent) => {
      const path = event.data?.type === 'open' ? event.data.path : null;
      if (typeof path === 'string' && /^\/(?!\/)/.test(path)) router.push(path);
    };
    navigator.serviceWorker.addEventListener('message', onMessage);
    return () => navigator.serviceWorker.removeEventListener('message', onMessage);
  }, [router]);
  return null;
}

type LaunchWindow = Window & { launchQueue?: { setConsumer(open: (launch: { targetURL?: string }) => void): void } };

// The launch that loaded this page is reported too; it is already on screen.
let sawFirstLaunch = false;

// Buttons that get a light vibration, by their label; song rows and cards carry data-plays instead.
const VIBRATES = /^(Play|Pause|Shuffle play|Like|Unlike|Next track|Previous track)\b/;

/** What makes the installed app (Android APK, see /android) behave like one. */
function InstalledApp() {
  const router = useRouter();
  useEffect(() => {
    // A link, shared song or icon shortcut while the app is open comes here
    // instead of reloading the page, so the music keeps playing.
    (window as LaunchWindow).launchQueue?.setConsumer(({ targetURL }) => {
      if (!targetURL) return;
      const isFirst = !sawFirstLaunch && targetURL === performance.getEntriesByType('navigation')[0]?.name;
      sawFirstLaunch = true;
      const url = new URL(targetURL);
      // The app icon always asks for /home; keep the page that was open, as Android apps do.
      if (isFirst || url.origin !== window.location.origin || url.pathname === '/home') return;
      router.push(url.pathname + url.search);
    });

    const inApp = () => window.matchMedia('(display-mode: standalone) and (pointer: coarse)').matches;

    // No browser menu ("Open in new tab", "Copy link") on a long press.
    const onContextMenu = (event: MouseEvent) => {
      if (inApp() && !(event.target as Element).closest('input, textarea')) event.preventDefault();
    };
    const onClick = (event: MouseEvent) => {
      const pressed = (event.target as Element).closest('button, a, [data-plays]');
      if (!pressed || !inApp()) return;
      if (pressed.hasAttribute('data-plays') || VIBRATES.test(pressed.getAttribute('aria-label') ?? '')) {
        navigator.vibrate?.(15);
      }
    };
    document.addEventListener('contextmenu', onContextMenu);
    // Capture: many of these buttons stop the click from bubbling.
    document.addEventListener('click', onClick, true);
    return () => {
      document.removeEventListener('contextmenu', onContextMenu);
      document.removeEventListener('click', onClick, true);
    };
  }, [router]);
  return null;
}

const isAuthRejection = (err: unknown) => err instanceof ApiError && err.status >= 400 && err.status < 500;

// The backend (Render free tier) sleeps when idle, and every request through
// Vercel 502s for the ~30-50s it takes to wake. Keep the splash up and retry
// instead of dropping a still-valid session onto the login page.
const REFRESH_RETRY_DELAYS_MS = [2000, 4000, 8000, 15000, 30000]; // ~60s total

async function refreshWithRetry(isMounted: () => boolean) {
  for (let attempt = 0; ; attempt++) {
    try {
      return await authApi.refresh();
    } catch (err) {
      if (isAuthRejection(err) || attempt >= REFRESH_RETRY_DELAYS_MS.length || !isMounted()) throw err;
      await new Promise((r) => setTimeout(r, REFRESH_RETRY_DELAYS_MS[attempt]));
    }
  }
}

function SessionInitializer({ children }: { children: ReactNode }) {
  const { accessToken, isInitializing, setAuth, setAccessToken, setInitializing } = useAuthStore();
  const queryClient = useQueryClient();
  useCurrentUser();

  useEffect(() => {
    let mounted = true;

    async function initializeSession() {
      // If we don't have an access token, attempt a silent token refresh via HTTP-only cookie —
      // but only if this browser has ever actually had a session. A brand-new guest has no
      // refresh cookie at all, so skip the doomed round-trip entirely for them.
      if (!accessToken && hadSession()) {
        try {
          const res = await refreshWithRetry(() => mounted);
          if (mounted && res.data?.accessToken) {
            // The refresh above rotated the refreshToken cookie, which the
            // backend's CSRF check uses as its session identifier — the
            // cached CSRF token is now stale for any subsequent request.
            clearCsrfToken();
            markSessionActive();

            // /auth/refresh now returns the profile directly (the common
            // case) — set token+user atomically via setAuth so accessToken
            // never becomes truthy without a user alongside it, which would
            // otherwise enable useCurrentUser's own query and race it
            // against this flow. Only an older backend deploy omitting
            // `user` needs the separate GET /auth/me fallback below.
            if (res.data.user) {
              setAuth(res.data.user, res.data.accessToken);
              queryClient.setQueryData(['currentUser', res.data.accessToken], res.data.user);
            } else {
              setAccessToken(res.data.accessToken);
              const meRes = await authApi.getCurrentUser();
              if (mounted && meRes.data) {
                setAuth(meRes.data, res.data.accessToken);
                queryClient.setQueryData(['currentUser', res.data.accessToken], meRes.data);
              }
            }
          }
        } catch (err) {
          // Only an actual auth rejection (expired/invalid refresh token)
          // means there's truly no session to recover — stop retrying it.
          // A network hiccup or a cold-starting backend (very common on
          // mobile, where the app also gets backgrounded/killed and
          // relaunched far more often than a desktop tab) is not proof the
          // session is gone, and clearing the marker here would otherwise
          // permanently disable auto-login after one bad network blip.
          if (isAuthRejection(err)) {
            clearSessionMarker();
          }
        } finally {
          if (mounted) {
            setInitializing(false);
          }
        }
      } else {
        if (mounted) {
          setInitializing(false);
        }
      }
    }

    initializeSession();

    return () => {
      mounted = false;
    };
  }, [accessToken, setAuth, setAccessToken, setInitializing, queryClient]);

  // Render children unconditionally and layer the splash on top instead of
  // swapping the tree for it — see AppSplash's doc comment for why.
  return (
    <>
      {children}
      {isInitializing && <AppSplash />}
    </>
  );
}

export function AppProviders({ children }: { children: ReactNode }) {
  return (
    <QueryProvider>
      <SessionInitializer>
        <AudioEngineManager />
        <ServiceWorkerRegistrar />
        <InstalledApp />
        {children}
        <ToastViewport />
      </SessionInitializer>
    </QueryProvider>
  );
}
