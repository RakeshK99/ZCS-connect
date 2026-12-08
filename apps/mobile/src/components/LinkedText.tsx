// Text with tappable links: words with a link behind them ([words](https://…)),
// web addresses, email addresses and phone numbers, so a teacher can post
// "Read [this week's newsletter](https://…)" and families can open it.
// Parsing lives in @zcs/core (splitLinks) so push and email read the same format.
import { splitLinks } from '@zcs/core';
import { Alert, Linking, Text, type TextProps, type TextStyle } from 'react-native';

export function LinkedText({ children, linkColor, style, ...rest }: TextProps & { children: string; linkColor: string }) {
  const parts = splitLinks(children ?? '');
  const link: TextStyle = { color: linkColor, textDecorationLine: 'underline' };
  return (
    <Text style={style} {...rest}>
      {parts.map((p, i) => p.href ? (
        <Text key={i} style={link} accessibilityRole="link"
          onPress={() => Linking.openURL(p.href!).catch(() => Alert.alert('Link', "This link couldn't be opened."))}>{p.text}</Text>
      ) : p.text)}
    </Text>
  );
}
