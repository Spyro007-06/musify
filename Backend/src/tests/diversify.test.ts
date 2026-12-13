import { diversifyByArtist } from '@services/recommendation/diversify';

describe('diversifyByArtist', () => {
  const t = (id: string, artist?: string) => ({ id, artist });
  const ids = (list: { id: string }[]) => list.map((x) => x.id);

  it('pushes an artist past the cap below everyone else, keeping order and dropping nothing', () => {
    const ranked = [t('a1', 'A'), t('a2', 'A'), t('a3', 'A'), t('b1', 'B'), t('a4', 'A'), t('c1', 'C')];
    expect(ids(diversifyByArtist(ranked, (x) => x.artist, 2))).toEqual(['a1', 'a2', 'b1', 'c1', 'a3', 'a4']);
  });

  it('never holds back items with no artist', () => {
    const ranked = [t('a1', 'A'), t('a2', 'A'), t('x'), t('y')];
    expect(ids(diversifyByArtist(ranked, (x) => x.artist, 1))).toEqual(['a1', 'x', 'y', 'a2']);
  });
});
