import { describe, expect, it } from 'vitest';
import { linkMarkup, normalizeUrl, plainText, splitLinks } from '../links';

describe('splitLinks', () => {
  it('puts a link behind words', () => {
    expect(splitLinks('Read [this week\'s newsletter](https://zcs.org/news) tonight.')).toEqual([
      { text: 'Read ', href: null },
      { text: "this week's newsletter", href: 'https://zcs.org/news' },
      { text: ' tonight.', href: null },
    ]);
  });
  it('still finds bare links, emails and phone numbers', () => {
    const parts = splitLinks('See https://zcs.org/lunch. Email office@zcs.org or call 616-772-2609');
    expect(parts.filter((p) => p.href).map((p) => p.href)).toEqual(['https://zcs.org/lunch', 'mailto:office@zcs.org', 'tel:6167722609']);
  });
  it('leaves brackets that are not links alone', () => {
    expect(splitLinks('Bring [crayons] (the big box)')).toEqual([{ text: 'Bring [crayons] (the big box)', href: null }]);
  });
});

describe('plainText', () => {
  it('shows only the words of a named link', () => {
    expect(plainText('Here is [the blog](https://x.org/b) and https://y.org')).toBe('Here is the blog and https://y.org');
  });
});

describe('linkMarkup / normalizeUrl', () => {
  it('adds https:// and wraps the words', () => {
    expect(linkMarkup('Weekly newsletter', 'zcs.org/vargas')).toBe('[Weekly newsletter](https://zcs.org/vargas)');
  });
  it('uses the bare address when there are no words', () => {
    expect(linkMarkup('  ', 'https://zcs.org')).toBe('https://zcs.org');
  });
  it('rejects things that are not web addresses', () => {
    expect(normalizeUrl('newsletter')).toBeNull();
    expect(normalizeUrl('zcs .org')).toBeNull();
    expect(linkMarkup('x', 'nope')).toBe('');
  });
});
