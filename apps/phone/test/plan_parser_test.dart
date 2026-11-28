import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/plan/plan_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const cats = [
  Category('fruits', {
    'te': ['పండ్లు', 'pandlu', 'fruits', 'fruit'],
    'hi': ['फल', 'phal', 'fruits'],
    'en': ['fruits', 'fruit'],
  }, {'en': 'Fruits'}),
  Category('animals', {
    'te': ['జంతువులు', 'jantuvulu', 'animals'],
    'hi': ['जानवर', 'janwar', 'animals'],
    'en': ['animals', 'animal'],
  }, {'en': 'Animals'}),
];

void main() {
  test('three plan phrasings (LLD 20: "Today, fruits")', () {
    expect(parsePlanLocally('Today, fruits', 'te', cats).categoryIds, ['fruits']);
    expect(parsePlanLocally('ఈ రోజు పండ్లు 10 నిమిషాలు', 'te', cats).categoryIds, ['fruits']);
    final hi = parsePlanLocally('aaj sirf janwar, 15 minute', 'hi', cats);
    expect(hi.categoryIds, ['animals']);
    expect(hi.minutes, 15);
  });

  test('minutes need a unit; nothing found stays empty', () {
    expect(parsePlanLocally('fruits 10min', 'te', cats).minutes, 10);
    expect(parsePlanLocally('fruits for 3 kids', 'te', cats).minutes, isNull);
    expect(parsePlanLocally('something else', 'te', cats).found, isFalse);
  });
}
