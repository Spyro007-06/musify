// Runs the real jiosaavn-sdk; only fetch is faked.
import { SaavnService } from '@services/saavn.service';
import { clearMemoryCache } from '@utils/cache';
import { fixMojibake } from '@utils/fixMojibake';

const page = {
  artistId: '468245',
  name: 'Diljit Dosanjh',
  image: 'http://c.saavncdn.com/artists/Diljit_150x150.jpg',
  follower_count: '100',
  bio: '[]',
};

describe('artist biography', () => {
  it('shows the real biography, section by section, and a placeholder only when there is none', async () => {
    const bio = JSON.stringify([
      { title: '', text: 'Sings in Hindi &amp; Punjabi.', sequence: 1 },
      { title: 'Early Years', text: 'He sang Rafiâ€™s song\r\nâ€œKya Huaâ€\u009d.\r\n', sequence: 2 },
      { title: 'Awards', text: ' ', sequence: 3 },
    ]);
    const respond = (body: object) => {
      clearMemoryCache(); // the same artist again
      jest.spyOn(globalThis, 'fetch').mockImplementation(async () => new Response(JSON.stringify(body)));
    };
    const saavn = SaavnService.getInstance();

    respond({ ...page, bio });
    expect((await saavn.getArtist('468245')).bio).toBe('Sings in Hindi & Punjabi.\n\nEarly Years\nHe sang Rafi’s song\n“Kya Hua”.');
    respond({ ...page, bio: '[{"text":7},null,{"text":"Real."}]' });
    expect((await saavn.getArtist('468245')).bio).toBe('Real.');
    respond(page);
    expect((await saavn.getArtist('468245')).bio).toBe('Official profile of Diljit Dosanjh on Musify.');
  });
});

describe('fixMojibake', () => {
  it('repairs garbled text and leaves good text alone', () => {
    expect(fixMojibake('BeyoncÃ© â€“ 1998')).toBe('Beyoncé – 1998');
    for (const fine of ['Beyoncé', 'Rafi’s “song” – 1998…', 'अरिजीत सिंह', 'இளையராஜா', '🎵 music']) expect(fixMojibake(fine)).toBe(fine);
  });
});
