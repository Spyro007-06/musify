'use client';

import * as React from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { Search } from 'lucide-react';
import { useAuthStore } from '@/stores/auth-store';
import { Brand } from './brand';
import { UserMenu } from './user-menu';
import { LanguageSelector } from './language-selector';
import { cn } from '@/lib/utils/cn';

/**
 * Derives a human-readable title from the current route pathname.
 */
function getPageTitle(pathname: string): string {
  if (pathname === '/home') return 'Home';
  if (pathname === '/search') return 'Search';
  if (pathname === '/discover') return 'Discover';
  if (pathname === '/browse') return 'Browse';
  if (pathname === '/library') return 'Your Library';
  if (pathname === '/library/liked') return 'Liked Songs';
  if (pathname === '/library/recently-played') return 'Recently Played';
  if (pathname === '/library/playlists') return 'Playlists';
  if (pathname === '/library/downloads') return 'Downloads';
  if (pathname === '/library/stats') return 'Your Stats';
  if (pathname.startsWith('/artists/')) return 'Artist Profile';
  if (pathname.startsWith('/albums/')) return 'Album';
  if (pathname.startsWith('/playlists/')) return 'Playlist';
  if (pathname === '/ai') return 'AI Studio';
  if (pathname === '/ai/playlist') return 'AI Playlist Generator';
  if (pathname === '/profile') return 'Your Profile';
  if (pathname === '/settings') return 'Settings';
  return 'MUSIFY';
}

export function Topbar({ className }: { className?: string }) {
  const pathname = usePathname();
  const { user, isAuthenticated, isOffline } = useAuthStore();

  const title = getPageTitle(pathname);

  return (
    <header
      className={cn(
        // Above the sticky bars, the player and the bottom menu, so an open dropdown covers them.
        'sticky top-0 z-[45] flex h-[calc(3.5rem+env(safe-area-inset-top,0px))] short:h-[calc(3rem+env(safe-area-inset-top,0px))] md:h-[calc(4rem+env(safe-area-inset-top,0px))] w-full items-center justify-between border-b border-neutral-800 bg-surface/90 pl-[calc(1rem+env(safe-area-inset-left,0px))] pr-[calc(1rem+env(safe-area-inset-right,0px))] pt-[env(safe-area-inset-top,0px)] md:px-6 backdrop-blur-md',
        className
      )}
    >
      {/* Left: logo on mobile (sidebar already carries it on desktop) / page title on desktop */}
      <div className="flex items-center gap-3 shrink-0">
        <Link href="/home" aria-label="Musify home" className="flex py-2 md:hidden hover:opacity-90">
          <Brand size="sm" />
        </Link>
        <p className="hidden md:block text-lg font-bold text-white tracking-tight">
          {title}
        </p>
      </div>

      {/* Center: Search entry link (hidden on small mobile screens if on search page) */}
      <div className="hidden sm:flex items-center max-w-xs w-full min-w-0 mx-4">
        <Link
          href="/search"
          aria-label="Go to search"
          className="flex items-center gap-2.5 w-full rounded-full border border-neutral-800 bg-neutral-900/90 px-3.5 py-2 text-sm text-neutral-400 transition-colors hover:border-neutral-700 hover:text-neutral-200"
        >
          <Search className="h-4 w-4 shrink-0 text-neutral-500" />
          <span className="truncate">Search songs, artists, albums...</span>
        </Link>
      </div>

      {/* Right: User area / guest auth buttons */}
      <div className="flex items-center gap-2 sm:gap-3 shrink-0">
        {isAuthenticated && user ? (
          <>
            <LanguageSelector />
            <UserMenu user={user} />
          </>
        ) : isOffline ? null : (
          <div className="flex items-center gap-2">
            <Link
              href={`/login?redirect=${encodeURIComponent(pathname)}`}
              className="rounded-full px-3.5 py-1.5 text-xs font-semibold text-neutral-300 hover:text-white transition-colors"
            >
              Log in
            </Link>
            <Link
              href={`/signup?redirect=${encodeURIComponent(pathname)}`}
              className="rounded-full bg-brand-400 px-4 py-1.5 text-xs font-semibold text-black hover:bg-brand-300 transition-colors"
            >
              Sign up
            </Link>
          </div>
        )}
      </div>
    </header>
  );
}
