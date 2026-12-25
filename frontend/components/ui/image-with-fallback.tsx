'use client';

import * as React from 'react';
import Image, { ImageProps } from 'next/image';
import { Music2 } from 'lucide-react';
import { isUsableImage } from '@/lib/image-loader';
import { cn } from '@/lib/utils/cn';

export interface ImageWithFallbackProps extends Omit<ImageProps, 'src'> {
  src?: string | null;
  fallbackIcon?: React.ReactNode;
  fallbackClassName?: string;
}

export function ImageWithFallback({
  src,
  alt,
  fallbackIcon,
  fallbackClassName,
  className,
  ...props
}: ImageWithFallbackProps) {
  // 1: the size asked for failed (JioSaavn lacks some), so the original is tried. 2: that failed too.
  const [failures, setFailures] = React.useState(0);
  const error = failures >= 2;

  // Start over if src changes
  React.useEffect(() => {
    setFailures(0);
  }, [src]);

  // A load that failed while the tab was in the background (mobile browsers
  // suspend network there) gets another try when the user comes back.
  React.useEffect(() => {
    if (!error) return;
    const retry = () => document.visibilityState === 'visible' && setFailures(0);
    document.addEventListener('visibilitychange', retry);
    return () => document.removeEventListener('visibilitychange', retry);
  }, [error]);

  if (!isUsableImage(src) || error) {
    return (
      <div
        className={cn(
          'flex h-full w-full items-center justify-center bg-neutral-800 text-neutral-500',
          fallbackClassName,
          className
        )}
        aria-label={alt}
      >
        {fallbackIcon || <Music2 className="h-1/3 w-1/3 stroke-[1.5] text-neutral-600" />}
      </div>
    );
  }

  return (
    <Image
      key={failures}
      src={src}
      unoptimized={failures > 0}
      alt={alt}
      className={className}
      onError={() => setFailures((n) => n + 1)}
      {...props}
    />
  );
}
