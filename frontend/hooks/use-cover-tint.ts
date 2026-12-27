'use client';

import * as React from 'react';
import imageLoader, { isUsableImage } from '@/lib/image-loader';

type Tint = React.CSSProperties;
// Nothing set: the colours in globals.css, which are Musify's own.
const PLAIN: Tint = {};
const known = new Map<string, Tint>();

/** Hue (degrees), saturation (0 to 1) and the strength of the colour (0 is grey). */
function hueOf(r: number, g: number, b: number) {
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const chroma = max - min;
  if (chroma === 0) return { hue: 0, saturation: 0, chroma };
  const part = max === r ? (g - b) / chroma : max === g ? (b - r) / chroma + 2 : (r - g) / chroma + 4;
  return { hue: (part * 60 + 360) % 360, saturation: chroma / (1 - Math.abs(max + min - 1)), chroma };
}

/**
 * The colours around a cover, from the one in it that catches the eye. The same rules as the app's
 * (mobile/lib/tint.dart): only the hue is the cover's, so words are readable on every tint.
 */
function tintOf(pixels: Uint8ClampedArray): Tint {
  // Twelve kinds of colour. The strongest wins, and strong pixels count for more.
  const sums = Array.from({ length: 12 }, () => [0, 0, 0, 0]);
  for (let i = 0; i < pixels.length; i += 4) {
    const rgb = [pixels[i] / 255, pixels[i + 1] / 255, pixels[i + 2] / 255];
    const { hue, chroma } = hueOf(rgb[0], rgb[1], rgb[2]);
    const sum = sums[Math.round(hue / 30) % 12];
    [1, ...rgb].forEach((part, j) => (sum[j] += part * chroma * chroma));
  }
  const [weight, r, g, b] = sums.reduce((best, sum) => (sum[0] > best[0] ? sum : best));
  // Black and white.
  if (weight < (pixels.length / 4) * 0.003) return PLAIN;
  const { hue, saturation } = hueOf(r / weight, g / weight, b / weight);
  const at = (least: number, most: number, light: number) =>
    `hsl(${hue.toFixed()} ${(Math.min(most, Math.max(least, saturation)) * 100).toFixed()}% ${light}%)`;
  return {
    '--tint-back': at(0.35, 0.55, 16),
    '--tint-deep': at(0.35, 0.5, 6),
    '--tint-accent': at(0.65, 0.9, 75),
  } as Tint;
}

async function read(artwork: string): Promise<Tint> {
  // JioSaavn lacks some covers in the small size.
  for (const src of [imageLoader({ src: artwork, width: 128 }), artwork]) {
    try {
      const image = new Image();
      image.crossOrigin = 'anonymous';
      image.src = src;
      await image.decode();
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 32;
      const context = canvas.getContext('2d')!;
      context.drawImage(image, 0, 0, 32, 32);
      return tintOf(context.getImageData(0, 0, 32, 32).data);
    } catch {
      // The next one, or Musify's own colours.
    }
  }
  return PLAIN;
}

/** Give it as `style` to an element with the class `tinted`; inside, use the colours `tint-back`, `-deep` and `-accent`. */
export function useCoverTint(artwork?: string | null): Tint {
  const [tint, setTint] = React.useState<Tint>(() => known.get(artwork ?? '') ?? PLAIN);

  React.useEffect(() => {
    if (!isUsableImage(artwork)) return setTint(PLAIN);
    const before = known.get(artwork);
    if (before) return setTint(before);
    let current = true;
    void read(artwork).then((found) => {
      // Not kept when plain: without a connection the cover may still come.
      if (found !== PLAIN) known.set(artwork, found);
      if (current) setTint(found);
    });
    return () => {
      current = false;
    };
  }, [artwork]);

  return tint;
}
