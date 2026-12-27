'use client';

import * as React from 'react';
import { Play, Pause, SkipBack, SkipForward, Shuffle, Repeat, Repeat1, Loader2 } from 'lucide-react';
import { usePlayerStore } from '@/stores/player-store';
import { cn } from '@/lib/utils/cn';

export interface PlayerControlsProps {
  size?: 'sm' | 'md' | 'lg';
  className?: string;
}

export function PlayerControls({ size = 'md', className }: PlayerControlsProps) {
  const isPlaying = usePlayerStore((s) => s.isPlaying);
  const isLoading = usePlayerStore((s) => s.isLoading);
  const shuffle = usePlayerStore((s) => s.shuffle);
  const repeat = usePlayerStore((s) => s.repeat);
  const currentTrack = usePlayerStore((s) => s.currentTrack);
  const queue = usePlayerStore((s) => s.queue);

  const togglePlay = usePlayerStore((s) => s.togglePlay);
  const nextTrack = usePlayerStore((s) => s.nextTrack);
  const previousTrack = usePlayerStore((s) => s.previousTrack);
  const toggleShuffle = usePlayerStore((s) => s.toggleShuffle);
  const cycleRepeat = usePlayerStore((s) => s.cycleRepeat);

  const hasTrack = !!currentTrack || queue.length > 0;

  // Sizes setup
  const playBtnSizes = {
    sm: 'h-8 w-8',
    md: 'h-9 w-9',
    lg: 'h-[72px] w-[72px] short:h-14 short:w-14',
  };

  const playIconSizes = {
    sm: 'h-4 w-4',
    md: 'h-4 w-4',
    lg: 'h-8 w-8 short:h-6 short:w-6',
  };

  const skipIconSizes = {
    sm: 'h-4 w-4',
    md: 'h-5 w-5',
    lg: 'h-8 w-8',
  };

  const secondaryIconSizes = {
    sm: 'h-3.5 w-3.5',
    md: 'h-4 w-4',
    lg: 'h-5 w-5',
  };

  return (
    <div className={cn('flex items-center select-none', size === 'lg' ? 'w-full justify-between' : 'gap-2 sm:gap-4', className)}>
      {/* Shuffle Button */}
      <button
        type="button"
        onClick={toggleShuffle}
        aria-label={shuffle ? 'Disable shuffle' : 'Enable shuffle'}
        className={cn(
          'flex min-h-[44px] min-w-[44px] md:min-h-[36px] md:min-w-[36px] items-center justify-center rounded-full p-1.5 transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500',
          shuffle
            ? 'text-tint-accent hover:brightness-110'
            : 'text-white/75 hover:text-white'
        )}
      >
        <Shuffle className={secondaryIconSizes[size]} />
      </button>

      {/* Previous Track Button */}
      <button
        type="button"
        onClick={() => previousTrack()}
        disabled={!hasTrack}
        aria-label="Previous track"
        className="flex min-h-[44px] min-w-[44px] md:min-h-[36px] md:min-w-[36px] items-center justify-center rounded-full p-1.5 text-white hover:text-tint-accent disabled:opacity-40 disabled:hover:text-white transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
      >
        <SkipBack className={cn('fill-current', skipIconSizes[size])} />
      </button>

      {/* Primary Play / Pause / Spinner Button */}
      <button
        type="button"
        onClick={togglePlay}
        disabled={!hasTrack && !isLoading}
        aria-label={isPlaying ? 'Pause' : 'Play'}
        className={cn(
          'flex shrink-0 items-center justify-center bg-tint-accent text-black shadow-lg shadow-black/30',
          // A circle at rest, squarer while the music plays.
          isPlaying ? 'rounded-[34%]' : 'rounded-[50%]',
          'hover:scale-105 active:scale-95 transition-all duration-200',
          'disabled:opacity-50 disabled:hover:scale-100 disabled:cursor-not-allowed',
          'focus:outline-none focus-visible:ring-2 focus-visible:ring-brand-500 focus-visible:ring-offset-2 focus-visible:ring-offset-black',
          playBtnSizes[size]
        )}
      >
        {isLoading ? (
          <Loader2 className={cn('animate-spin text-black', playIconSizes[size])} />
        ) : isPlaying ? (
          <Pause className={cn('fill-current', playIconSizes[size])} />
        ) : (
          <Play className={cn('fill-current translate-x-[6%]', playIconSizes[size])} />
        )}
      </button>

      {/* Next Track Button */}
      <button
        type="button"
        onClick={() => nextTrack()}
        disabled={!hasTrack}
        aria-label="Next track"
        className="flex min-h-[44px] min-w-[44px] md:min-h-[36px] md:min-w-[36px] items-center justify-center rounded-full p-1.5 text-white hover:text-tint-accent disabled:opacity-40 disabled:hover:text-white transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500"
      >
        <SkipForward className={cn('fill-current', skipIconSizes[size])} />
      </button>

      {/* Repeat Button */}
      <button
        type="button"
        onClick={cycleRepeat}
        aria-label={`Repeat mode: ${repeat}`}
        className={cn(
          'flex min-h-[44px] min-w-[44px] md:min-h-[36px] md:min-w-[36px] items-center justify-center rounded-full p-1.5 transition-colors focus:outline-none focus-visible:ring-1 focus-visible:ring-brand-500 relative',
          repeat !== 'off'
            ? 'text-tint-accent hover:brightness-110'
            : 'text-white/75 hover:text-white'
        )}
      >
        {repeat === 'one' ? (
          <Repeat1 className={secondaryIconSizes[size]} />
        ) : (
          <Repeat className={secondaryIconSizes[size]} />
        )}
        {repeat === 'all' && (
          <span className="absolute -bottom-0.5 h-1 w-1 rounded-full bg-tint-accent" />
        )}
      </button>
    </div>
  );
}
