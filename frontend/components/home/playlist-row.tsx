'use client';

import * as React from 'react';
import { UseQueryResult } from '@tanstack/react-query';
import { useMood } from '@/hooks/use-music';
import { MusicSection } from '@/components/music/music-section';
import { PlaylistCard } from '@/components/music/playlist-card';
import { ShelfRow, ShelfItem } from '@/components/music/shelf-row';
import { Playlist } from '@/types/playlist';
import { sessionShuffle } from '@/lib/utils/session-shuffle';

export interface PlaylistShelfProps {
  title: string;
  result: UseQueryResult<Playlist[]>;
  /** Not asked for yet: shown as loading. */
  isWaiting?: boolean;
  onPlay?: (playlist: Playlist) => void;
}

/** One horizontal row of playlists from any playlist query — a different 10 of them each app open. */
export function PlaylistShelf({ title, result, isWaiting, onPlay }: PlaylistShelfProps) {
  const { data, isError, error, refetch } = result;
  const isLoading = result.isLoading || (isWaiting && !data);
  const shown = React.useMemo(() => sessionShuffle(data || []).slice(0, 10), [data]);
  // A row with one or two playlists looks broken, so drop it, as Spotify does with an empty one.
  if (!isLoading && !isError && shown.length < 3) return null;

  return (
    <MusicSection
      title={title}
      isLoading={isLoading}
      isError={isError}
      error={error as Error | null}
      onRetry={refetch}
      skeletonType="album"
      skeletonCount={6}
    >
      <ShelfRow>
        {shown.map((playlist) => (
          <ShelfItem key={playlist.id}>
            <PlaylistCard playlist={playlist} onPlay={onPlay} />
          </ShelfItem>
        ))}
      </ShelfRow>
    </MusicSection>
  );
}

export interface PlaylistRowProps {
  title: string;
  /** Search term for JioSaavn playlists (biased by the user's language/genre on the backend). */
  query: string;
  onPlay?: (playlist: Playlist) => void;
}

/**
 * A row of editorial playlists for a search term, e.g. "Party". Asked for only when it is about a screen away:
 * Home has nine of these, and asking for all of them at once held up the rows people see first.
 */
export function PlaylistRow({ title, query, onPlay }: PlaylistRowProps) {
  const ref = React.useRef<HTMLDivElement>(null);
  const [isNear, setIsNear] = React.useState(false);
  React.useEffect(() => {
    const row = ref.current;
    if (!row) return;
    const observer = new IntersectionObserver(
      (entries) => {
        if (!entries.some((entry) => entry.isIntersecting)) return;
        setIsNear(true);
        observer.disconnect();
      },
      { root: row.closest('main'), rootMargin: '800px 0px' } // <main> scrolls, not the window
    );
    observer.observe(row);
    return () => observer.disconnect();
  }, []);

  return (
    <div ref={ref} className="empty:hidden">
      <PlaylistShelf title={title} result={useMood(query, isNear)} isWaiting={!isNear} onPlay={onPlay} />
    </div>
  );
}
