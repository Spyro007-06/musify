'use client';

import * as React from 'react';
import { usePathname } from 'next/navigation';
import { useTrackNavigation } from '@/hooks/use-go-back';
import { Sidebar } from './sidebar';
import { Topbar } from './topbar';
import { MobileNav } from './mobile-nav';
import { GlobalPlayer } from '@/components/player/global-player';
import { TogetherBar } from '@/components/player/together-bar';
import { DownloadProgress } from './download-progress';
import { DownloadsList } from '@/components/music/downloads-list';
import { Alert } from '@/components/ui/alert';
import { DownloadChooser } from '@/hooks/use-download-track';
import { useAuthStore } from '@/stores/auth-store';
import { usePlayerStore } from '@/stores/player-store';
import { cn } from '@/lib/utils/cn';

export interface AppShellProps {
  children: React.ReactNode;
  className?: string;
}

export function AppShell({ children, className }: AppShellProps) {
  const hasTrack = Boolean(usePlayerStore((s) => s.currentTrack));
  const isOffline = useAuthStore((s) => s.isOffline);
  const pathname = usePathname();
  useTrackNavigation();
  const mainRef = React.useRef<HTMLElement>(null);
  const lastPath = React.useRef(pathname);
  // <main> scrolls, not the window, so the browser can't return to where you were on Back.
  const scrollTops = React.useRef(new Map<string, number>());
  const wentBackTo = React.useRef<string | null>(null);

  React.useEffect(() => {
    const onPopState = () => {
      const path = window.location.pathname;
      // The router hears this first and usually shows the page at once, at its top (see below).
      if (path === lastPath.current) mainRef.current?.scrollTo(0, scrollTops.current.get(path) ?? 0);
      else wentBackTo.current = path;
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, []);

  // After a page change, start keyboard and screen-reader users at the new page, not the old link.
  // A layout effect, so the page is never painted at the old page's scroll position.
  React.useLayoutEffect(() => {
    if (pathname === lastPath.current) return;
    lastPath.current = pathname;
    // shortcut: lands in the right place only while the page's data is still cached (5 minutes);
    // wait for the content to load here if that turns out too short.
    if (mainRef.current) {
      mainRef.current.scrollTop = wentBackTo.current === pathname ? (scrollTops.current.get(pathname) ?? 0) : 0;
    }
    wentBackTo.current = null;
    // A tapped alert, link or icon shortcut can change the page under the open player or queue.
    const { closeExpanded, setQueueOpen } = usePlayerStore.getState();
    closeExpanded();
    setQueueOpen(false);
    mainRef.current?.focus({ preventScroll: true });
    if (!window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      mainRef.current?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 180, easing: 'ease-out' });
    }
  }, [pathname]);

  return (
    <div className={cn('flex h-dvh w-full flex-col overflow-hidden bg-canvas text-neutral-50', className)}>
      <a
        href="#main-content"
        className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-[100] focus:rounded-full focus:bg-brand-500 focus:px-4 focus:py-2 focus:text-sm focus:font-semibold focus:text-black"
      >
        Skip to content
      </a>

      {/* 1. Header / Topbar */}
      <Topbar />

      {/* 2. Middle Row: Sidebar + Scrollable Main Content */}
      <div className="flex flex-1 overflow-hidden pl-[env(safe-area-inset-left,0px)] pr-[env(safe-area-inset-right,0px)]">
        <Sidebar className="hidden md:flex shrink-0" />
        <main
          ref={mainRef}
          role="main"
          id="main-content"
          tabIndex={-1}
          onScroll={(e) => scrollTops.current.set(pathname, e.currentTarget.scrollTop)}
          className={cn(
            'min-w-0 flex-1 overflow-y-auto p-4 md:p-6 md:pb-6 focus:outline-none',
            hasTrack
              ? 'pb-[calc(8.5rem+env(safe-area-inset-bottom,0px))] short:pb-[calc(4.5rem+env(safe-area-inset-bottom,0px))]'
              : 'pb-[calc(4.5rem+env(safe-area-inset-bottom,0px))]'
          )}
        >
          {/* Pinned bars. Sticky counts from inside the padding, hence the negative top; hidden while both have nothing to show. */}
          <div className="sticky -top-4 z-30 -mx-4 -mt-4 mb-4 empty:hidden md:-top-6 md:-mx-6 md:-mt-6">
            <TogetherBar />
            <DownloadProgress />
          </div>
          {isOffline ? (
            <>
              <Alert variant="info" className="mb-6">
                No connection right now. Your saved songs still play, and everything else comes back by itself.
              </Alert>
              <DownloadsList />
            </>
          ) : (
            children
          )}
        </main>
      </div>

      {/* 3. Bottom: Global Audio Player */}
      <GlobalPlayer />

      {/* 4. Mobile Bottom Navigation (< md) */}
      <MobileNav className={hasTrack ? 'short:right-1/2 short:pr-2' : undefined} />

      {/* "Save in Musify" or "Save to this device", for any Download button */}
      <DownloadChooser />
    </div>
  );
}
