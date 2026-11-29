import 'package:chikuu_phone/library/models.dart';
import 'package:chikuu_phone/library/parent_filter.dart';
import 'package:flutter_test/flutter_test.dart';

TopicTags t(String id,
        {int a = 3,
        int b = 6,
        List<String> tr = const ['all'],
        List<String> rg = const ['all'],
        List<String> mo = const ['all'],
        List<String> langs = const ['en', 'te', 'hi'],
        String area = 'language'}) =>
    TopicTags(id: id, title: {'en': id}, agesMin: a, agesMax: b, tradition: tr, region: rg, months: mo, languages: langs, area: area);

void main() {
  test('age ranges overlap, edges included', () {
    const f = ParentFilter(ageMin: 4, ageMax: 5);
    expect(f.matches(t('x', a: 3, b: 6), 'te'), isTrue);
    expect(f.matches(t('x', a: 5, b: 8), 'te'), isTrue); // touches at 5
    expect(f.matches(t('x', a: 6, b: 8), 'te'), isFalse);
    expect(f.matches(t('x', a: 3, b: 3), 'te'), isFalse);
  });

  test('tradition and region: "all" always, else must intersect', () {
    const none = ParentFilter();
    const hindu = ParentFilter(traditions: {'hindu'}, regions: {'telangana'});
    expect(none.matches(t('x'), 'te'), isTrue);
    expect(none.matches(t('x', tr: ['hindu']), 'te'), isFalse);
    expect(hindu.matches(t('x', tr: ['hindu']), 'te'), isTrue);
    expect(hindu.matches(t('x', tr: ['sikh']), 'te'), isFalse);
    expect(hindu.matches(t('x', rg: ['telangana']), 'te'), isTrue);
    expect(hindu.matches(t('x', rg: ['north']), 'te'), isFalse);
  });

  test('language must be listed', () {
    const f = ParentFilter();
    expect(f.matches(t('x'), 'kn'), isFalse);
    expect(f.matches(t('x', langs: ['en', 'kn']), 'kn'), isTrue);
  });

  test('topics and areas switched off', () {
    const f = ParentFilter(offTopics: {'a'}, offAreas: {'maths'});
    expect(f.matches(t('a'), 'te'), isFalse);
    expect(f.matches(t('b', area: 'maths'), 'te'), isFalse);
    expect(f.matches(t('b'), 'te'), isTrue);
  });

  test('months only sort, never hide', () {
    const f = ParentFilter();
    final list = f.apply([t('a-plain'), t('b-nov', mo: ['nov']), t('c-jun', mo: ['jun'])], 'te', 11);
    expect(list.map((x) => x.id), ['b-nov', 'a-plain', 'c-jun']);
  });

  test('encode/decode round trip', () {
    const f = ParentFilter(ageMin: 4, ageMax: 6, traditions: {'hindu'}, regions: {'andhra'}, offTopics: {'x'}, offAreas: {'y'});
    expect(ParentFilter.decode(f.encode()).encode(), f.encode());
    expect(ParentFilter.decode('garbage').ageMin, 3);
  });
}
