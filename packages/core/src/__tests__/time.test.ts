import { describe, expect, it } from 'vitest';
import { monthWeeks, parseIsoDay, parseTimeInput } from '../format';

describe('parseTimeInput', () => {
  it.each([
    ['9', '09:00'], ['9:30', '09:30'], ['9am', '09:00'], ['9:30 a.m.', '09:30'], ['2:15 PM', '14:15'], ['2', '14:00'],
    ['12pm', '12:00'], ['12 am', '00:00'], ['14:00', '14:00'], ['1430', '14:30'], ['7', '07:00'],
  ])('reads %s as %s', (input, out) => expect(parseTimeInput(input)).toBe(out));
  it.each(['', 'noon', '25:00', '9:75', '13pm', '0am'])('rejects %s', (input) => expect(parseTimeInput(input)).toBeNull());
});

describe('monthWeeks', () => {
  it('keeps every week 7 days wide, Sunday first', () => {
    const weeks = monthWeeks(2026, 11); // December 2026 starts on a Tuesday
    expect(weeks.every((w) => w.length === 7)).toBe(true);
    expect(weeks[0]!.slice(0, 3)).toEqual([null, null, '2026-12-01']);
    expect(weeks.flat().filter(Boolean)).toHaveLength(31);
  });
  it('puts each day under its weekday', () => {
    for (const w of monthWeeks(2026, 11)) w.forEach((d, i) => { if (d) expect(parseIsoDay(d).getDay()).toBe(i); });
    // Friday, Dec 11 2026 sits in the Friday column
    expect(monthWeeks(2026, 11)[1]![5]).toBe('2026-12-11');
  });
});
