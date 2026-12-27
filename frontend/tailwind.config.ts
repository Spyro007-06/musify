import type { Config } from 'tailwindcss';
import colors from 'tailwindcss/colors';
import plugin from 'tailwindcss/plugin';

const mint = {
  50: '#eefcf6', 100: '#d5f8e9', 200: '#aff0d6',
  300: '#8ce9cb', 400: '#75e2c0', 500: '#52cda7',
  600: '#27866b', 700: '#236d57', 800: '#205645',
  900: '#1c463a', 950: '#102d24',
};

const config: Config = {
  // On touchscreens a tapped button would otherwise stay in its hover style.
  future: { hoverOnlyWhenSupported: true },
  content: [
    './app/**/*.{js,ts,jsx,tsx,mdx}',
    './components/**/*.{js,ts,jsx,tsx,mdx}',
    './lib/**/*.{js,ts,jsx,tsx,mdx}',
  ],
  theme: {
    extend: {
      screens: {
        // A phone held sideways is as wide as a tablet but under 500px tall: it keeps the phone layout,
        // and `short:` packs that layout into the height it has.
        md: { raw: '(min-width: 768px) and (min-height: 500px), (min-width: 768px) and (pointer: fine)' },
        // The full player: cover and controls side by side instead of on top of each other.
        wide: { raw: '(min-aspect-ratio: 4/5) and (min-width: 660px)' },
        short: { raw: '(max-height: 499px) and (pointer: coarse)' },
      },
      fontFamily: {
        sans: ['var(--font-body)', 'Segoe UI', 'sans-serif'],
        display: ['var(--font-display)', 'Segoe UI', 'sans-serif'],
      },
      colors: {
        // Midnight Mint: quiet forest surfaces, mint actions, blue AI accents.
        canvas: '#0b1210',
        surface: '#101916',
        neutral: {
          50: '#f5f5ef', 100: '#e9eee7', 200: '#d3ddd4',
          300: '#b5c4ba', 400: '#9aad9f', 500: '#829589',
          600: '#62776a', 700: '#394b42', 800: '#26382e',
          900: '#15211b', 950: '#101916',
        },
        brand: mint,
        // Compatibility for older components using literal color utilities.
        emerald: mint,
        indigo: colors.blue,
        accent: colors.blue,
        danger: colors.red,
        warning: colors.amber,
        info: colors.sky,
        // From the cover of the song that plays (hooks/use-cover-tint.ts).
        tint: { back: 'var(--tint-back)', deep: 'var(--tint-deep)', accent: 'var(--tint-accent)' },
      },
    },
  },
  plugins: [
    // When the song row itself is wide, whatever the screen is: lists sit in two columns next to the sidebar on an iPad.
    // 460px, not counting the row's padding: a 768px iPad gets the narrow row, a 1280px laptop in two columns the wide one.
    // Safari before 16 doesn't know @container, so it always shows the narrow row, which fits everywhere.
    plugin(({ addVariant }) => addVariant('wide-row', '@container (min-width: 460px)')),
  ],
};

export default config;
