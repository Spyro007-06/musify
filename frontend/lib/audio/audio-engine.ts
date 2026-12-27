export type AudioEngineEvents = {
  onTimeUpdate?: (currentTime: number) => void;
  onDurationChange?: (duration: number) => void;
  onEnded?: () => void;
  onError?: (error: Error) => void;
  onPlay?: () => void;
  onPause?: () => void;
  onWaiting?: () => void;
  onPlaying?: () => void;
};

// A zero-length WAV: played once inside the user's first tap so both audio
// elements are allowed to start later without one (iOS asks per element).
const SILENT_WAV = 'data:audio/wav;base64,UklGRiQAAABXQVZFZm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YQAAAAA=';

// A stall shorter than this is just a hiccup, not a sign the stream is too heavy.
const STALL_MS = 1000;
const STALLS_BEFORE_DOWNGRADE = 2;
const SONGS_BEFORE_UPGRADE = 3;
const MAX_RETRIES = 3;
// This much of the song loaded ahead: the connection can spare some for the next one.
const AHEAD_SECONDS = 30;
// A skip to a song that is ready: long enough to cover the moment an element takes to start, too short to hear a blend.
const SKIP_FADE_MS = 150;
const PRELOAD_RETRY_MS = 5000;
// Playing, but no sound and no new data for this long: the connection is dead, though no error said so.
const STUCK_MS = 5000;
// shortcut: after a longer pause iOS freezes the app and Play needs it opened; raise it if that matters more than battery.
const HOLD_MS = 10 * 60_000;

/** JioSaavn serves each song at several bitrates under the same path: …_320.mp4, …_160.mp4, …_96.mp4. */
const BITRATES = [320, 160, 96];

/** The listener's choice in Settings: the most a song streams at, or 'auto' (see networkStep). */
export type StreamQuality = 'auto' | 320 | 160 | 96;

export function atBitrate(src: string, kbps: number): string {
  return src.replace(/_(320|160|96)\.mp4(?=$|\?)/, `_${kbps}.mp4`);
}

/**
 * Steps below 320 to start at, from what Android Chrome reports about the
 * connection: Data Saver or 3G → 160, 2G → 96. Other browsers report nothing.
 */
function networkStep(): number {
  const c = (navigator as Navigator & { connection?: { effectiveType?: string; saveData?: boolean } }).connection;
  if (!c) return 0;
  if (c.effectiveType?.includes('2g')) return 2;
  return c.saveData || c.effectiveType === '3g' ? 1 : 0;
}

/** Where the bitrate step and the run of smooth songs stand once a song is done. */
export function stepAfterSong(step: number, clean: number, troubled: boolean): { step: number; clean: number } {
  if (troubled) return { step, clean: 0 };
  if (step > 0 && clean + 1 >= SONGS_BEFORE_UPGRADE) return { step: step - 1, clean: 0 };
  return { step, clean: step > 0 ? clean + 1 : 0 };
}

/** iPhone or iPad. An iPad says it is a Mac, but no Mac has a touchscreen. */
function isAppleTouch(platform: string, touchPoints: number): boolean {
  return /^iP/.test(platform) || (platform === 'MacIntel' && touchPoints > 1);
}

interface Held {
  src: string;
  at: number;
  duration: number;
  since: number;
}

let silentClipUrl = '';
/** Two seconds of silence. (iOS won't loop the zero-length SILENT_WAV.) */
function silentClip(): string {
  if (!silentClipUrl) {
    const rate = 8000;
    const bytes = rate * 2 * 2; // 2 seconds, 16-bit mono
    const wav = new DataView(new ArrayBuffer(44 + bytes));
    const text = (at: number, s: string) => [...s].forEach((ch, i) => wav.setUint8(at + i, ch.charCodeAt(0)));
    text(0, 'RIFF');
    wav.setUint32(4, 36 + bytes, true);
    text(8, 'WAVEfmt ');
    wav.setUint32(16, 16, true);
    wav.setUint16(20, 1, true); // PCM
    wav.setUint16(22, 1, true); // mono
    wav.setUint32(24, rate, true);
    wav.setUint32(28, rate * 2, true);
    wav.setUint16(32, 2, true);
    wav.setUint16(34, 16, true);
    text(36, 'data');
    wav.setUint32(40, bytes, true);
    silentClipUrl = URL.createObjectURL(new Blob([wav.buffer as ArrayBuffer], { type: 'audio/wav' }));
  }
  return silentClipUrl;
}

interface Fade {
  from: HTMLAudioElement;
  start: number;
  ms: number;
}

/**
 * Two audio elements, one "active" (the only one whose events reach the
 * app) and one standby. The standby buffers the next song so switching to
 * it is instant (gapless), or plays it while the active one fades out
 * (crossfade). Anything the browser won't allow falls back to the plain
 * one-element path: a refused start on the standby reloads the song on the
 * element that was already playing.
 */
export class AudioEngine {
  private elements: HTMLAudioElement[] = [];
  private activeIndex = 0;
  private events: AudioEngineEvents = {};
  private currentSrc = '';
  private preloadedSrc = '';
  private preloadRetryAt = 0;
  private volume = 1;
  private muted = false;
  private fade: Fade | null = null;
  private fadeTimer: ReturnType<typeof setInterval> | null = null;
  private crossfadeNextLoadMs = 0;
  /** The last load() switched elements, so a refused play() can fall back. */
  private switchedOnLoad = false;
  /** iPhones ignore audio.volume (iPads don't). */
  private readonly volumeIsSettable: boolean = false;
  /** iPhone or iPad: one element plays everything, and it never really pauses (see usesStandby and hold). */
  private readonly isIOS: boolean = true;
  /**
   * Steps below 320 kbps (index into BITRATES), one more each time a song
   * stalls STALLS_BEFORE_DOWNGRADE times (a crowded Wi-Fi, a weak signal):
   * 160 is half the 320's size, 96 a third. Steps back up
   * after SONGS_BEFORE_UPGRADE smooth songs in a row (see load).
   */
  private bitrateStep = 0;
  private quality: StreamQuality = 'auto';
  private stallsThisSong = 0;
  private stallStartedAt = 0;
  /** This song stalled or had to reconnect, so it doesn't count toward stepping back up. */
  private troubled = false;
  private cleanSongs = 0;
  private retriesThisSong = 0;
  private stuckTimer: ReturnType<typeof setTimeout> | null = null;
  /** The song iOS believes is paused, while its element loops silence (see hold). */
  private held: Held | null = null;
  private holdTimer: ReturnType<typeof setTimeout> | undefined;

  constructor(events: AudioEngineEvents = {}) {
    this.events = events;
    if (typeof window === 'undefined') return;

    this.elements = [new Audio(), new Audio()];
    for (const el of this.elements) {
      el.preload = 'metadata';
      this.setupListeners(el);
    }
    const probe = new Audio();
    probe.volume = 0.5;
    // Reading it back isn't enough: iPhones accept the value and undo it a moment later.
    const locked = CSS.supports('selector(:volume-locked)') && probe.matches(':volume-locked');
    this.volumeIsSettable = probe.volume === 0.5 && !locked;
    this.isIOS = !this.volumeIsSettable || isAppleTouch(navigator.platform, navigator.maxTouchPoints);

    const prime = () => {
      for (const el of this.elements) {
        if (el.src || !this.usesStandby(el)) continue;
        el.src = SILENT_WAV;
        el.play()
          .then(() => {
            if (el.src === SILENT_WAV) el.pause(); // unless a real song was loaded meanwhile
          })
          .catch(() => {});
      }
    };
    document.addEventListener('pointerdown', prime, { once: true, capture: true });
    document.addEventListener('keydown', prime, { once: true, capture: true });
  }

  private get audio(): HTMLAudioElement | null {
    return this.elements[this.activeIndex] ?? null;
  }

  private get standby(): HTMLAudioElement | null {
    return this.elements[1 - this.activeIndex] ?? null;
  }

  /**
   * iOS plays everything on one element: its lock screen follows the element
   * it first saw play, so after a switch to the standby it showed "paused"
   * while music played. So there's no crossfade there either. An element that
   * already played may change song in the background.
   */
  private usesStandby(el?: HTMLAudioElement): boolean {
    return !this.isIOS || el === this.audio;
  }

  public updateEvents(events: AudioEngineEvents) {
    this.events = { ...this.events, ...events };
  }

  /** Whether a volume slider does anything on this device. */
  public canSetVolume(): boolean {
    return this.volumeIsSettable;
  }

  /** Crossfading needs two elements playing at different volumes. */
  public supportsCrossfade(): boolean {
    return !this.isIOS;
  }

  private setupListeners(el: HTMLAudioElement) {
    // The silent clips' events (play, pause, ended) aren't the app's business.
    const isActive = () => el === this.audio && el.src !== SILENT_WAV && !this.held;

    el.addEventListener('timeupdate', () => {
      if (!isActive()) return;
      // Fade steps also ride on timeupdate: it keeps firing with the screen
      // off, when the interval timer gets throttled.
      if (this.fade) this.stepFade();
      this.events.onTimeUpdate?.(el.currentTime || 0);
    });

    el.addEventListener('durationchange', () => {
      if (isActive() && Number.isFinite(el.duration) && el.duration > 0) this.events.onDurationChange?.(el.duration);
    });

    el.addEventListener('ended', () => {
      if (isActive()) this.events.onEnded?.();
      else if (this.fade?.from === el) this.endFade();
    });

    el.addEventListener('play', () => {
      if (!isActive()) return;
      this.watchForStuck(el);
      this.events.onPlay?.();
    });

    el.addEventListener('pause', () => {
      if (isActive()) this.events.onPause?.();
    });

    el.addEventListener('waiting', () => {
      if (!isActive()) return;
      this.watchForStuck(el);
      // Mid-song only: buffering at the start or after a seek is expected.
      if (!el.seeking && el.currentTime > 1) this.stallStartedAt = performance.now();
      this.events.onWaiting?.();
    });

    // Data still arriving is a slow connection, not a dead one: give it more time.
    el.addEventListener('progress', () => {
      if (isActive() && this.stuckTimer) this.watchForStuck(el);
    });

    el.addEventListener('playing', () => {
      if (!isActive()) return;
      if (this.stallStartedAt && performance.now() - this.stallStartedAt >= STALL_MS) {
        this.troubled = true;
        if (++this.stallsThisSong >= STALLS_BEFORE_DOWNGRADE) this.downgrade(el);
      }
      this.stallStartedAt = 0;
      this.events.onPlaying?.();
    });

    el.addEventListener('error', () => {
      if (el.src === SILENT_WAV || this.held) return;
      if (!isActive()) {
        // A failed preload: don't switch to this element for that song.
        if (el === this.standby) {
          this.preloadedSrc = '';
          this.preloadRetryAt = performance.now() + PRELOAD_RETRY_MS;
        }
        return;
      }
      // The connection dropped mid-song: pick up from the same spot, don't give up.
      if (el.error?.code === MediaError.MEDIA_ERR_NETWORK && el.currentTime > 0 && ++this.retriesThisSong <= MAX_RETRIES) {
        this.troubled = true;
        this.reconnect(el);
        return;
      }
      const message = el.error?.message || 'Playback stream encountered an error.';
      this.events.onError?.(new Error(message));
    });
  }

  /** The next load() crossfades for this long instead of cutting (0 = cut). */
  public armCrossfade(seconds: number) {
    this.crossfadeNextLoadMs = this.supportsCrossfade() ? Math.max(0, seconds) * 1000 : 0;
  }

  /**
   * Buffers the next song on the standby element so switching to it is instant.
   * `force` skips the wait until this song can spare the connection: with seconds
   * left, a brief stutter beats a next song that can't start in the background.
   */
  public preload(src: string, force = false) {
    const standby = this.standby;
    if (!standby || !this.usesStandby() || this.fade || src === this.currentSrc || src === this.preloadedSrc) return;
    // Downloading the next song while this one needs the bandwidth makes the
    // playing song stutter on a slow connection.
    if (!force && !this.activeIsAhead()) return;
    if (performance.now() < this.preloadRetryAt) return;
    standby.preload = 'auto';
    standby.src = this.sourceFor(src);
    standby.load();
    this.preloadedSrc = src;
  }

  /** This song is on the standby element, so switching to it takes no loading. */
  public isPreloaded(src: string): boolean {
    return src === this.preloadedSrc;
  }

  /** Full quality: no Data Saver, slow connection or choice of the listener that asks to go easy on data. */
  public streamsAtBest(): boolean {
    return this.step() === 0;
  }

  private dropPreloaded() {
    const standby = this.standby;
    if (!this.preloadedSrc || !standby) return;
    standby.removeAttribute('src');
    standby.load();
    this.preloadedSrc = '';
  }

  /** Applies from the next song. A new choice also starts over from it after stall step-downs. */
  public setQuality(quality: StreamQuality) {
    if (quality === this.quality) return;
    this.quality = quality;
    this.bitrateStep = 0;
    this.dropPreloaded(); // it was buffering at the old quality
  }

  /** Steps below 320: the chosen quality (on Auto, the connection's), or lower after stalls. */
  private step(): number {
    return Math.max(this.bitrateStep, this.quality === 'auto' ? networkStep() : BITRATES.indexOf(this.quality));
  }

  private sourceFor(src: string): string {
    const step = this.step();
    return step > 0 ? atBitrate(src, BITRATES[step]) : src;
  }

  /** AHEAD_SECONDS of the song, or the rest of it, is loaded. */
  private activeIsAhead(): boolean {
    const audio = this.audio;
    if (!audio || !Number.isFinite(audio.duration)) return false;
    const enough = Math.min(audio.currentTime + AHEAD_SECONDS, audio.duration - 1);
    const { buffered } = audio;
    for (let i = 0; i < buffered.length; i++) {
      if (buffered.start(i) <= audio.currentTime && buffered.end(i) >= enough) return true;
    }
    return false;
  }

  /**
   * iOS drops a paused element's decoder within seconds of locking, and
   * freezes the app soon after: Play then moves the timer in silence
   * (https://bugs.webkit.org/show_bug.cgi?id=243258). So there the element
   * never really pauses: it loops a silent clip until Play puts the song
   * back. It has to be the same element; a second one, or Web Audio, doesn't
   * save this one.
   */
  private hold(el: HTMLAudioElement) {
    const held: Held = { src: el.src, at: el.currentTime, duration: el.duration || 0, since: performance.now() };
    this.held = held;
    el.loop = true;
    el.muted = false; // a muted element doesn't count as playing
    el.src = silentClip();
    const giveUp = () => {
      if (this.held !== held) return;
      this.unhold(el);
      el.pause();
    };
    el.play().catch(giveUp);
    this.holdTimer = setTimeout(giveUp, HOLD_MS);
    this.events.onPause?.();
  }

  /** Puts the held song back at its spot, not yet playing. */
  private unhold(el: HTMLAudioElement) {
    const held = this.held;
    if (!held) return;
    this.dropHold(el);
    el.src = held.src;
    el.currentTime = held.at;
  }

  private dropHold(el: HTMLAudioElement) {
    clearTimeout(this.holdTimer);
    this.held = null;
    el.loop = false;
    this.applyVolumes();
  }

  /**
   * Paused, but playing the silent clip (see hold). Headphone buttons then
   * send "pause" for what is meant as Play. Not in the first moment: some
   * send the same press twice.
   */
  public isHolding(): boolean {
    return this.held !== null && performance.now() - this.held.since > 500;
  }

  /**
   * A connection that died while the song was paused leaves play() waiting
   * for data forever, with no error: the phone shows it playing (its timer
   * runs by itself) in silence. Reconnect, and after MAX_RETRIES say so.
   */
  private watchForStuck(el: HTMLAudioElement) {
    if (this.stuckTimer) clearTimeout(this.stuckTimer);
    const at = el.currentTime;
    this.stuckTimer = setTimeout(() => {
      this.stuckTimer = null;
      if (el !== this.audio || this.held || el.paused || el.currentTime !== at) return;
      this.troubled = true;
      if (++this.retriesThisSong <= MAX_RETRIES) return this.reconnect(el);
      el.pause();
      this.events.onError?.(new Error('The connection was lost. Press play to try again.'));
    }, STUCK_MS);
  }

  /** Reloads the song at the spot it broke, once the network is back (or after a short wait). */
  private reconnect(el: HTMLAudioElement) {
    const at = el.currentTime;
    const src = el.src;
    const resume = () => {
      // The listener moved on meanwhile (the element may even be active again, with another song).
      if (el !== this.audio || el.src !== src) return;
      const { paused } = el; // paused meanwhile: be ready at the spot, but stay quiet
      el.load();
      el.currentTime = at;
      if (!paused) el.play().catch(() => {});
    };
    if (navigator.onLine) setTimeout(resume, 1000 * this.retriesThisSong);
    else window.addEventListener('online', resume, { once: true });
  }

  /** Too many stalls: carry on from the same spot in the next lighter file, and stay on it. */
  private downgrade(el: HTMLAudioElement) {
    const step = this.step() + 1;
    this.stallsThisSong = 0; // two more stalls for the next step down
    if (step >= BITRATES.length) return;
    this.bitrateStep = step;
    const lighter = atBitrate(el.src, BITRATES[step]);
    if (lighter === el.src) return;
    const at = el.currentTime;
    el.src = lighter;
    el.currentTime = at;
    el.play().catch(() => {});
  }

  public load(src: string) {
    const outgoing = this.audio;
    if (!outgoing) return;
    if (this.currentSrc === src && outgoing.src) return;
    if (this.held) this.dropHold(outgoing);

    const wasPreloaded = src === this.preloadedSrc;
    const fadeMs = this.crossfadeNextLoadMs || (wasPreloaded ? SKIP_FADE_MS : 0);
    this.crossfadeNextLoadMs = 0;
    this.endFade();
    this.stallsThisSong = 0;
    this.stallStartedAt = 0;
    this.retriesThisSong = 0;
    // A few smooth songs in a row: the network has likely recovered, try the next step up.
    ({ step: this.bitrateStep, clean: this.cleanSongs } = stepAfterSong(this.bitrateStep, this.cleanSongs, this.troubled));
    this.troubled = false;

    this.switchedOnLoad = wasPreloaded || (fadeMs > 0 && !outgoing.paused);
    if (this.switchedOnLoad) {
      this.activeIndex = 1 - this.activeIndex;
      const incoming = this.audio!;
      if (!wasPreloaded) {
        incoming.src = this.sourceFor(src);
        incoming.load();
      }
      incoming.currentTime = 0;
      if (fadeMs > 0 && !outgoing.paused) this.startFade(outgoing, fadeMs);
      else outgoing.pause();
      if (Number.isFinite(incoming.duration) && incoming.duration > 0) {
        this.events.onDurationChange?.(incoming.duration);
      }
    } else {
      this.dropPreloaded(); // another song was picked: this one gets the whole connection
      outgoing.src = this.sourceFor(src);
      outgoing.load();
    }

    this.preloadedSrc = '';
    this.currentSrc = src;
    this.applyVolumes();
  }

  public async play(): Promise<boolean> {
    const audio = this.audio;
    if (!audio) return false;
    this.retriesThisSong = 0; // a new press of Play gets its own retries
    this.unhold(audio);
    try {
      await audio.play();
      return true;
    } catch (err: unknown) {
      const error = err as Error;
      if (error.name === 'NotAllowedError' && this.switchedOnLoad) {
        // This browser won't start the other element without a tap: play the
        // song on the element that was already playing, as before.
        this.switchedOnLoad = false;
        this.endFade();
        audio.removeAttribute('src');
        this.activeIndex = 1 - this.activeIndex;
        const fallback = this.audio!;
        fallback.src = this.sourceFor(this.currentSrc);
        fallback.load();
        this.applyVolumes();
        return this.play();
      }
      if (error.name === 'NotAllowedError') {
        // Autoplay policy prevented playback until user interaction
        console.warn('Autoplay restriction prevented playback. User interaction required.');
      } else if (error.name !== 'AbortError') {
        this.events.onError?.(error);
      }
      return false;
    }
  }

  /** `keepReady` false: nobody will press Play on this again (logout). */
  public pause(keepReady = true) {
    if (!this.audio) return;
    this.endFade();
    if (this.held && keepReady) return;
    if (this.held) this.dropHold(this.audio);
    else if (keepReady && this.isIOS && !this.audio.paused) return this.hold(this.audio);
    this.audio.pause();
  }

  public seek(seconds: number) {
    const audio = this.audio;
    if (!audio) return;
    this.endFade();
    const clamped = Math.max(0, Math.min(seconds, (this.held ? this.held.duration : audio.duration) || seconds));
    if (this.held) this.held.at = clamped;
    else audio.currentTime = clamped;
  }

  public setVolume(volume: number) {
    this.volume = Math.max(0, Math.min(1, volume));
    this.applyVolumes();
  }

  public setMuted(muted: boolean) {
    this.muted = muted;
    this.applyVolumes();
  }

  public getCurrentTime(): number {
    return this.held?.at ?? (this.audio?.currentTime || 0);
  }

  public getDuration(): number {
    return this.held?.duration ?? (this.audio?.duration || 0);
  }

  /** The loaded source itself failed (bad URL, unsupported) — unlike a blocked autoplay. */
  public hasError(): boolean {
    return Boolean(this.audio?.error);
  }

  public isPaused(): boolean {
    return this.held !== null || (this.audio?.paused ?? true);
  }

  public destroy() {
    this.endFade();
    clearTimeout(this.holdTimer);
    for (const el of this.elements) {
      el.pause();
      el.src = '';
    }
    this.elements = [];
  }

  private startFade(from: HTMLAudioElement, ms: number) {
    this.fade = { from, start: performance.now(), ms };
    this.fadeTimer = setInterval(() => this.stepFade(), 50);
  }

  private stepFade() {
    if (!this.fade) return;
    if (performance.now() - this.fade.start >= this.fade.ms) this.endFade();
    else this.applyVolumes();
  }

  /** Finishes any fade at once: the outgoing song stops, the new one is at full volume. */
  private endFade() {
    if (this.fadeTimer) clearInterval(this.fadeTimer);
    this.fadeTimer = null;
    if (!this.fade) return;
    const { from } = this.fade;
    this.fade = null;
    from.pause();
    this.applyVolumes();
  }

  /** Equal-power fade: the combined loudness stays even through the overlap. */
  private applyVolumes() {
    const base = this.muted ? 0 : this.volume;
    const progress = this.fade ? Math.min(1, (performance.now() - this.fade.start) / this.fade.ms) : 1;
    for (const el of this.elements) {
      el.muted = this.muted && !this.held; // see hold
      if (el === this.audio) el.volume = base * Math.sin((progress * Math.PI) / 2);
      else if (this.fade?.from === el) el.volume = base * Math.cos((progress * Math.PI) / 2);
    }
  }
}

// Global audio engine singleton instance for application lifecycle
let globalAudioEngine: AudioEngine | null = null;

export function getAudioEngine(events?: AudioEngineEvents): AudioEngine {
  if (!globalAudioEngine) {
    globalAudioEngine = new AudioEngine(events);
  } else if (events) {
    globalAudioEngine.updateEvents(events);
  }
  return globalAudioEngine;
}

/** Self-check: `node --experimental-strip-types lib/audio/audio-engine.ts` */
// (Browsers get a stub `process` without argv, hence the ?. guards.)
if (typeof process !== 'undefined' && process.argv?.[1]?.endsWith('audio-engine.ts')) {
  const engine = new AudioEngine();
  const song = 'https://aac.saavncdn.com/1/abc_320.mp4';
  const kbps = () => Number(engine['sourceFor'](song).match(/_(\d+)\.mp4$/)?.[1]);
  const stall = () =>
    engine['downgrade']({ src: engine['sourceFor'](song), currentTime: 0, play: async () => {} } as unknown as HTMLAudioElement);
  const check = (ok: boolean, what: string) => {
    if (!ok) throw new Error(`audio-engine self-check failed: ${what}`);
  };

  check(kbps() === 320, 'auto, good connection: 320');
  Object.defineProperty(navigator, 'connection', { value: { saveData: true }, configurable: true });
  check(kbps() === 160, 'auto with Data Saver on: 160');
  engine.setQuality(320);
  check(kbps() === 320, 'a chosen 320 ignores Data Saver');
  engine.setQuality(96);
  check(kbps() === 96, 'data saver: 96');
  engine.setQuality(160);
  stall();
  check(kbps() === 96, 'stalls step down below the choice');
  engine.setQuality(320);
  check(kbps() === 320, 'a new choice starts over');
  check(stepAfterSong(2, 0, true).clean === 0, 'a troubled song resets the run');
  let state = { step: 2, clean: 0 };
  for (let i = 0; i < 3; i++) state = stepAfterSong(state.step, state.clean, false);
  check(state.step === 1, 'three smooth songs step up once');
  check(stepAfterSong(0, 5, false).step === 0, 'never above the best step');

  // The next song may have the connection once this one is far enough ahead.
  const isAhead = (at: number, loaded: number) => {
    engine['elements'] = [
      { currentTime: at, duration: 200, buffered: { length: 1, start: () => 0, end: () => loaded } } as unknown as HTMLAudioElement,
    ];
    return engine['activeIsAhead']();
  };
  check(!isAhead(100, 120) && isAhead(100, 131), 'half a minute ahead is enough');
  check(!isAhead(190, 195) && isAhead(190, 199.5), 'near the end, the rest of the song is');

  // Silent with no data: reconnects MAX_RETRIES times, then stops and says so. Moving or paused: left alone.
  let expire = () => {};
  globalThis.setTimeout = ((fn: () => void) => ((expire = fn), 1)) as unknown as typeof setTimeout;
  let reconnects = 0;
  let lost = 0;
  const el = { currentTime: 30, paused: false, pause: () => (el.paused = true) };
  engine['elements'] = [el as unknown as HTMLAudioElement];
  engine['reconnect'] = () => void reconnects++;
  engine.updateEvents({ onError: () => lost++ });
  const watch = (meanwhile = () => {}) => {
    engine['watchForStuck'](el as unknown as HTMLAudioElement);
    meanwhile();
    expire();
  };
  watch(() => (el.currentTime = 31));
  watch(() => (el.paused = true));
  check(reconnects === 0, 'a song that moves or is paused is not stuck');
  el.paused = false;
  for (let i = 0; i <= MAX_RETRIES; i++) watch();
  check(reconnects === MAX_RETRIES && lost === 1 && el.paused, 'a stuck song reconnects, then stops with a message');

  check(isAppleTouch('iPhone', 5) && isAppleTouch('MacIntel', 5), 'an iPad says it is a Mac, with a touchscreen');
  check(!isAppleTouch('MacIntel', 0) && !isAppleTouch('Win32', 10) && !isAppleTouch('Linux armv81', 5), 'Macs, Windows and Android are not iOS');

  // iOS (as in this engine): a pause swaps in silence, Play puts the song back at its spot.
  const phone = { src: song, currentTime: 30, duration: 200, paused: false, loop: false, muted: false, volume: 1,
    pause: () => (phone.paused = true), play: async () => void (phone.paused = false) };
  engine['elements'] = [phone as unknown as HTMLAudioElement];
  engine.pause();
  check(phone.src !== song && phone.loop && !phone.paused && engine.isPaused(), 'paused, but still sounding to iOS');
  engine.setMuted(true);
  check(!phone.muted, 'muting while paused keeps it sounding to iOS');
  engine.setMuted(false);
  engine.seek(90);
  void engine.play();
  check(phone.src === song && !phone.loop && phone.currentTime === 90 && !engine.isPaused(), 'plays on where it was sought to');
  engine.pause();
  engine.pause(false);
  check(phone.paused && !phone.loop && !engine.isHolding(), 'logout really stops it');
  console.log('audio-engine self-check passed');
}
