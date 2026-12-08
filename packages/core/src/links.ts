// Links in posts and messages. A sender can put a link behind words with
// [words](https://…); bare web addresses, emails and phone numbers are tappable
// too. The app, push notifications and emails all read the same format.

/** [words](https://…) — the words show, the address is where a tap goes. */
const NAMED = /\[([^\]\n]{1,200})\]\((https?:\/\/[^\s()<>]+)\)/;
const BARE = /(https?:\/\/[^\s<>()]+[^\s<>().,;:!?'"]|www\.[^\s<>()]+[^\s<>().,;:!?'"]|[\w.+-]+@[\w-]+(?:\.[\w-]+)+|\(?\b\d{3}\)?[\s.-]\d{3}[\s.-]\d{4}\b)/;
const PATTERN = new RegExp(`${NAMED.source}|${BARE.source}`, 'g');

export type TextPart = { text: string; href: string | null };

export function linkTarget(token: string): string | null {
  if (/^https?:\/\//i.test(token)) return token;
  if (/^www\./i.test(token)) return `https://${token}`;
  if (/^[\w.+-]+@[\w-]+(\.[\w-]+)+$/.test(token)) return `mailto:${token}`;
  const digits = token.replace(/\D/g, '');
  if (digits.length === 10) return `tel:${digits}`;
  return null;
}

/** Splits text into plain runs and links, in order. */
export function splitLinks(text: string): TextPart[] {
  const out: TextPart[] = [];
  let last = 0;
  for (const m of text.matchAll(PATTERN)) {
    const i = m.index ?? 0;
    if (i > last) out.push({ text: text.slice(last, i), href: null });
    if (m[1] && m[2]) out.push({ text: m[1], href: m[2] });
    else out.push({ text: m[0], href: linkTarget(m[0]) });
    last = i + m[0].length;
  }
  if (last < text.length) out.push({ text: text.slice(last), href: null });
  return out;
}

/** The text as a reader sees it: [words](url) becomes just "words" (previews, notifications, sharing). */
export function plainText(text: string): string {
  return text.replace(new RegExp(NAMED.source, 'g'), '$1');
}

/** The markup the composer inserts for a link behind words. */
export function linkMarkup(label: string, url: string): string {
  const words = label.replace(/[[\]\n]/g, ' ').trim();
  const href = normalizeUrl(url);
  if (!href) return '';
  return words ? `[${words}](${href})` : href;
}

/** A web address a teacher typed, made into a full https:// link (or null if it isn't one). */
export function normalizeUrl(url: string): string | null {
  const u = url.trim();
  if (!u || /\s/.test(u)) return null;
  const full = /^https?:\/\//i.test(u) ? u : `https://${u}`;
  try {
    const parsed = new URL(full);
    return parsed.hostname.includes('.') ? full : null;
  } catch {
    return null;
  }
}
