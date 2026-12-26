import './setup/saavnMock';
import { buildRatingMatrix } from '@services/recommendation/engine';

it('ignores the row logged on pressing play, so finishing a song counts in full', () => {
  const row = (trackId: string, completedSong: boolean, listenPercentage: number | null) => ({
    userId: 'u', trackId, completedSong, listenPercentage, numberOfReplays: 0,
  });

  const ratings = buildRatingMatrix({
    listening: [row('finished', false, null), row('finished', true, 100), row('only-started', false, null), row('dropped', false, 10)],
    skips: [], likes: [], dislikes: [],
  }).get('u')!;

  expect(ratings.get('finished')).toBeCloseTo(0.8);
  expect(ratings.has('only-started')).toBe(false);
  expect(ratings.get('dropped')).toBeLessThan(0);
});
