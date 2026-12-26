// What Windows-1252 shows for bytes 0x80–0x9f; every other byte is the character with the same code.
const CP1252 = '€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008dŽ\u008f\u0090‘’“”•–—˜™š›œ\u009džŸ';

/** Repairs text JioSaavn saved in the wrong encoding ("Rafiâ€™s" → "Rafi’s"). Text that is fine, in any script, stays as it is. */
export function fixMojibake(text: string): string {
  return text.replace(/[\u0080-\uffff]+/g, (run) => {
    const bytes = [...run].map((c) => (CP1252.includes(c) ? 0x80 + CP1252.indexOf(c) : c.codePointAt(0)!));
    if (bytes.some((b) => b > 0xff)) return run;
    const fixed = Buffer.from(bytes).toString('utf8');
    return fixed.includes('\ufffd') ? run : fixed;
  });
}
