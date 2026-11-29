import 'dart:convert';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The real registry from the content folder.
  final reg = FriendRegistry.fromJson(jsonDecode(File('../../content/characters.json').readAsStringSync()));

  test('reads both friends from characters.json', () {
    expect(reg.friends.map((f) => f.id), ['surya', 'vennela']);
    expect(reg.lead!.id, 'surya');
    expect(reg.byId('vennela')!.art['happy'], 'friend-vennela-happy');
  });

  test('render fills names per language with en fallback', () {
    expect(reg.render('{surya} and {vennela} play.', 'en'), 'Surya and Vennela play.');
    expect(reg.render('{surya}కి', 'te'), 'సూర్యకి');
    expect(reg.render('{vennela}', 'hi'), 'वेन्नेला');
    expect(reg.render('{vennela}', 'ta'), 'Vennela');
  });

  test('render leaves reserved and unknown tokens alone', () {
    expect(reg.render('{w} {word} {learned} {practice} {x} {surya}', 'en'), '{w} {word} {learned} {practice} {x} Surya');
  });

  test('a renamed friend needs no code change', () {
    final r = FriendRegistry.fromJson({
      'friends': [
        {'id': 'surya', 'names': {'en': 'Sunny'}},
        {'id': 'word', 'names': {'en': 'bad'}}, // reserved: skipped
      ]
    });
    expect(r.friends.length, 1);
    expect(r.render('Hi {surya} {word}', 'te'), 'Hi Sunny {word}');
  });

  test("reads each friend's voice; missing or out-of-range values fall back or clamp", () {
    final v = reg.byId('vennela')!.voice;
    expect(v.speakers['te'], isNotEmpty);
    expect(v.pace, inInclusiveRange(0.5, 2.0));
    final r = FriendRegistry.fromJson({
      'friends': [
        {'id': 'a', 'names': {'en': 'A'}},
        {'id': 'b', 'names': {'en': 'B'}, 'voice': {'speakers': {'te': 'x_te'}, 'pitch': 3, 'pace': 0.1, 'loudness': 9}},
      ]
    });
    final a = r.byId('a')!.voice;
    expect(a.speakers, isEmpty);
    expect((a.pitch, a.pace, a.loudness), (0.0, 1.0, 1.0));
    final b = r.byId('b')!.voice;
    expect(b.speakers, {'te': 'x_te'});
    expect((b.pitch, b.pace, b.loudness), (0.5, 0.5, 2.5));
  });

  test('copyWith keeps the id, gender and art', () {
    final s = reg.byId('surya')!;
    final c = s.copyWith(names: {'en': 'Chintu'}, voice: const FriendVoice(pace: 0.9));
    expect((c.id, c.gender, c.art, c.name('en'), c.voice.pace), (s.id, s.gender, s.art, 'Chintu', 0.9));
  });
}
