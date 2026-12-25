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

  // After a page change, start keyboard and screen-reader users at the new page, not the old link.
  React.useEffect(() => {
    if (pathname === lastPath.current) return;
    lastPath.current = pathname;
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
      <div className="flex flex-1 overflow-hidden">
        <Sidebar className="hidden md:flex shrink-0" />
        <main
          ref={mainRef}
          role="main"
          id="main-content"
          tabIndex={-1}
          className={cn(
            'min-w-0 flex-1 overflow-y-auto p-4 md:p-6 md:pb-6 focus:outline-none',
            hasTrack
              ? 'pb-[calc(8rem+env(safe-area-inset-bottom,0px))]'
              : 'pb-[calc(4.5rem+env(safe-area-inset-bottom,0px))]'
          )}
        >
          <DownloadProgress />
          <TogetherBar />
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
      <MobileNav />

      {/* "Save in Musify" or "Save to this device", for any Download button */}
      <DownloadChooser />
    </div>
  );
}
