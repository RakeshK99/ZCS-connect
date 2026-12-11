// "Add link" in the post composer: put a link behind words ("Weekly newsletter")
// instead of a long address, and keep the links you share often (a class blog, the
// Friday newsletter) one tap away. Inserts [words](https://…), which the app,
// notifications and emails all show as the words.
import { useQueryClient } from '@tanstack/react-query';
import { api, linkMarkup, normalizeUrl, type SavedLink } from '@zcs/core';
import { Bookmark, Link2 } from 'lucide-react-native';
import { useState } from 'react';
import { Alert, Pressable, Text, TextInput, View } from 'react-native';
import { Button, Toggle } from '@/components/ui';
import { useSavedLinks } from '@/lib/hooks';
import { supabase } from '@/lib/supabase';
import { useTheme } from '@/theme/ThemeProvider';

export function LinkPicker({ onInsert, onClose }: { onInsert: (markup: string) => void; onClose: () => void }) {
  const { c } = useTheme();
  const qc = useQueryClient();
  const saved = useSavedLinks(true).data ?? [];
  const [label, setLabel] = useState('');
  const [url, setUrl] = useState('');
  const [keep, setKeep] = useState(false);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  const insert = async () => {
    const href = normalizeUrl(url);
    if (!href) return setError('Enter a web address, like zcs.org/newsletter.');
    if (keep && !label.trim()) return setError('Give the link a name so you can find it next time.');
    try {
      setBusy(true);
      if (keep) {
        await api.saveLink(supabase, label.trim(), href);
        qc.invalidateQueries({ queryKey: ['saved-links'] });
      }
      onInsert(linkMarkup(label, href));
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  const remove = (l: SavedLink) => Alert.alert(`Remove "${l.label}"?`, 'It comes off your saved links. Posts that already use it keep working.', [
    { text: 'Cancel', style: 'cancel' },
    { text: 'Remove', style: 'destructive', onPress: async () => {
      try { await api.deleteSavedLink(supabase, l.id); qc.invalidateQueries({ queryKey: ['saved-links'] }); }
      catch (e) { Alert.alert('Saved links', (e as Error).message); }
    } },
  ]);

  const field = { height: 46, borderRadius: 12, borderWidth: 1, borderColor: c.bdS, backgroundColor: c.sf, color: c.tx, paddingHorizontal: 12, fontSize: 16 } as const;

  return (
    <View style={{ gap: 10, paddingBottom: 8 }}>
      <View style={{ flexDirection: 'row', alignItems: 'center', gap: 8 }}>
        <Link2 size={18} color={c.link} />
        <Text accessibilityRole="header" style={{ fontSize: 17, fontWeight: '700', color: c.tx }}>Add a link</Text>
      </View>

      {saved.length ? (
        <>
          <Text style={{ fontSize: 13, fontWeight: '600', color: c.tx2 }}>Your saved links · tap to add, hold to remove</Text>
          <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: 8 }}>
            {saved.map((l) => (
              <Pressable key={l.id} onPress={() => onInsert(linkMarkup(l.label, l.url))} onLongPress={() => remove(l)}
                accessibilityRole="button" accessibilityLabel={`Add ${l.label}`} accessibilityHint="Hold to remove it from your saved links"
                style={{ minHeight: 40, flexDirection: 'row', alignItems: 'center', gap: 6, paddingHorizontal: 12, borderRadius: 20, borderWidth: 1, borderColor: c.bdS, backgroundColor: c.tint }}>
                <Bookmark size={14} color={c.link} /><Text style={{ fontSize: 14, fontWeight: '600', color: c.link }}>{l.label}</Text>
              </Pressable>
            ))}
          </View>
        </>
      ) : null}

      <Text style={{ fontSize: 13, fontWeight: '600', color: c.tx2 }}>Words to show</Text>
      <TextInput value={label} onChangeText={(t) => { setLabel(t); setError(''); }} placeholder="This week's newsletter" placeholderTextColor={c.tx3}
        accessibilityLabel="Words to show" maxLength={80} style={field} />
      <Text style={{ fontSize: 13, fontWeight: '600', color: c.tx2 }}>Web address</Text>
      <TextInput value={url} onChangeText={(t) => { setUrl(t); setError(''); }} placeholder="zcs.org/newsletter" placeholderTextColor={c.tx3}
        accessibilityLabel="Web address" autoCapitalize="none" autoCorrect={false} keyboardType="url" style={field} />
      <View style={{ flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingVertical: 2 }}>
        <Text style={{ fontSize: 15, color: c.tx, flex: 1 }}>Save to my links for next time</Text>
        <Toggle on={keep} label="Save to my links" onPress={() => setKeep((v) => !v)} />
      </View>
      {error ? <Text accessibilityLiveRegion="polite" style={{ fontSize: 13, color: '#B3261E' }}>{error}</Text> : null}
      <View style={{ flexDirection: 'row', gap: 10 }}>
        <Button label="Cancel" variant="secondary" style={{ flex: 1 }} onPress={onClose} />
        <Button label="Add link" style={{ flex: 1 }} loading={busy} onPress={insert} />
      </View>
    </View>
  );
}
