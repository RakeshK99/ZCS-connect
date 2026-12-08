// "Send later" for a post: quick picks (tomorrow morning, next school morning) or
// any day up to 60 days out on a small month calendar, at a time the teacher types.
import { isoDay, parseIsoDay, parseTimeInput, timeOfDay } from '@zcs/core';
import { Clock } from 'lucide-react-native';
import { useState } from 'react';
import { Text, TextInput, View } from 'react-native';
import { MiniCalendar } from '@/components/MiniCalendar';
import { Button, Chip } from '@/components/ui';
import { useTheme } from '@/theme/ThemeProvider';

const MAX_DAYS = 60;

/** A Date for local day `day` (yyyy-mm-dd) at `hhmm` (HH:MM). */
function at(day: string, hhmm: string) {
  const d = parseIsoDay(day);
  const [h, m] = hhmm.split(':').map(Number);
  d.setHours(h!, m!, 0, 0);
  return d;
}

/** The next school morning after today (skips Saturday and Sunday). */
function nextSchoolDay(from = new Date()) {
  const d = new Date(from);
  do d.setDate(d.getDate() + 1); while (d.getDay() === 0 || d.getDay() === 6);
  return isoDay(d);
}

/** "Tomorrow, 7:00 AM" or "Mon, Dec 14, 7:00 AM". */
export function sendAtLabel(d: Date) {
  const tomorrow = new Date(); tomorrow.setDate(tomorrow.getDate() + 1);
  const time = d.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });
  if (isoDay(d) === isoDay(new Date())) return `Today, ${time}`;
  if (isoDay(d) === isoDay(tomorrow)) return `Tomorrow, ${time}`;
  return `${d.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' })}, ${time}`;
}

export function SchedulePicker({ value, onDone }: { value: Date | null; onDone: (d: Date | null) => void }) {
  const { c } = useTheme();
  const tomorrow = isoDay(new Date(Date.now() + 86_400_000));
  const school = nextSchoolDay();
  const [day, setDay] = useState(value ? isoDay(value) : tomorrow);
  const [time, setTime] = useState(value ? timeOfDay(value.toTimeString().slice(0, 5)) : '7:00 AM');
  const [error, setError] = useState('');

  const done = (d = day, t = time) => {
    const hhmm = parseTimeInput(t);
    if (!hhmm) return setError('Enter a time like 7:00 AM.');
    const when = at(d, hhmm);
    if (when.getTime() < Date.now() + 5 * 60_000) return setError('Pick a time at least 5 minutes from now.');
    if (when.getTime() > Date.now() + MAX_DAYS * 86_400_000) return setError(`Posts can be scheduled up to ${MAX_DAYS} days ahead.`);
    onDone(when);
  };

  const quick = [
    { label: 'Tomorrow 7:00 AM', day: tomorrow },
    ...(school !== tomorrow ? [{ label: `${parseIsoDay(school).toLocaleDateString('en-US', { weekday: 'long' })} 7:00 AM`, day: school }] : []),
  ];

  return (
    <View style={{ gap: 10, paddingBottom: 8 }}>
      <View style={{ flexDirection: 'row', alignItems: 'center', gap: 8 }}>
        <Clock size={18} color={c.link} />
        <Text accessibilityRole="header" style={{ fontSize: 17, fontWeight: '700', color: c.tx }}>Send later</Text>
      </View>
      <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: 8 }}>
        {quick.map((q) => <Chip key={q.label} label={q.label} active={false} onPress={() => { setDay(q.day); setTime('7:00 AM'); done(q.day, '7:00 AM'); }} />)}
      </View>
      <Text style={{ fontSize: 13, fontWeight: '600', color: c.tx2 }}>Or pick a day and time</Text>
      <MiniCalendar value={day} onChange={(d) => { setDay(d); setError(''); }} />
      <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
        <Text style={{ fontSize: 15, color: c.tx }}>Time</Text>
        <TextInput value={time} onChangeText={(t) => { setTime(t); setError(''); }} placeholder="7:00 AM" placeholderTextColor={c.tx3}
          accessibilityLabel="Send time" returnKeyType="done" onSubmitEditing={() => done()}
          style={{ flex: 1, height: 46, borderRadius: 12, borderWidth: 1, borderColor: c.bdS, backgroundColor: c.sf, color: c.tx, paddingHorizontal: 12, fontSize: 17 }} />
      </View>
      {error ? <Text accessibilityLiveRegion="polite" style={{ fontSize: 13, color: '#B3261E' }}>{error}</Text> : null}
      <View style={{ flexDirection: 'row', gap: 10 }}>
        <Button label={value ? 'Send now instead' : 'Cancel'} variant="secondary" style={{ flex: 1 }} onPress={() => onDone(null)} />
        <Button label="Set time" style={{ flex: 1 }} onPress={() => done()} />
      </View>
    </View>
  );
}
