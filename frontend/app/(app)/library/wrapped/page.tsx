'use client';

import * as React from 'react';
import Link from 'next/link';
import { ChevronLeft, ChevronRight, Loader2, Pause, Play, Share2, Sparkles, Volume2, VolumeX, X } from 'lucide-react';
import { useYearInReview } from '@/hooks/use-user';
import { useAuthStore } from '@/stores/auth-store';
import { useGoBack } from '@/hooks/use-go-back';
import { usePlayerStore } from '@/stores/player-store';
import { toast } from '@/stores/toast-store';
import { ImageWithFallback } from '@/components/ui/image-with-fallback';
import { shareCard } from '@/lib/utils/share-card';
import { persona } from '@/lib/wrapped/persona';
import { YearInReview } from '@/types/user';

/** Fewer finished songs than this and there's no year to review yet. */
const MIN_PLAYS = 5;
/** How long a slide stays before the story moves on by itself. */
const SLIDE_MS = 8000;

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
/** Staggered rise-in for the i-th item of a slide. */
const rise = (i: number) => ({ animationDelay: `${250 + i * 110}ms` });
const RISE = 'motion-safe:animate-[wrapped-in_500ms_ease-out_both]';

const PARTS = { morning: 'mornings', afternoon: 'afternoons', evening: 'evenings', night: 'late at night' } as const;
const PART_LABEL = { morning: 'Morning', afternoon: 'Afternoon', evening: 'Evening', night: 'Night' } as const;
const PART_HOURS = { morning: '5 am–noon', afternoon: 'noon–5 pm', evening: '5–9 pm', night: '9 pm–5 am' } as const;

/** Each slide's light: the ambient glow fades to this colour (r, g, b). */
const GLOW: Record<string, string> = {
  intro: '52 211 153', minutes: '56 189 248', 'top-song': '251 191 36', 'top-artists': '244 63 94',
  language: '167 139 250', 'peak-month': '52 211 153', habits: '99 102 241', artists: '56 189 248',
  persona: '232 121 249', summary: '52 211 153',
};

type CardItem = { title: string; subtitle: string; image: string | null; round?: boolean };
/** What a slide shows, and the same words for its share card. */
interface Slide {
  id: string;
  eyebrow: string;
  value: string;
  /** When set, the value counts up to this number on screen. */
  count?: number;
  label: string;
  caption?: string;
  items?: CardItem[];
  extra?: React.ReactNode;
}

function buildSlides(s: YearInReview, year: number): Slide[] {
  const slides: Slide[] = [];
  const partial = s.firstListen && s.firstListen > `${year}-01-01`;
  const ongoing = year === thisYear();
  const [first, ...rest] = s.topTracks;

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
    extra: <CoverFan covers={s.topTracks.map((t) => t.track.artwork ?? null)} />,
  });

  const replays = first?.track.duration ? Math.floor((s.minutesListened * 60) / first.track.duration) : 0;
  slides.push({
    id: 'minutes',
    eyebrow: 'You listened for',
    value: n(s.minutesListened),
    count: s.minutesListened,
    label: s.minutesListened === 1 ? 'minute' : 'minutes',
    caption: [
      `${n(s.plays)} songs finished, ${n(s.uniqueTracks)} of them different.`,
      s.minutesListened >= 120 && `That's about ${n(Math.round(s.minutesListened / 60))} hours.`,
      replays >= 2 && `Enough to play “${first!.track.title}” ${n(replays)} times back to back.`,
    ]
      .filter(Boolean)
      .join(' '),
  });

  if (first) {
    slides.push({
      id: 'top-song',
      eyebrow: 'Your top song',
      value: first.track.title,
      label: artistsLine(first.track),
      caption: `You played it ${times(first.plays)}.`,
      items: rest.map(({ track, plays }) => ({ title: track.title, subtitle: `${artistsLine(track)} · ${times(plays)}`, image: track.artwork ?? null })),
      extra: <Record src={first.track.artwork ?? null} />,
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
        <div className="relative mx-auto h-40 w-40 sm:h-48 sm:w-48">
          <span className="absolute -inset-3 rounded-full border border-white/15 motion-safe:animate-[wrapped-pulse_2.4s_ease-out_infinite]" aria-hidden />
          <div className="relative h-full w-full overflow-hidden rounded-full bg-neutral-900 shadow-2xl ring-4 ring-white/10">
            <ImageWithFallback src={top.image} alt="" fill sizes="192px" className="object-cover" />
          </div>
        </div>
      ),
    });
  }

  if (s.topLanguages.length > 0) {
    const [top] = s.topLanguages;
    const share = Math.round((top.plays / s.plays) * 100);
    slides.push({
      id: 'language',
      eyebrow: 'You listened mostly in',
      value: capitalize(top.name),
      label: `${share}% of your songs`,
      extra: <Bars rows={s.topLanguages.map((l) => ({ label: capitalize(l.name), value: l.plays }))} total={s.plays} />,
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
        <ol className="flex h-32 items-end gap-1.5" aria-label="Minutes by month">
          {s.months.map((m, i) => (
            <li key={m.month} className="flex h-full flex-1 flex-col items-center justify-end gap-1" title={`${monthName(m.month)}: ${n(m.minutes)} minutes`}>
              <span
                className={`w-full origin-bottom rounded-t motion-safe:animate-[wrapped-grow_700ms_cubic-bezier(.2,.8,.2,1)_both] ${
                  m.month === s.peakMonth ? 'bg-brand-400 shadow-[0_0_24px_rgba(52,211,153,.6)]' : 'bg-white/20'
                }`}
                style={{ height: `${Math.max(3, (m.minutes / max) * 100)}%`, animationDelay: `${150 + i * 60}ms` }}
              />
              <span className="text-xs text-neutral-400" aria-hidden>
                {monthName(m.month, 'short').charAt(0)}
              </span>
            </li>
          ))}
        </ol>
      ),
    });
  }

  if (s.longestStreak) {
    const { days, start, end } = s.longestStreak;
    const parts = Object.entries(s.timeOfDay) as [keyof typeof PARTS, number][];
    const [part, count] = parts.reduce((best, p) => (p[1] > best[1] ? p : best));
    slides.push({
      id: 'habits',
      eyebrow: 'Your longest streak',
      value: n(days),
      count: days,
      label: days === 1 ? 'day' : 'days in a row',
      caption: `${days === 1 ? `On ${dayLabel(start)}` : `From ${dayLabel(start)} to ${dayLabel(end)}`}. You listened most ${PARTS[part]} (${PART_HOURS[part]}): ${n(count)} of ${n(s.plays)} songs.`,
      extra: <Bars rows={parts.map(([p, v]) => ({ label: `${PART_LABEL[p]} · ${PART_HOURS[p]}`, value: v, top: p === part }))} total={s.plays} />,
    });
  }

  slides.push(
    s.newArtists === null
      ? {
          id: 'artists',
          eyebrow: 'You listened to',
          value: n(s.uniqueArtists),
          count: s.uniqueArtists,
          label: s.uniqueArtists === 1 ? 'artist' : 'different artists',
          caption: `Your history on Musify starts in ${year}, so there's no earlier year to tell which were new to you.`,
          extra: <Faces images={s.topArtists.map((a) => a.image)} />,
        }
      : {
          id: 'artists',
          eyebrow: 'You discovered',
          value: n(s.newArtists),
          count: s.newArtists,
          label: s.newArtists === 1 ? 'new artist' : 'new artists',
          caption: `Of the ${n(s.uniqueArtists)} artists you heard, these were never in your history before ${year}.`,
          extra: <Faces images={s.topArtists.map((a) => a.image)} />,
        }
  );

  const me = persona(s);
  slides.push({
    id: 'persona',
    eyebrow: 'Your listening personality',
    value: me.title,
    label: me.blurb,
    items: me.traits.map((t) => ({ title: t.title, subtitle: t.detail, image: null })),
  });

  slides.push({
    id: 'summary',
    eyebrow: `Your ${year}`,
    value: `${n(s.minutesListened)} min`,
    label: `${n(s.plays)} songs · ${n(s.uniqueArtists)} artists`,
    caption: me.title,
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
  const { data: stats, isPending, isError, refetch } = useYearInReview(year);

  const slides = React.useMemo(() => (stats && stats.plays >= MIN_PLAYS ? buildSlides(stats, year) : null), [stats, year]);
  const [index, setIndex] = React.useState(0);
  const count = slides?.length ?? 0;

  // The story: starts on "Play my Wrapped" (a tap, so the browser lets the soundtrack play),
  // then moves on by itself unless paused or the reader asked for reduced motion.
  const [started, setStarted] = React.useState(false);
  const [paused, setPaused] = React.useState(false);
  const [muted, setMuted] = React.useState(false);
  const [reducedMotion, setReducedMotion] = React.useState(false);
  React.useEffect(() => setReducedMotion(window.matchMedia('(prefers-reduced-motion: reduce)').matches), []);
  const audioRef = React.useRef<HTMLAudioElement | null>(null);
  const rootRef = React.useRef<HTMLDivElement>(null);
  React.useEffect(() => rootRef.current?.focus(), []);

  // The soundtrack is a mix of the top 5 songs, a new one every two slides; #1 plays through the top-song slide.
  const mix = React.useMemo(() => (stats?.topTracks ?? []).map((t) => t.track).filter((t) => t?.audioUrl).slice(0, 5), [stats]);
  const songIdx = mix.length ? Math.max(0, Math.floor((index - 1) / 2)) % mix.length : -1;
  const playingRef = React.useRef(-1);
  const playSong = React.useCallback(
    (i: number) => {
      const audio = audioRef.current;
      const song = mix[i];
      if (!audio || !song) return;
      playingRef.current = i;
      // From about a third in, where most songs are past the intro.
      audio.src = `${song.audioUrl}#t=${Math.round((song.duration ?? 0) * 0.3)}`;
      audio.play().catch(() => {}); // no sound is fine; the story still runs
    },
    [mix]
  );

  const start = React.useCallback(() => {
    if (started) return;
    setStarted(true);
    rootRef.current?.focus(); // "Play my Wrapped" unmounts; don't leave focus on the page behind
    if (!mix.length) return;
    usePlayerStore.getState().pause();
    const audio = new Audio();
    audio.loop = true;
    audio.volume = 0.7;
    audioRef.current = audio;
    playSong(0); // inside the tap, so browsers (iOS too) allow this element to play from now on
  }, [started, mix, playSong]);

  React.useEffect(() => {
    if (started && songIdx >= 0 && songIdx !== playingRef.current) playSong(songIdx);
  }, [started, songIdx, playSong]);

  React.useEffect(() => () => {
    audioRef.current?.pause();
    audioRef.current = null;
  }, []);
  React.useEffect(() => {
    if (audioRef.current) audioRef.current.muted = muted;
  }, [muted]);

  const close = useGoBack('/library/stats');
  const go = React.useCallback(
    (by: number) => {
      if (by > 0) start();
      setIndex((i) => Math.min(Math.max(i + by, 0), Math.max(count - 1, 0)));
    },
    [count, start]
  );

  // On window, not the root: a pressed button can unmount (Play, Next→Done) and drop focus to <body>.
  const onKeyDown = React.useCallback((e: KeyboardEvent) => {
    // Keys on the buttons inside keep their own meaning (Enter/Space press them).
    const onControl = e.target instanceof Element && e.target.closest('button, a');
    if (e.key === 'Escape') close();
    else if (e.key === 'ArrowRight' || (!onControl && (e.key === ' ' || e.key === 'Enter'))) go(1);
    else if (e.key === 'ArrowLeft') go(-1);
    else if (e.key === 'Home') setIndex(0);
    else if (e.key === 'End') setIndex(count - 1);
    else return;
    e.preventDefault();
  }, [close, go, count]);
  React.useEffect(() => {
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [onKeyDown]);

  // Story-style taps: the left third goes back, the rest forward.
  const onTap = (e: React.MouseEvent<HTMLDivElement>) => {
    if ((e.target as HTMLElement).closest('button, a')) return;
    const { left, width } = e.currentTarget.getBoundingClientRect();
    go(e.clientX - left < width / 3 ? -1 : 1);
  };

  const slide = slides?.[index];
  const autoAdvance = started && !reducedMotion && index < count - 1;
  const glow = GLOW[slide?.id ?? 'intro'];
  const backdrop = stats?.topTracks[0]?.track.artwork;

  return (
    <div
      ref={rootRef}
      tabIndex={-1}
      role="region"
      aria-roledescription="carousel"
      aria-label={`Your ${year} Wrapped`}
      className="fixed inset-0 z-[55] flex flex-col overflow-hidden bg-canvas pl-[calc(1.25rem+env(safe-area-inset-left,0px))] pr-[calc(1.25rem+env(safe-area-inset-right,0px))] pb-[calc(1.25rem+env(safe-area-inset-bottom,0px))] short:pb-[calc(0.5rem+env(safe-area-inset-bottom,0px))] short:pt-[calc(0.5rem+env(safe-area-inset-top,0px))] pt-[calc(1rem+env(safe-area-inset-top,0px))] text-neutral-50 outline-none"
    >
      {/* Ambient light: the top song's cover, blurred, under a glow that changes colour per slide. */}
      {/* overflow-hidden: the scaled cover would otherwise widen the page and let it slide sideways. */}
      <div className="pointer-events-none absolute inset-0 overflow-hidden" aria-hidden>
        {backdrop && (
          <div className="absolute inset-0 scale-125 opacity-30 blur-3xl">
            <ImageWithFallback src={backdrop} alt="" fill sizes="100vw" className="object-cover" />
          </div>
        )}
        <div
          className="absolute inset-0 transition-[background] duration-1000"
          style={{ background: `radial-gradient(120% 70% at 50% 0%, rgb(${glow} / .35), transparent 60%), linear-gradient(to bottom, transparent, rgb(0 0 0 / .85))` }}
        />
      </div>

      <div className="relative mx-auto flex w-full max-w-md items-center gap-2">
        <div className="flex flex-1 gap-1" aria-hidden>
          {slides?.map((s, i) => (
            <span key={s.id} className="relative h-1 flex-1 overflow-hidden rounded-full bg-white/20">
              {i < index || (i === index && !autoAdvance) ? (
                <span className="absolute inset-0 bg-white" />
              ) : i === index ? (
                <span
                  key={index}
                  className="absolute inset-0 origin-left bg-white"
                  style={{ animation: `wrapped-fill ${SLIDE_MS}ms linear forwards`, animationPlayState: paused ? 'paused' : 'running' }}
                  onAnimationEnd={() => go(1)}
                />
              ) : null}
            </span>
          ))}
        </div>
        {started && (
          <>
            {autoAdvance && (
              <IconButton label={paused ? 'Play slideshow' : 'Pause slideshow'} onClick={() => setPaused((p) => !p)}>
                {paused ? <Play className="h-5 w-5" /> : <Pause className="h-5 w-5" />}
              </IconButton>
            )}
            {audioRef.current && (
              <IconButton label={muted ? 'Unmute soundtrack' : 'Mute soundtrack'} onClick={() => setMuted((m) => !m)}>
                {muted ? <VolumeX className="h-5 w-5" /> : <Volume2 className="h-5 w-5" />}
              </IconButton>
            )}
          </>
        )}
        <IconButton label="Close Wrapped" onClick={close}>
          <X className="h-5 w-5" />
        </IconButton>
      </div>

      <div className="relative mx-auto flex w-full max-w-md short:max-w-3xl flex-1 select-none flex-col overflow-y-auto overflow-x-hidden py-1 sm:py-6 short:py-2" onClick={slides ? onTap : undefined}>
        {isPending ? (
          <div className="my-auto flex flex-col items-center gap-3 text-neutral-400" role="status">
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
          <SlideView key={slide.id} slide={slide} position={`${index + 1} of ${count}`}>
            {!started && index === 0 && (
              <button
                type="button"
                onClick={() => go(1)}
                className={`!mt-4 inline-flex h-12 items-center gap-2 rounded-full bg-white px-6 text-sm font-bold text-canvas shadow-[0_0_40px_rgba(52,211,153,.45)] hover:scale-[1.03] motion-safe:transition-transform ${RISE}`}
                style={rise(3)}
              >
                <Play className="h-4 w-4 fill-current" />
                Play my Wrapped
              </button>
            )}
          </SlideView>
        )}
      </div>

      {/* Outside the slide, which remounts each time, so screen readers hear every change. */}
      <p className="sr-only" aria-live="polite">
        {slide ? `Slide ${index + 1} of ${count}. ${slide.eyebrow}: ${slide.value}, ${slide.label}.` : ''}
      </p>

      {slides && (
        <div className="relative mx-auto flex w-full max-w-md items-center justify-between">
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

function IconButton({ label, onClick, children }: { label: string; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full text-neutral-200 hover:bg-white/10 hover:text-white"
    >
      {children}
    </button>
  );
}

function SlideView({ slide, position, children }: { slide: Slide; position: string; children?: React.ReactNode }) {
  const plain = slide.id === 'summary' || slide.id === 'persona';
  return (
    <section aria-roledescription="slide" aria-label={position} className="my-auto space-y-4 sm:space-y-6 short:flex short:items-center short:gap-8 short:space-y-0">
      {slide.extra && <div className={`short:w-2/5 short:shrink-0 ${RISE}`}>{slide.extra}</div>}
      <div className="min-w-0 flex-1 space-y-2">
        <p className={`text-sm font-semibold uppercase tracking-[0.2em] text-brand-300 ${RISE}`} style={rise(0)}>
          {slide.id === 'persona' && <Sparkles className="mr-1.5 inline h-4 w-4 align-[-2px]" aria-hidden />}
          {slide.eyebrow}
        </p>
        <h1
          className={`break-words font-display font-bold leading-[1.05] tracking-tight ${RISE} ${
            slide.value.length > 24 ? 'text-3xl sm:text-4xl' : slide.count !== undefined ? 'text-7xl tabular-nums sm:text-8xl' : 'text-5xl sm:text-6xl'
          }`}
          style={rise(1)}
        >
          {slide.count !== undefined ? (
            <>
              <span aria-hidden>
                <CountUp to={slide.count} />
              </span>
              <span className="sr-only">{slide.value}</span>
            </>
          ) : (
            slide.value
          )}
        </h1>
        <p className={`text-xl text-neutral-100 ${RISE}`} style={rise(2)}>
          {slide.label}
        </p>
        {slide.caption && (
          <p className={`text-sm leading-relaxed text-neutral-300 ${RISE}`} style={rise(3)}>
            {slide.caption}
          </p>
        )}
        {children}
      </div>
      {slide.items && slide.items.length > 0 && (
        <ul className={`min-w-0 flex-1 ${plain ? 'grid gap-2' : 'space-y-2'}`}>
          {slide.items.map((item, i) => (
            <li
              key={i}
              className={`flex min-w-0 items-center gap-3 ${RISE} ${plain ? 'rounded-2xl border border-white/10 bg-white/[.06] p-3 backdrop-blur-sm' : ''}`}
              style={rise(4 + i)}
            >
              {item.image ? (
                <div className={`relative h-12 w-12 shrink-0 overflow-hidden bg-neutral-900 ${item.round ? 'rounded-full' : 'rounded-md'}`}>
                  <ImageWithFallback src={item.image} alt="" fill sizes="48px" className="object-cover" />
                </div>
              ) : plain ? (
                <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-md bg-white/10 text-brand-300" aria-hidden>
                  <Sparkles className="h-5 w-5" />
                </span>
              ) : (
                <span className="w-6 shrink-0 text-center text-sm font-bold tabular-nums text-neutral-400">{i + 2}</span>
              )}
              <div className="min-w-0">
                <p className="truncate text-sm font-semibold">{item.title}</p>
                <p className="truncate text-xs text-neutral-300">{item.subtitle}</p>
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

/** Counts up to `to` in about a second; shows it at once for reduced motion. */
function CountUp({ to }: { to: number }) {
  const [value, setValue] = React.useState(0);
  React.useEffect(() => {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return setValue(to);
    let frame = 0;
    const t0 = performance.now();
    const tick = (t: number) => {
      const p = Math.min(1, (t - t0) / 1200);
      setValue(Math.round(to * (1 - (1 - p) ** 3)));
      if (p < 1) frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [to]);
  return <>{n(value)}</>;
}

/** The year's top covers fanned out like a hand of cards. */
function CoverFan({ covers }: { covers: (string | null)[] }) {
  // #1 in the middle, the rest alternating outwards: 4 2 1 3 5.
  const shown = [3, 1, 0, 2, 4].filter((i) => i < covers.length).map((i) => covers[i]);
  const mid = (shown.length - 1) / 2;
  return (
    <div className="relative mx-auto h-40 w-full" aria-hidden>
      {shown.map((src, i) => (
        <div
          key={i}
          className="absolute left-1/2 top-2 h-32 w-32 overflow-hidden rounded-2xl bg-neutral-900 shadow-2xl ring-1 ring-white/10 motion-safe:animate-[wrapped-deal_700ms_cubic-bezier(.2,.8,.2,1)_both]"
          style={{
            transform: `translateX(calc(-50% + ${(i - mid) * 34}px)) rotate(${(i - mid) * 7}deg) translateY(${Math.abs(i - mid) * 8}px)`,
            zIndex: 10 - Math.round(Math.abs(i - mid) * 2),
            animationDelay: `${i * 90}ms`,
          }}
        >
          <ImageWithFallback src={src} alt="" fill sizes="144px" className="object-cover" />
        </div>
      ))}
    </div>
  );
}

/** The top song's cover sliding out of its record sleeve, the disc turning. */
function Record({ src }: { src: string | null }) {
  return (
    <div className="relative mx-auto h-44 w-64 sm:h-48 sm:w-72" aria-hidden>
      <div className="absolute right-0 top-2 h-40 w-40 rounded-full bg-[repeating-radial-gradient(circle,#111_0_2px,#1c1c1c_2px_4px)] shadow-2xl motion-safe:animate-[spin_6s_linear_infinite] sm:h-44 sm:w-44">
        <div className="absolute inset-[38%] overflow-hidden rounded-full">
          <ImageWithFallback src={src} alt="" fill sizes="64px" className="object-cover" />
        </div>
      </div>
      <div className="absolute left-0 top-0 h-44 w-44 overflow-hidden rounded-2xl bg-neutral-900 shadow-2xl ring-1 ring-white/10 sm:h-48 sm:w-48">
        <ImageWithFallback src={src} alt="" fill sizes="192px" className="object-cover" />
      </div>
    </div>
  );
}

/** Horizontal shares of a whole, the top one lit. */
function Bars({ rows, total }: { rows: { label: string; value: number; top?: boolean }[]; total: number }) {
  const max = Math.max(...rows.map((r) => r.value), 1);
  return (
    <ul className="space-y-2.5">
      {rows.map((r, i) => {
        const lit = r.top ?? i === 0;
        return (
          <li key={r.label} className="space-y-1">
            <div className="flex justify-between text-xs">
              <span className={lit ? 'font-semibold text-white' : 'text-neutral-300'}>{r.label}</span>
              <span className="tabular-nums text-neutral-300">{Math.round((r.value / total) * 100)}%</span>
            </div>
            <div className="h-2 overflow-hidden rounded-full bg-white/10">
              <div
                className={`h-full origin-left rounded-full motion-safe:animate-[wrapped-fill_900ms_cubic-bezier(.2,.8,.2,1)_both] ${lit ? 'bg-brand-400' : 'bg-white/40'}`}
                style={{ width: `${Math.max(2, (r.value / max) * 100)}%`, animationDelay: `${200 + i * 90}ms` }}
              />
            </div>
          </li>
        );
      })}
    </ul>
  );
}

/** The year's top artists, overlapping. */
function Faces({ images }: { images: (string | null)[] }) {
  return (
    <div className="flex justify-center -space-x-5" aria-hidden>
      {images.slice(0, 5).map((src, i) => (
        <div
          key={i}
          className={`relative h-20 w-20 overflow-hidden rounded-full bg-neutral-900 ring-4 ring-canvas ${RISE}`}
          style={{ zIndex: 5 - i, animationDelay: `${i * 90}ms` }}
        >
          <ImageWithFallback src={src} alt="" fill sizes="80px" className="object-cover" />
        </div>
      ))}
    </div>
  );
}

function Message({ title, body, children }: { title: string; body: string; children: React.ReactNode }) {
  return (
    <div className="my-auto flex flex-col items-center gap-4 text-center">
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
      className="inline-flex h-11 items-center gap-2 rounded-full border border-white/15 bg-white/10 px-5 text-sm font-semibold text-white backdrop-blur hover:bg-white/20 disabled:opacity-60"
    >
      {busy ? <Loader2 className="h-4 w-4 animate-spin" /> : <Share2 className="h-4 w-4" />}
      <span>{busy ? 'Making card…' : 'Share'}</span>
    </button>
  );
}
