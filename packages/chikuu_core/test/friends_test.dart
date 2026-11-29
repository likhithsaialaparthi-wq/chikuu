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
}
