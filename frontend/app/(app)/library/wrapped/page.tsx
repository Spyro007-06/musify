'use client';

import * as React from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { ChevronLeft, ChevronRight, Loader2, Share2, X } from 'lucide-react';
import { useYearInReview } from '@/hooks/use-user';
import { useAuthStore } from '@/stores/auth-store';
import { toast } from '@/stores/toast-store';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { shareCard } from '@/lib/utils/share-card';
import { YearInReview } from '@/types/user';

/** Fewer finished songs than this and there's no year to review yet. */
const MIN_PLAYS = 5;

const thisYear = () => new Date().getFullYear();
const n = (v: number) => v.toLocaleString();
const times = (v: number) => (v === 1 ? 'once' : `${n(v)} times`);
const capitalize = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
const monthName = (month: string, style: 'long' | 'short' = 'long') => {
  const [y, m] = month.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, 1)).toLocaleString(undefined, { month: style, timeZone: 'UTC' });
};
const dayLabel = (day: string) =>
  new Date(`${day}T00:00:00Z`).toLocaleString(undefined, { day: 'numeric', month: 'long', timeZone: 'UTC' });
const artistsLine = (track: YearInReview['topTracks'][number]['track']) =>
  track.artists?.map((a) => a.name).join(', ') || 'Unknown Artist';

const PARTS = { morning: 'mornings', afternoon: 'afternoons', evening: 'evenings', night: 'late at night' } as const;
const PART_HOURS = { morning: '5 am–noon', afternoon: 'noon–5 pm', evening: '5–9 pm', night: '9 pm–5 am' } as const;

type CardItem = { title: string; subtitle: string; image: string | null; round?: boolean };
/** What a slide shows, and the same words for its share card. */
interface Slide {
  id: string;
  eyebrow: string;
  value: string;
  label: string;
  caption?: string;
  items?: CardItem[];
  extra?: React.ReactNode;
}

function buildSlides(s: YearInReview, year: number): Slide[] {
  const slides: Slide[] = [];
  const partial = s.firstListen && s.firstListen > `${year}-01-01`;
  const ongoing = year === thisYear();

  slides.push({
    id: 'intro',
    eyebrow: 'Your year in music',
    value: String(year),
    label: ongoing ? 'So far' : 'Wrapped',
    caption: partial
      ? `Counted from ${dayLabel(s.firstListen!)}, when your listening history on Musify starts${ongoing ? ', up to today' : ''}.`
      : ongoing
        ? 'Counted up to today. Only songs you finished count as plays.'
        : 'Only songs you finished count as plays.',
  });

  slides.push({
    id: 'minutes',
    eyebrow: 'You listened for',
    value: n(s.minutesListened),
    label: s.minutesListened === 1 ? 'minute' : 'minutes',
    caption: `${n(s.plays)} songs finished, ${n(s.uniqueTracks)} of them different.${
      s.minutesListened >= 120 ? ` That's about ${n(Math.round(s.minutesListened / 60))} hours.` : ''
    }`,
  });

  const [first, ...rest] = s.topTracks;
  if (first) {
    slides.push({
      id: 'top-song',
      eyebrow: 'Your top song',
      value: first.track.title,
      label: artistsLine(first.track),
      caption: `You played it ${times(first.plays)}.`,
      items: rest.map(({ track, plays }) => ({ title: track.title, subtitle: `${artistsLine(track)} · ${times(plays)}`, image: track.artwork ?? null })),
      extra: (
        <div className="relative mx-auto aspect-square w-40 overflow-hidden rounded-2xl bg-neutral-900 shadow-2xl sm:w-48">
          <ImageWithFallback src={first.track.artwork} alt="" fill sizes="192px" className="object-cover" />
        </div>
      ),
    });
  }

  if (s.topArtists.length > 0) {
    const [top] = s.topArtists;
    slides.push({
      id: 'top-artists',
      eyebrow: 'Your top artist',
      value: top.name,
      label: `${n(top.plays)} plays`,
      items: s.topArtists.slice(1).map((a) => ({ title: a.name, subtitle: `${n(a.plays)} plays`, image: a.image, round: true })),
      extra: (
        <div className="relative mx-auto aspect-square w-40 overflow-hidden rounded-full bg-neutral-900 shadow-2xl sm:w-48">
          <ImageWithFallback src={top.image} alt="" fill sizes="192px" className="object-cover" />
        </div>
      ),
    });
  }

  if (s.topLanguages.length > 0) {
    const [top] = s.topLanguages;
    slides.push({
      id: 'language',
      eyebrow: 'You listened mostly in',
      value: capitalize(top.name),
      label: `${Math.round((top.plays / s.plays) * 100)}% of your songs`,
      items: s.topLanguages.slice(1).map((l) => ({ title: capitalize(l.name), subtitle: `${n(l.plays)} plays`, image: null })),
    });
  }

  if (s.peakMonth) {
    const peak = s.months.find((m) => m.month === s.peakMonth)!;
    const max = Math.max(...s.months.map((m) => m.minutes));
    slides.push({
      id: 'peak-month',
      eyebrow: 'Your biggest month',
      value: monthName(peak.month),
      label: `${n(peak.minutes)} minutes`,
      caption: `${n(peak.plays)} songs finished that month.`,
      extra: (
        <ol className="flex h-24 items-end gap-1" aria-label="Minutes by month">
          {s.months.map((m) => (
            <li key={m.month} className="flex flex-1 flex-col items-center gap-1" title={`${monthName(m.month)}: ${n(m.minutes)} minutes`}>
              <span
                className={m.month === s.peakMonth ? 'w-full rounded-t bg-brand-400' : 'w-full rounded-t bg-neutral-700'}
                style={{ height: `${Math.max(2, (m.minutes / max) * 80)}px` }}
              />
              <span className="text-[10px] text-neutral-400" aria-hidden>
                {monthName(m.month, 'short').charAt(0)}
              </span>
            </li>
          ))}
        </ol>
      ),
    });
  }

  if (s.longestStreak) {
    const parts = Object.entries(s.timeOfDay) as [keyof typeof PARTS, number][];
    const [part, count] = parts.reduce((best, p) => (p[1] > best[1] ? p : best));
    const { days, start, end } = s.longestStreak;
    slides.push({
      id: 'habits',
      eyebrow: 'Your longest streak',
      value: n(days),
      label: days === 1 ? 'day' : 'days in a row',
      caption: `${days === 1 ? `On ${dayLabel(start)}` : `From ${dayLabel(start)} to ${dayLabel(end)}`}. You listened most ${PARTS[part]} (${PART_HOURS[part]}): ${n(count)} of ${n(s.plays)} songs.`,
    });
  }

  slides.push(
    s.newArtists === null
      ? {
          id: 'artists',
          eyebrow: 'You listened to',
          value: n(s.uniqueArtists),
          label: s.uniqueArtists === 1 ? 'artist' : 'different artists',
          caption: `Your history on Musify starts in ${year}, so there's no earlier year to tell which were new to you.`,
        }
      : {
          id: 'artists',
          eyebrow: 'You discovered',
          value: n(s.newArtists),
          label: s.newArtists === 1 ? 'new artist' : 'new artists',
          caption: `Of the ${n(s.uniqueArtists)} artists you heard, these were never in your history before ${year}.`,
        }
  );

  slides.push({
    id: 'summary',
    eyebrow: `Your ${year}`,
    value: `${n(s.minutesListened)} min`,
    label: `${n(s.plays)} songs · ${n(s.uniqueArtists)} artists`,
    items: [
      first && { title: first.track.title, subtitle: 'Top song', image: first.track.artwork ?? null },
      s.topArtists[0] && { title: s.topArtists[0].name, subtitle: 'Top artist', image: s.topArtists[0].image, round: true },
      s.topLanguages[0] && { title: capitalize(s.topLanguages[0].name), subtitle: 'Top language', image: null },
      s.peakMonth && { title: monthName(s.peakMonth), subtitle: 'Biggest month', image: null },
    ].filter((i): i is CardItem => !!i),
  });

  return slides;
}

export default function WrappedPage({ searchParams }: { searchParams: Promise<{ year?: string }> }) {
  const requested = Number(React.use(searchParams).year);
  const year = Number.isInteger(requested) && requested >= 2000 && requested <= thisYear() ? requested : thisYear();
  const { data: stats, isLoading, isError, refetch } = useYearInReview(year);
  const router = useRouter();
  const close = React.useCallback(() => router.push('/library/stats'), [router]);

  const slides = React.useMemo(() => (stats && stats.plays >= MIN_PLAYS ? buildSlides(stats, year) : null), [stats, year]);
  const [index, setIndex] = React.useState(0);
  const count = slides?.length ?? 0;
  const go = React.useCallback((by: number) => setIndex((i) => Math.min(Math.max(i + by, 0), Math.max(count - 1, 0))), [count]);

  const rootRef = React.useRef<HTMLDivElement>(null);
  React.useEffect(() => rootRef.current?.focus(), []);

  const onKeyDown = (e: React.KeyboardEvent) => {
    // Keys on the buttons inside keep their own meaning (Enter/Space press them).
    const onControl = (e.target as HTMLElement).closest('button, a');
    if (e.key === 'Escape') close();
    else if (e.key === 'ArrowRight' || (!onControl && (e.key === ' ' || e.key === 'Enter'))) go(1);
    else if (e.key === 'ArrowLeft') go(-1);
    else if (e.key === 'Home') setIndex(0);
    else if (e.key === 'End') setIndex(count - 1);
    else return;
    e.preventDefault();
  };

  // Story-style taps: the left third goes back, the rest forward.
  const onTap = (e: React.MouseEvent<HTMLDivElement>) => {
    if ((e.target as HTMLElement).closest('button, a')) return;
    const { left, width } = e.currentTarget.getBoundingClientRect();
    go(e.clientX - left < width / 3 ? -1 : 1);
  };

  const slide = slides?.[index];

  return (
    <div
      ref={rootRef}
      tabIndex={-1}
      onKeyDown={onKeyDown}
      role="region"
      aria-roledescription="carousel"
      aria-label={`Your ${year} Wrapped`}
      className="fixed inset-0 z-[55] flex flex-col bg-gradient-to-b from-brand-950 via-canvas to-black px-5 pb-[calc(1.25rem+env(safe-area-inset-bottom,0px))] pt-[calc(1rem+env(safe-area-inset-top,0px))] text-neutral-50 outline-none"
    >
      <div className="mx-auto flex w-full max-w-md items-center gap-3">
        <div className="flex flex-1 gap-1" aria-hidden>
          {slides?.map((s, i) => (
            <span key={s.id} className={`h-1 flex-1 rounded-full ${i <= index ? 'bg-brand-400' : 'bg-white/20'}`} />
          ))}
        </div>
        <button
          type="button"
          onClick={close}
          aria-label="Close Wrapped"
          className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full text-neutral-300 hover:bg-white/10 hover:text-white"
        >
          <X className="h-5 w-5" />
        </button>
      </div>

      <div className="mx-auto flex w-full max-w-md flex-1 select-none flex-col justify-center overflow-y-auto py-6" onClick={slides ? onTap : undefined}>
        {isLoading ? (
          <div className="flex flex-col items-center gap-3 text-neutral-400" role="status">
            <Loader2 className="h-6 w-6 animate-spin" />
            <span className="text-sm">Counting your {year}…</span>
          </div>
        ) : isError || !stats ? (
          <Message title="Couldn't load your Wrapped" body="Something went wrong. Please try again.">
            <button type="button" onClick={() => refetch()} className="rounded-full bg-brand-400 px-5 py-2.5 text-sm font-semibold text-canvas hover:bg-brand-300">
              Try again
            </button>
          </Message>
        ) : !slide ? (
          <Message
            title={`Not enough listening in ${year} yet`}
            body={`You've finished ${stats.plays === 1 ? 'one song' : `${n(stats.plays)} songs`} in ${year}${
              stats.skips ? ` (skips don't count)` : ''
            }. Wrapped needs at least ${MIN_PLAYS} to have something true to say.`}
          >
            <Link href="/discover" className="rounded-full bg-brand-400 px-5 py-2.5 text-sm font-semibold text-canvas hover:bg-brand-300">
              Discover music
            </Link>
          </Message>
        ) : (
          <SlideView key={slide.id} slide={slide} position={`${index + 1} of ${count}`} />
        )}
      </div>

      {/* Outside the slide, which remounts each time, so screen readers hear every change. */}
      <p className="sr-only" aria-live="polite">
        {slide ? `Slide ${index + 1} of ${count}. ${slide.eyebrow}: ${slide.value}, ${slide.label}.` : ''}
      </p>

      {slides && (
        <div className="mx-auto flex w-full max-w-md items-center justify-between">
          <button
            type="button"
            onClick={() => go(-1)}
            disabled={index === 0}
            aria-label="Previous slide"
            className="flex h-11 w-11 items-center justify-center rounded-full border border-white/10 bg-white/5 hover:bg-white/10 disabled:opacity-30"
          >
            <ChevronLeft className="h-5 w-5" />
          </button>
          {slide && <ShareSlideButton slide={slide} year={year} />}
          {index < count - 1 ? (
            <button
              type="button"
              onClick={() => go(1)}
              aria-label="Next slide"
              className="flex h-11 w-11 items-center justify-center rounded-full border border-white/10 bg-white/5 hover:bg-white/10"
            >
              <ChevronRight className="h-5 w-5" />
            </button>
          ) : (
            <button type="button" onClick={close} className="h-11 rounded-full bg-brand-400 px-5 text-sm font-semibold text-canvas hover:bg-brand-300">
              Done
            </button>
          )}
        </div>
      )}
    </div>
  );
}

function SlideView({ slide, position }: { slide: Slide; position: string }) {
  return (
    <section aria-roledescription="slide" aria-label={position} className="space-y-5 motion-safe:animate-[wrapped-in_400ms_ease-out]">
      {slide.extra}
      <div className="space-y-2">
        <p className="text-sm font-semibold uppercase tracking-[0.2em] text-brand-400">{slide.eyebrow}</p>
        <h1 className="break-words font-display text-5xl font-bold leading-tight tracking-tight sm:text-6xl">{slide.value}</h1>
        <p className="text-xl text-neutral-200">{slide.label}</p>
        {slide.caption && <p className="text-sm leading-relaxed text-neutral-400">{slide.caption}</p>}
      </div>
      {slide.items && slide.items.length > 0 && (
        <ul className="space-y-2">
          {slide.items.map((item, i) => (
            <li key={i} className="flex items-center gap-3">
              {item.image ? (
                <div className={`relative h-12 w-12 shrink-0 overflow-hidden bg-neutral-900 ${item.round ? 'rounded-full' : 'rounded-md'}`}>
                  <ImageWithFallback src={item.image} alt="" fill sizes="48px" className="object-cover" />
                </div>
              ) : (
                <span className="w-6 shrink-0 text-center text-sm font-bold tabular-nums text-neutral-500">{slide.id === 'summary' ? '' : i + 2}</span>
              )}
              <div className="min-w-0">
                <p className="truncate text-sm font-semibold">{item.title}</p>
                <p className="truncate text-xs text-neutral-400">{item.subtitle}</p>
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Message({ title, body, children }: { title: string; body: string; children: React.ReactNode }) {
  return (
    <div className="flex flex-col items-center gap-4 text-center">
      <h1 className="font-display text-2xl font-bold">{title}</h1>
      <p className="max-w-sm text-sm text-neutral-400">{body}</p>
      {children}
    </div>
  );
}

function ShareSlideButton({ slide, year }: { slide: Slide; year: number }) {
  const name = useAuthStore((s) => s.user?.displayName || s.user?.username || '');
  const [busy, setBusy] = React.useState(false);

  const share = async () => {
    setBusy(true);
    try {
      const { eyebrow, value, label, caption, items } = slide;
      await shareCard(
        { kind: 'slide', year, name, eyebrow, value, label, caption, items },
        `musify-${year}-${slide.id}.png`,
        `My ${year} on Musify`
      );
    } catch (err) {
      // Closing the share sheet isn't an error.
      if ((err as Error)?.name !== 'AbortError') toast.error("Couldn't make your card. Try again.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <button
      type="button"
      onClick={share}
      disabled={busy}
      className="inline-flex h-11 items-center gap-2 rounded-full border border-brand-500/30 bg-brand-500/10 px-5 text-sm font-semibold text-brand-300 hover:bg-brand-500/20 disabled:opacity-60"
    >
      {busy ? <Loader2 className="h-4 w-4 animate-spin" /> : <Share2 className="h-4 w-4" />}
      <span>{busy ? 'Making card…' : 'Share'}</span>
    </button>
  );
}
