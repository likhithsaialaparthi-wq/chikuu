// Calls to a friend page made before it has loaded are replayed once it has.
import 'package:chikuu_phone/kid/friend_3d_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a mood and a voice line asked before the page loaded are replayed after it loads', () {
    final moods = FriendMoods();
    moods.play('surprised');
    moods.play('hello');
    moods.say();

    final ran = <String>[];
    moods.pageLoaded(ran.add);
    expect(ran, [
      "window.chikuuMood ? window.chikuuMood('hello') : document.querySelector('[data-mood=\"hello\"]')?.click()",
      'window.chikuuSay && window.chikuuSay()',
    ]);

    // after load, calls go straight to the page; the voice line is not said twice
    ran.clear();
    moods.play('cheer');
    expect(ran, hasLength(1));
    expect(ran.single, contains("chikuuMood('cheer')"));
  });

  test('a talk still running when the page loads is replayed for the time left', () {
    final moods = FriendMoods()..talk(5);
    final ran = <String>[];
    moods.pageLoaded(ran.add);
    final talk = ran.singleWhere((js) => js.contains('chikuuTalk('));
    final left = double.parse(RegExp(r'chikuuTalk\(([\d.]+)\)').firstMatch(talk)!.group(1)!);
    expect(left, inInclusiveRange(4.0, 5.0));
  });

  test('while the page reloads, calls wait for it again', () {
    final moods = FriendMoods();
    final first = <String>[];
    moods.pageLoaded(first.add);
    moods.pageGone();
    moods.play('sleepy');
    expect(first, isEmpty);

    final second = <String>[];
    moods.pageLoaded(second.add);
    expect(second.single, contains("chikuuMood('sleepy')"));
  });
}
