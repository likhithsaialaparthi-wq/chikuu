// One 3D friend in a WebView (the bundled three.js page), used by the kid
// screens and the parent "3D friends" review screen. Moods are played from
// Dart through [FriendMoods]. Widget tests set [Friend3dView.debugBuilder]
// because a WebView cannot run there.
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/controller.dart';
import '../app/theme.dart';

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
class FriendMoods {
  void Function(String mood)? _send;

  /// The last mood asked for (read by tests).
  String? last;

  void play(String mood) {
    last = mood;
    _send?.call(mood);
  }
}

class Friend3dView extends StatefulWidget {
  final String friendId;
  final FriendMoods? moods;

  /// The parent review screen lets the page use the microphone (after Android allows it).
  final bool allowMic;

  /// Kid side: a round "hold to talk" button on the friend. The child holds it, speaks, lets go,
  /// and the friend says it back in a funny voice. All on the phone: nothing recorded is kept or sent.
  final bool talk;

  const Friend3dView({super.key, required this.friendId, this.moods, this.allowMic = false, this.talk = false});

  /// Test seam: when set, built instead of the WebView.
  static Widget Function(BuildContext context, String friendId)? debugBuilder;

  @override
  State<Friend3dView> createState() => _Friend3dViewState();
}

class _Friend3dViewState extends State<Friend3dView> {
  WebViewController? _web;
  bool _micOk = false;

  bool get _testMode => Friend3dView.debugBuilder != null;

  @override
  void initState() {
    super.initState();
    widget.moods?._send = _mood;
    if (_testMode) return;
    if (widget.allowMic) {
      AudioRecorder().hasPermission().then((ok) => _micOk = ok).catchError((_) => false);
    }
    _load();
  }

  @override
  void didUpdateWidget(Friend3dView old) {
    super.didUpdateWidget(old);
    if (old.moods != widget.moods) {
      old.moods?._send = null;
      widget.moods?._send = _mood;
    }
    if (old.friendId != widget.friendId && !_testMode) _load();
  }

  @override
  void dispose() {
    if (widget.moods?._send == _mood) widget.moods?._send = null;
    super.dispose();
  }

  void _load() {
    final page = kFriend3dPages[widget.friendId];
    if (page == null) return;
    final c = _web ??= WebViewController(
      // The page may only use the microphone, and only when allowed here and by Android.
      onPermissionRequest: (r) {
        final onlyMic = r.types.every((t) => t == WebViewPermissionResourceType.microphone);
        if (onlyMic && widget.allowMic && _micOk) {
          r.grant();
        } else if (onlyMic && widget.talk) {
          // first hold of the talk button: Android asks once, then the page may listen
          AudioRecorder().hasPermission().then((ok) => ok ? r.grant() : r.deny()).catchError((_) => r.deny());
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
        if (widget.talk) _web?.runJavaScript('window.chikuuShowTalk && window.chikuuShowTalk()');
      }));
    c.loadFlutterAsset(page);
  }

  void _mood(String mood) {
    _web?.runJavaScript(
        "window.chikuuMood ? window.chikuuMood('$mood') : document.querySelector('[data-mood=\"$mood\"]')?.click()");
  }

  @override
  Widget build(BuildContext context) {
    final test = Friend3dView.debugBuilder;
    if (test != null) return test(context, widget.friendId);
    final web = _web;
    return web == null || !kFriend3dPages.containsKey(widget.friendId)
        ? const SizedBox.shrink()
        : WebViewWidget(controller: web);
  }
}
