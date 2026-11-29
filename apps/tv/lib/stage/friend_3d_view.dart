// One 3D friend on the TV: the bundled three.js page in a WebView, like the
// phone's Friend3dView, but silent: no microphone and no talk button (every
// permission the page asks for is denied). Moods and talking are played from
// Dart through [FriendMoods]. Widget tests set [Friend3dView.debugBuilder]
// because a WebView cannot run there.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../ui/tv_theme.dart';

/// Friend id -> bundled 3D page.
const Map<String, String> kFriend3dPages = {
  'surya': 'assets/friends3d/surya.html',
  'vennela': 'assets/friends3d/vennela.html',
  'akka': 'assets/friends3d/akka.html',
};

/// 3D friends that are not in the friend registry.
const Map<String, String> kPrototype3dNames = {'akka': 'Elder sister'};

/// The 3D mood for a stage react ([ReactKind]); null when it has none.
String? moodForReact(String kind) => switch (kind) {
      ReactKind.cheer || ReactKind.giggle => 'cheer',
      ReactKind.gasp => 'surprised',
      ReactKind.nod => 'hello',
      ReactKind.think => 'neutral',
      _ => null,
    };

/// Plays moods (hello, surprised, cheer, sleepy, neutral) and talking on the
/// friend shown by a [Friend3dView].
class FriendMoods {
  void Function(String mood)? _send;
  void Function(double seconds)? _talk;

  /// The last mood asked for (replayed when the page has loaded; read by tests).
  String? last;

  /// The last talk length asked for, in seconds (read by tests).
  double? lastTalk;

  void play(String mood) {
    last = mood;
    _send?.call(mood);
  }

  void talk(double seconds) {
    lastTalk = seconds;
    _talk?.call(seconds);
  }
}

class Friend3dView extends StatefulWidget {
  final String friendId;
  final FriendMoods? moods;
  const Friend3dView({super.key, required this.friendId, this.moods});

  /// Test seam: when set, built instead of the WebView.
  static Widget Function(BuildContext context, String friendId)? debugBuilder;

  @override
  State<Friend3dView> createState() => _Friend3dViewState();
}

class _Friend3dViewState extends State<Friend3dView> {
  WebViewController? _web;
  bool _loaded = false;

  bool get _testMode => Friend3dView.debugBuilder != null;

  @override
  void initState() {
    super.initState();
    _attach(widget.moods);
    if (_testMode) return;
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
  }

  @override
  void dispose() {
    _detach(widget.moods);
    super.dispose();
  }

  void _attach(FriendMoods? m) {
    m?._send = _mood;
    m?._talk = _talkFor;
  }

  void _detach(FriendMoods? m) {
    if (m?._send == _mood) m?._send = null;
    if (m?._talk == _talkFor) m?._talk = null;
  }

  void _load() {
    final page = kFriend3dPages[widget.friendId];
    if (page == null) return;
    _loaded = false;
    final c = _web ??= WebViewController(onPermissionRequest: (r) => r.deny()) // no microphone, no camera
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(C.pBg)
      ..setOnConsoleMessage((m) => debugPrint('chikuu3d ${m.level.name}: ${m.message}'))
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        _loaded = true;
        final m = widget.moods?.last;
        if (m != null) _mood(m); // a mood asked for while the page was loading
      }));
    c.loadFlutterAsset(page);
  }

  void _run(String js) {
    final web = _web;
    if (web == null || !_loaded) return;
    web.runJavaScript(js).catchError((Object e) => debugPrint('chikuu3d js: $e'));
  }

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
    final web = _web;
    return web == null ? const SizedBox.shrink() : WebViewWidget(controller: web);
  }
}
