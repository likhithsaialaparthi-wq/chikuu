// One 3D friend on the TV: the bundled three.js page in a WebView (Android
// TV) or an <iframe> (web TV; friend_3d_page_web.dart), like the phone's
// Friend3dView, but with no microphone and no talk button (every permission
// the page asks for is denied). Moods, talking, the friend's voice line,
// turning and zoom are played from Dart through [FriendMoods]; what was asked
// for while the page loaded is played when it has loaded. A [paused] page
// stops animating (window.chikuuPause). Widget tests set
// [Friend3dView.debugBuilder] because a WebView cannot run there.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import 'friend_3d_page_native.dart' if (dart.library.js_interop) 'friend_3d_page_web.dart';

/// Friend id -> bundled 3D page.
const Map<String, String> kFriend3dPages = {
  'surya': 'assets/friends3d/surya.html',
  'vennela': 'assets/friends3d/vennela.html',
  'akka': 'assets/friends3d/akka.html',
  'elder_brother': 'assets/friends3d/elder_brother.html',
  'younger_brother': 'assets/friends3d/younger_brother.html',
  'younger_sister': 'assets/friends3d/younger_sister.html',
};

/// 3D friends that are not in the friend registry.
const Map<String, String> kPrototype3dNames = {
  'akka': 'Elder sister',
  'elder_brother': 'Elder brother',
  'younger_brother': 'Younger brother',
  'younger_sister': 'Younger sister',
};

/// The 3D mood for a stage react ([ReactKind]); null when it has none.
String? moodForReact(String kind) => switch (kind) {
      ReactKind.cheer || ReactKind.giggle => 'cheer',
      ReactKind.gasp => 'surprised',
      ReactKind.nod => 'hello',
      ReactKind.think => 'neutral',
      _ => null,
    };

/// Plays moods (hello, surprised, cheer, sleepy, neutral), talking and the
/// page's other calls (voice line, turning, zoom) on the friend shown by a
/// [Friend3dView].
class FriendMoods {
  void Function(String mood)? _send;
  void Function(double seconds)? _talk;
  void Function(String function, String arg)? _call;

  /// The last mood asked for (replayed when the page has loaded; read by tests).
  String? last;

  /// The last talk length asked for, in seconds (read by tests).
  double? lastTalk;
  final Stopwatch _talkClock = Stopwatch();

  /// Whether the friend's first page load has passed (it greets then, once).
  bool greeted = false;

  void play(String mood) {
    last = mood;
    _send?.call(mood);
  }

  void talk(double seconds) {
    lastTalk = seconds;
    _talkClock
      ..reset()
      ..start();
    _talk?.call(seconds);
  }

  /// Seconds left of the last talk asked for (0 when it is over).
  double get talkLeft {
    final t = lastTalk;
    if (t == null) return 0;
    final left = t - _talkClock.elapsedMilliseconds / 1000;
    return left > 0 ? left : 0;
  }

  /// The friend's own recorded voice line, mouth moving.
  void say() => _call?.call('chikuuSay', '');

  /// Turns the friend a step (+1 / -1).
  void turnBy(int steps) => _call?.call('chikuuTurnBy', '$steps');

  /// Zooms the friend in (> 1) or out (< 1).
  void zoom(double factor) => _call?.call('chikuuZoom', '$factor');
}

class Friend3dView extends StatefulWidget {
  final String friendId;
  final FriendMoods? moods;

  /// Kept but not shown: the page stops animating and frees its decoded frames.
  final bool paused;

  /// The page's WebView renderer died (Android); the view must be made again to show the friend.
  final void Function()? onRendererGone;
  const Friend3dView({super.key, required this.friendId, this.moods, this.paused = false, this.onRendererGone});

  /// Test seam: when set, built instead of the WebView. The page then counts
  /// as loaded as soon as the view is created.
  static Widget Function(BuildContext context, String friendId)? debugBuilder;

  /// Test seam (with [debugBuilder]): gets the JavaScript the view would run in its page.
  static void Function(String friendId, String js)? debugRun;

  @override
  State<Friend3dView> createState() => _Friend3dViewState();
}

class _Friend3dViewState extends State<Friend3dView> {
  late final Friend3dPage _page = Friend3dPage(onLoaded: _onLoaded, onGone: () => widget.onRendererGone?.call());

  bool get _testMode => Friend3dView.debugBuilder != null;

  @override
  void initState() {
    super.initState();
    _attach(widget.moods);
    if (_testMode) return _onLoaded();
    _load();
  }

  @override
  void didUpdateWidget(Friend3dView old) {
    super.didUpdateWidget(old);
    if (old.moods != widget.moods) {
      _detach(old.moods);
      _attach(widget.moods);
    }
    if (old.friendId != widget.friendId && !_testMode) _load();
    if (old.paused != widget.paused) _pause(widget.paused);
  }

  @override
  void dispose() {
    _page.dispose();
    _detach(widget.moods);
    super.dispose();
  }

  void _attach(FriendMoods? m) {
    m?._send = _mood;
    m?._talk = _talkFor;
    m?._call = _callPage;
  }

  void _detach(FriendMoods? m) {
    if (m?._send == _mood) m?._send = null;
    if (m?._talk == _talkFor) m?._talk = null;
    if (m?._call == _callPage) m?._call = null;
  }

  void _load() {
    final page = kFriend3dPages[widget.friendId];
    if (page == null) return;
    _page.load(page); // build() follows (initState, didUpdateWidget)
  }

  /// Calls made while the page was loading were dropped: plays them now.
  void _onLoaded() {
    if (widget.paused) _pause(true);
    final m = widget.moods;
    if (m == null) return;
    final mood = m.last;
    if (mood != null) _mood(mood); // a mood asked for while the page was loading
    final left = m.talkLeft;
    if (left > 0.2) _talkFor(left); // the rest of a talk asked for while the page was loading
    if (!m.greeted) {
      // the first time this friend is on the stage: hello in its own voice (not over a talk or asleep)
      m.greeted = true;
      if (left == 0 && mood != 'sleepy') {
        _mood('hello');
        _callPage('chikuuSay', '');
      }
    }
  }

  void _pause(bool pause) => _callPage('chikuuPause', '$pause');

  void _run(String js) {
    if (_testMode) return Friend3dView.debugRun?.call(widget.friendId, js);
    _page.run(js);
  }

  /// Calls window.[function]([arg]) when the page has it.
  void _callPage(String function, String arg) =>
      _run("if (typeof window.$function === 'function') window.$function($arg)");

  void _mood(String mood) => _run(
      "window.chikuuMood ? window.chikuuMood('$mood') : document.querySelector('[data-mood=\"$mood\"]')?.click()");

  /// Pages without window.chikuuTalk talk for 2.4 s per click on #b-talk.
  void _talkFor(double seconds) => _run('(function(s){'
      "if (typeof window.chikuuTalk === 'function') return window.chikuuTalk(s);"
      "var b = document.getElementById('b-talk'); if (!b) return;"
      'var end = performance.now() + s * 1000;'
      '(function again(){ if (performance.now() < end) { b.click(); setTimeout(again, 2000); } })();'
      '})(${seconds.toStringAsFixed(1)})');

  @override
  Widget build(BuildContext context) {
    final test = Friend3dView.debugBuilder;
    if (test != null) return test(context, widget.friendId);
    return _page.view ?? const SizedBox.shrink();
  }
}
