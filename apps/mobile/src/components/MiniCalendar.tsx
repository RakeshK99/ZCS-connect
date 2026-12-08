// A small month calendar for picking a day (class events). Tap a day to choose it;
// arrows move between months. Rows are always 7 days wide (monthWeeks).
import { isoDay, monthWeeks, parseIsoDay } from '@zcs/core';
import { ChevronLeft, ChevronRight } from 'lucide-react-native';
import { useState } from 'react';
import { Pressable, Text, View } from 'react-native';
import { IconButton } from '@/components/ui';
import { useTheme } from '@/theme/ThemeProvider';
import { font } from '@/theme/tokens';

const DOW = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];

export function MiniCalendar({ value, onChange }: { value: string; onChange: (day: string) => void }) {
  const { c } = useTheme();
  const picked = parseIsoDay(value);
  const [month, setMonth] = useState(new Date(picked.getFullYear(), picked.getMonth(), 1));
  const today = isoDay(new Date());

  return (
    <View style={{ backgroundColor: c.sf, borderWidth: 1, borderColor: c.bdS, borderRadius: 14, padding: 8, marginTop: 8 }}>
      <View style={{ flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' }}>
        <IconButton icon={ChevronLeft} label="Previous month" onPress={() => setMonth(new Date(month.getFullYear(), month.getMonth() - 1, 1))} />
        <Text accessibilityRole="header" style={{ fontFamily: font.heading, fontSize: 16, color: c.tx }}>
          {month.toLocaleDateString('en-US', { month: 'long', year: 'numeric' })}
        </Text>
        <IconButton icon={ChevronRight} label="Next month" onPress={() => setMonth(new Date(month.getFullYear(), month.getMonth() + 1, 1))} />
      </View>
      <View style={{ flexDirection: 'row', paddingBottom: 2 }}>
        {DOW.map((d, i) => <Text key={i} style={{ flex: 1, textAlign: 'center', fontSize: 12, fontWeight: '600', color: c.tx3 }}>{d}</Text>)}
      </View>
      {monthWeeks(month.getFullYear(), month.getMonth()).map((week, w) => (
        <View key={w} style={{ flexDirection: 'row' }}>
          {week.map((day, i) => {
            if (!day) return <View key={`e${i}`} style={{ flex: 1, height: 44 }} />;
            const on = day === value;
            return (
              <Pressable key={day} onPress={() => onChange(day)} accessibilityRole="button" accessibilityState={{ selected: on }}
                accessibilityLabel={parseIsoDay(day).toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric' })}
                style={{ flex: 1, height: 44, alignItems: 'center', justifyContent: 'center' }}>
                <View style={{ width: 34, height: 34, borderRadius: 17, alignItems: 'center', justifyContent: 'center',
                  backgroundColor: on ? c.pri : 'transparent', borderWidth: day === today && !on ? 1.5 : 0, borderColor: c.pri }}>
                  <Text style={{ fontSize: 15, fontWeight: on ? '700' : '400', color: on ? c.priTx : c.tx }}>{Number(day.slice(8))}</Text>
                </View>
              </Pressable>
            );
          })}
        </View>
      ))}
    </View>
  );
}
