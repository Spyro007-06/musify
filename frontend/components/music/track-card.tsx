'use client';

import * as React from 'react';
import { Play, Pause, ListEnd } from 'lucide-react';
import { Track } from '@/types/track';
import { cn } from '@/lib/utils/cn';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { usePlayerStore } from '@/stores/player-store';
import { queueTrack } from '@/lib/player/queue-track';

export interface TrackCardProps {
  track: Track;
  onPlay?: (track: Track) => void;
  className?: string;
}

export function TrackCard({ track, onPlay, className }: TrackCardProps) {
  // Not the whole currentTrack: every row on the page would redraw at each song change.
  const isCurrentTrack = usePlayerStore((s) => s.currentTrack?.id === track.id);
  const isTrackPlaying = usePlayerStore((s) => s.isPlaying && s.currentTrack?.id === track.id);
  const togglePlay = usePlayerStore((s) => s.togglePlay);
  const playTrack = usePlayerStore((s) => s.playTrack);

  const artwork = track.artwork;
  const artistNames = track.artists?.map((a) => a.name).join(', ') || 'Unknown Artist';

  const handleClick = () => {
    if (isCurrentTrack) {
      togglePlay();
    } else if (onPlay) {
      onPlay(track);
    } else {
      playTrack(track);
    }
  };

  const handlePlayClick = (e: React.MouseEvent) => {
    e.stopPropagation();
    handleClick();
  };

  return (
    <div
      data-plays
      onClick={handleClick}
      className={cn(
        'group relative flex flex-col rounded-xl bg-neutral-900/40 p-3 border select-none',
        'cursor-pointer transition-all duration-300',
        isCurrentTrack
          ? 'border-brand-500/30 bg-neutral-850 shadow-lg shadow-black/40'
          : 'border-white/5 hover:border-white/10 hover:bg-neutral-850 hover:shadow-xl hover:shadow-black/40',
        className
      )}
    >
      {/* Artwork container */}
      <div className="relative aspect-square w-full overflow-hidden rounded-lg bg-neutral-800 shadow-md">
        <ImageWithFallback
          src={artwork}
          alt={track.title}
          fill
          sizes="(max-width: 640px) 50vw, (max-width: 1024px) 33vw, 20vw"
          className="object-cover transition-transform duration-500 group-hover:scale-105"
        />

        {/* Gradient shadow overlay */}
        <div
          className={cn(
            'absolute inset-0 bg-gradient-to-t from-black/60 via-transparent to-transparent transition-opacity duration-300',
            isCurrentTrack ? 'opacity-100' : 'opacity-0 group-hover:opacity-100'
          )}
        />

        {/* Add to queue — hover-revealed on desktop, always shown on touch screens (no hover there) */}
        <button
          type="button"
          onClick={(e) => {
            e.stopPropagation();
            queueTrack(track);
          }}
          aria-label={`Add ${track.title} to queue`}
          title="Add to queue"
          className={cn(
            'absolute right-2 top-2 z-10 flex h-8 w-8 items-center justify-center rounded-full',
            'bg-black/60 text-white backdrop-blur-sm hover:bg-black/80 hover:scale-105 active:scale-95 transition-all',
            'opacity-0 group-hover:opacity-100 [@media(hover:none)]:opacity-100'
          )}
        >
          <ListEnd className="h-4 w-4" />
        </button>

        {/* Floating Play/Pause Button */}
        <button
          type="button"
          onClick={handlePlayClick}
          aria-label={isTrackPlaying ? `Pause ${track.title}` : `Play ${track.title}`}
          className={cn(
            'absolute bottom-2.5 right-2.5 flex h-11 w-11 items-center justify-center rounded-full',
            'bg-brand-500 text-black shadow-lg shadow-brand-950/60',
            'hover:scale-105 active:scale-95 transition-all duration-300 z-10',
            isCurrentTrack
              ? 'opacity-100 translate-y-0'
              : 'opacity-0 translate-y-2 group-hover:opacity-100 group-hover:translate-y-0 group-focus-within:opacity-100 group-focus-within:translate-y-0 [@media(hover:none)]:opacity-100 [@media(hover:none)]:translate-y-0'
          )}
        >
          {isTrackPlaying ? (
            <Pause className="h-5 w-5 fill-current" />
          ) : (
            <Play className="h-5 w-5 fill-current ml-0.5" />
          )}
        </button>
      </div>

      {/* Track info */}
      <div className="mt-3 min-w-0">
        <div className="flex items-center gap-1.5">
          <h4
            className={cn(
              'truncate text-sm font-semibold transition-colors',
              isCurrentTrack
                ? 'text-brand-400'
                : 'text-white group-hover:text-brand-400'
            )}
          >
            {track.title}
          </h4>
          {track.isExplicit && (
            <span className="shrink-0 rounded bg-neutral-700/80 px-1 py-0.5 text-[9px] font-bold text-neutral-300">
              E
            </span>
          )}
        </div>
        <p className="mt-0.5 truncate text-xs text-neutral-400 group-hover:text-neutral-300 transition-colors">
          {artistNames}
        </p>
      </div>
    </div>
  );
}
