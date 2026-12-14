/**
 * A Wrapped "listening personality", made only from the year's real numbers:
 * the time of day you play most names it, and three traits say how.
 */
type Part = 'morning' | 'afternoon' | 'evening' | 'night';
export interface PersonaInput {
  plays: number;
  uniqueTracks: number;
  uniqueArtists: number;
  topArtists: { name: string; plays: number }[];
  topLanguages: { name: string; plays: number }[];
  timeOfDay: Record<Part, number>;
}
export interface Persona {
  title: string;
  blurb: string;
  traits: { title: string; detail: string }[];
}

const BY_PART: Record<Part, [string, string]> = {
  morning: ['The Early Riser', 'Your days start with a song (5 am–noon).'],
  afternoon: ['The Daydreamer', 'Your afternoons have a soundtrack (noon–5 pm).'],
  evening: ['The Golden-Hour Listener', 'Evenings are when you press play (5–9 pm).'],
  night: ['The Night Owl', 'Your music comes alive after dark (9 pm–5 am).'],
};

const pct = (part: number, whole: number) => Math.round((part / whole) * 100);
const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

export function persona(s: PersonaInput): Persona {
  const [part] = (Object.entries(s.timeOfDay) as [Part, number][]).reduce((best, p) => (p[1] > best[1] ? p : best));
  const [title, blurb] = BY_PART[part];
  const traits: Persona['traits'] = [];

  const replays = s.plays / Math.max(s.uniqueTracks, 1);
  traits.push(
    replays >= 2
      ? { title: 'Repeat lover', detail: `${replays.toFixed(1)} plays per song` }
      : { title: 'Explorer', detail: `${s.uniqueTracks.toLocaleString()} different songs` }
  );

  const [lang] = s.topLanguages;
  if (lang && pct(lang.plays, s.plays) >= 80) traits.push({ title: `${cap(lang.name)} to the core`, detail: `${pct(lang.plays, s.plays)}% of your songs` });
  else if (s.topLanguages.length >= 3) traits.push({ title: 'Multilingual', detail: `${s.topLanguages.length} languages` });

  const [artist] = s.topArtists;
  if (artist && pct(artist.plays, s.plays) >= 15) traits.push({ title: `${artist.name} loyalist`, detail: `${pct(artist.plays, s.plays)}% of your plays` });
  else traits.push({ title: 'Artist hopper', detail: `${s.uniqueArtists.toLocaleString()} artists` });

  return { title, blurb, traits };
}

/** Self-check: `node --experimental-strip-types lib/wrapped/persona.ts` */
if (typeof process !== 'undefined' && process.argv?.[1]?.endsWith('persona.ts')) {
  const check = (ok: boolean, what: string) => {
    if (!ok) throw new Error(`persona self-check failed: ${what}`);
  };
  const base: PersonaInput = {
    plays: 1774, uniqueTracks: 558, uniqueArtists: 426,
    topArtists: [{ name: 'Anirudh Ravichander', plays: 407 }],
    topLanguages: [{ name: 'tamil', plays: 1732 }, { name: 'english', plays: 21 }],
    timeOfDay: { morning: 407, afternoon: 525, evening: 608, night: 234 },
  };
  const p = persona(base);
  check(p.title === 'The Golden-Hour Listener', 'evening wins');
  check(p.traits[0].detail === '3.2 plays per song', 'replays');
  check(p.traits[1].title === 'Tamil to the core' && p.traits[1].detail === '98% of your songs', 'language');
  check(p.traits[2].title === 'Anirudh Ravichander loyalist' && p.traits[2].detail === '23% of your plays', 'artist');
  const spread = persona({ ...base, plays: 40, uniqueTracks: 38, topArtists: [{ name: 'A', plays: 3 }], topLanguages: [{ name: 'tamil', plays: 20 }, { name: 'hindi', plays: 10 }, { name: 'english', plays: 10 }], timeOfDay: { morning: 0, afternoon: 0, evening: 0, night: 40 } });
  check(spread.title === 'The Night Owl', 'night wins');
  check(spread.traits.map((t) => t.title).join() === 'Explorer,Multilingual,Artist hopper', 'spread listener traits');
  check(persona({ ...base, topLanguages: [] }).traits.length === 2, 'no language trait without languages');
  console.log('persona self-check passed');
}
