// One 3D friend in a WebView (the bundled three.js page), used by the kid
// screens and the parent "3D friends" review screen. Moods are played from
// Dart through [FriendMoods]. Widget tests set [Friend3dView.debugBuilder]
// because a WebView cannot run there.
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import '../talk/talk_session.dart';

/// Friend id -> bundled 3D page.
const Map<String, String> kFriend3dPages = {
  'surya': 'assets/friends3d/surya.html',
  'vennela': 'assets/friends3d/vennela.html',
  'akka': 'assets/friends3d/akka.html',
  'elder_brother': 'assets/friends3d/elder_brother.html',
  'younger_brother': 'assets/friends3d/younger_brother.html',
  'younger_sister': 'assets/friends3d/younger_sister.html',
};

/// 3D prototypes of characters that are not in the friend registry (shown for review only).
const Map<String, String> kPrototype3dNames = {
  'akka': 'Elder sister',
  'elder_brother': 'Elder brother',
  'younger_brother': 'Younger brother',
  'younger_sister': 'Younger sister',
};

/// The friend's name: the registry first, else the prototype name, else ''.
String friendDisplayName(AppController app, String id, String lang) =>
    app.content.registry.byId(id)?.name(lang) ?? kPrototype3dNames[id] ?? '';

/// Plays a mood on the friend shown by a [Friend3dView]: hello, surprised, cheer, sleepy, neutral.
/// Calls made before the page has loaded are kept and replayed once it has: the last mood, a
/// talk that is still running, and a voice line not yet said.
class FriendMoods {
  void Function(String js)? _run;
  bool _sayWaiting = false;
  DateTime? _talkUntil;

  /// The last mood asked for (read by tests).
  String? last;

  /// How many times the friend was asked to say their voice line (read by tests).
  int says = 0;

  void play(String mood) {
    last = mood;
    _run?.call(_moodJs(mood));
  }

  /// Moves the friend's mouth for [seconds].
  void talk(double seconds) {
    _talkUntil = DateTime.now().add(Duration(milliseconds: (seconds * 1000).round()));
    _run?.call(_talkJs(seconds));
  }

  /// The friend says their own recorded voice line (mouth moving).
  void say() {
    says++;
    final run = _run;
    if (run == null) {
      _sayWaiting = true;
    } else {
      run(_sayJs);
    }
  }

  /// The page has loaded and runs [run]: replay what was asked before.
  @visibleForTesting
  void pageLoaded(void Function(String js) run) {
    _run = run;
    final mood = last;
    if (mood != null) run(_moodJs(mood));
    final until = _talkUntil;
    if (until != null) {
      final left = until.difference(DateTime.now());
      if (left > Duration.zero) run(_talkJs(left.inMilliseconds / 1000));
    }
    if (_sayWaiting) {
      _sayWaiting = false;
      run(_sayJs);
    }
  }

  /// The page is gone or loading again: keep calls until [pageLoaded].
  @visibleForTesting
  void pageGone() => _run = null;

  static String _moodJs(String mood) =>
      "window.chikuuMood ? window.chikuuMood('$mood') : document.querySelector('[data-mood=\"$mood\"]')?.click()";
  static String _talkJs(double seconds) => 'window.chikuuTalk && window.chikuuTalk($seconds)';
  static const _sayJs = 'window.chikuuSay && window.chikuuSay()';
}

/// Makes the live-talk session for the friend [friendId] whose mouth is [moods].
typedef LiveTalkFactory = TalkSession Function(String friendId, FriendMoods moods);

class Friend3dView extends StatefulWidget {
  final String friendId;
  final FriendMoods? moods;

  /// The parent review screen lets the page use the microphone (after Android allows it).
  final bool allowMic;

  /// Kid side: a round "hold to talk" button on the friend. The child holds it, speaks, lets go,
  /// and the friend says it back in a funny voice. All on the phone: nothing recorded is kept or sent.
  final bool talk;

  /// Live talk (test only): with [talk] and [moods], a Flutter hold-to-talk button replaces the
  /// page's echo button and the friend answers through a [TalkSession] made by this.
  final LiveTalkFactory? liveTalk;

  const Friend3dView(
      {super.key, required this.friendId, this.moods, this.allowMic = false, this.talk = false, this.liveTalk});

  /// Test seam: when set, built instead of the WebView.
  static Widget Function(BuildContext context, String friendId)? debugBuilder;

  @override
  State<Friend3dView> createState() => _Friend3dViewState();
}

class _Friend3dViewState extends State<Friend3dView> {
  WebViewController? _web;
  bool _micOk = false;
  bool _loaded = false;
  TalkSession? _talk;

  /// One recorder for permission checks, made on first use and disposed with the view.
  AudioRecorder? _recorder;
  AudioRecorder get _mic => _recorder ??= AudioRecorder();

  bool get _testMode => Friend3dView.debugBuilder != null;

  @override
  void initState() {
    super.initState();
    _startTalk();
    if (_testMode) return;
    if (widget.allowMic) {
      _mic.hasPermission().then((ok) => _micOk = ok).catchError((_) => false);
    }
    _load();
  }

  @override
  void didUpdateWidget(Friend3dView old) {
    super.didUpdateWidget(old);
    if (old.moods != widget.moods) {
      if (old.moods?._run == _run) old.moods?.pageGone();
      if (_loaded) widget.moods?.pageLoaded(_run);
    }
    if (old.friendId != widget.friendId || old.moods != widget.moods || (old.liveTalk == null) != (widget.liveTalk == null)) {
      _endTalk();
      _startTalk();
    }
    if (old.friendId != widget.friendId && !_testMode) _load();
  }

  void _startTalk() {
    final make = widget.liveTalk, moods = widget.moods;
    if (widget.talk && make != null && moods != null) _talk = make(widget.friendId, moods);
  }

  /// The session ends with the screen (or friend): its history is dropped.
  void _endTalk() {
    final t = _talk;
    _talk = null;
    if (t != null) t.end().whenComplete(t.dispose);
  }

  @override
  void dispose() {
    _endTalk();
    if (widget.moods?._run == _run) widget.moods?.pageGone();
    _recorder?.dispose().catchError((_) {});
    super.dispose();
  }

  void _load() {
    final page = kFriend3dPages[widget.friendId];
    if (page == null) return;
    _loaded = false;
    if (widget.moods?._run == _run) widget.moods?.pageGone();
    var c = _web;
    if (c == null) {
      c = _web = WebViewController(
        // The page may only use the microphone, and only when allowed here and by Android.
        onPermissionRequest: (r) {
          final onlyMic = r.types.every((t) => t == WebViewPermissionResourceType.microphone);
          if (onlyMic && _talk != null) {
            // live talk has its own mic: the page must not open a second capture
            r.deny();
          } else if (onlyMic && widget.allowMic && _micOk) {
            r.grant();
          } else if (onlyMic && widget.talk) {
            // first hold of the talk button: Android asks once, then the page may listen
            _mic.hasPermission().then((ok) => ok ? r.grant() : r.deny()).catchError((_) => r.deny());
          } else {
            r.deny();
          }
        },
      )
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(C.pBg)
        // the page's console lines go to the log (debugging talk and touch play)
        ..setOnConsoleMessage((m) => debugPrint('chikuu3d ${m.level.name}: ${m.message}'))
        ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
          if (!mounted) return;
          _loaded = true;
          // live talk uses its own button: the page's echo button stays hidden
          if (widget.talk && _talk == null) _run('window.chikuuShowTalk && window.chikuuShowTalk()');
          widget.moods?.pageLoaded(_run);
        }));
      // the friend may greet the child in their own voice without a tap first
      final android = c.platform;
      if (android is AndroidWebViewController) {
        android.setMediaPlaybackRequiresUserGesture(false).catchError((_) {});
      }
    }
    c.loadFlutterAsset(page);
  }

  void _run(String js) {
    _web?.runJavaScript(js).catchError((Object e) => debugPrint('chikuu3d js failed: $e'));
  }

  @override
  Widget build(BuildContext context) {
    final test = Friend3dView.debugBuilder;
    final web = _web;
    final Widget friend = test != null
        ? test(context, widget.friendId)
        : web == null || !kFriend3dPages.containsKey(widget.friendId)
            ? const SizedBox.shrink()
            : WebViewWidget(controller: web);
    final talk = _talk;
    if (talk == null) return friend;
    return Stack(children: [
      Positioned.fill(child: friend),
      Positioned(right: 14, bottom: 14, child: LiveTalkButton(session: talk)),
    ]);
  }
}

/// Hold to talk with the friend (live talk). Grey while the friend is busy.
class LiveTalkButton extends StatelessWidget {
  final TalkSession session;
  const LiveTalkButton({super.key, required this.session});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final phase = session.phase;
          final on = phase == TalkPhase.listening;
          final busy = phase == TalkPhase.thinking || phase == TalkPhase.speaking;
          return Listener(
            key: const Key('live-talk-button'),
            onPointerDown: (_) => session.pressDown(),
            onPointerUp: (_) => session.pressUp(),
            onPointerCancel: (_) => session.pressUp(),
            child: Semantics(
              button: true,
              label: 'Hold to talk',
              child: AnimatedScale(
                scale: on ? 1.12 : 1,
                duration: const Duration(milliseconds: 120),
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: busy ? const Color(0xFFC9BFB2) : const Color(0xFFE8892B),
                    boxShadow: on ? const [BoxShadow(color: Color(0x47E8892B), spreadRadius: 10)] : null,
                  ),
                  child: Icon(phase == TalkPhase.thinking ? Icons.more_horiz : Icons.mic_none, color: Colors.white, size: 34),
                ),
              ),
            ),
          );
        },
      );
}
