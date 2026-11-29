// Chikuu TV: the silent stage. Starts the link (the link server on Android
// TV, the server relay in a TV's web browser), shows the pairing view until a
// phone is paired, then the stage. Remote: arrows/OK in two-choice (sends
// `tap`), Back on the pairing view -> "Reset pairing?". Arrows move focus and
// Enter/OK presses on every platform, the web too (TV remotes send arrow keys).
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'link_start.dart';
import 'pairing_view.dart';
import 'stage/friend_3d_view.dart';
import 'stage/friend_registry_renderer.dart';
import 'stage/stage.dart';
import 'stage/stage_model.dart';
import 'stage/surya_2d.dart';
import 'stage_link.dart';
import 'ui/tv_theme.dart';
import 'watchdog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  final prefs = await SharedPreferences.getInstance();
  final words = <String, Word>{};
  try {
    final j = jsonDecode(await rootBundle.loadString('assets/content/words.json')) as List;
    for (final w in Word.listFromJson(j)) {
      words[w.id] = w;
    }
  } catch (_) {}
  // Bundled friends until the phone sends its own (`friends` packet).
  var registry = const FriendRegistry([]);
  try {
    registry = FriendRegistry.fromJson(jsonDecode(await rootBundle.loadString('assets/library/characters.json')));
  } catch (_) {}
  var art = <String>{};
  // Friends drawn in 3D: those whose page is bundled (the rest fall back to 2D).
  var pages3d = <String>{};
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets().toSet();
    art = {for (final a in assets) if (a.startsWith('assets/friends/')) a};
    pages3d = {for (final e in kFriend3dPages.entries) if (assets.contains(e.value)) e.key};
  } catch (_) {}
  final friend = FriendRegistryRenderer(artAssets: art, builtIn: const {Surya2D.id: Surya2D()});
  final stage = StageModel(registry: registry);
  final link = await startLink(stage, prefs);
  // Android TV: a paired phone finds it by itself. Web: the code stays up (it is how a phone finds this TV).
  if (link.pairing.hasTokens && !link.viaRelay) stage.setScene(SceneName.waiting);
  Watchdog(link, stage).start();
  runApp(ChikuuTv(link: link, stage: stage, words: words, friend: friend, pages3d: pages3d));
}

class ChikuuTv extends StatelessWidget {
  final StageLink link;
  final StageModel stage;
  final Map<String, Word> words;
  final FriendRenderer friend;
  final Set<String> pages3d;
  const ChikuuTv(
      {super.key, required this.link, required this.stage, required this.words, required this.friend, this.pages3d = const {}});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chikuu TV',
      debugShowCheckedModeBanner: false,
      theme: tvTheme(),
      shortcuts: tvShortcuts,
      home: _TvHome(link: link, stage: stage, words: words, friend: friend, pages3d: pages3d),
    );
  }
}

/// The app's shortcuts with TV-remote keys: arrows move focus and Enter/OK
/// presses. On the web, Flutter's defaults scroll with the arrows instead.
final Map<ShortcutActivator, Intent> tvShortcuts = {
  ...WidgetsApp.defaultShortcuts,
  const SingleActivator(LogicalKeyboardKey.arrowLeft): const DirectionalFocusIntent(TraversalDirection.left),
  const SingleActivator(LogicalKeyboardKey.arrowRight): const DirectionalFocusIntent(TraversalDirection.right),
  const SingleActivator(LogicalKeyboardKey.arrowUp): const DirectionalFocusIntent(TraversalDirection.up),
  const SingleActivator(LogicalKeyboardKey.arrowDown): const DirectionalFocusIntent(TraversalDirection.down),
  const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
};

class _TvHome extends StatefulWidget {
  final StageLink link;
  final StageModel stage;
  final Map<String, Word> words;

  /// Draws friends without a 3D page (see stage/stage.dart).
  final FriendRenderer friend;

  /// Friend ids with a bundled 3D page.
  final Set<String> pages3d;
  const _TvHome({required this.link, required this.stage, required this.words, required this.friend, required this.pages3d});
  @override
  State<_TvHome> createState() => _TvHomeState();
}

class _TvHomeState extends State<_TvHome> {
  final _focus = FocusNode();

  /// Bumped when a phone connects, so the start animation plays again.
  int _splashGen = 0;
  bool _hadPhone = false;

  /// The child's language: the last caption language seen (kept across restarts).
  String _lang = 'en';

  /// The TV app was opened before (first launch says "Namaste!").
  bool _openedBefore = false;

  @override
  void initState() {
    super.initState();
    _hadPhone = widget.link.hasPhone;
    _lang = widget.link.prefs.getString('child_lang') ?? 'en';
    _openedBefore = widget.link.prefs.getBool('opened_before') ?? false;
    widget.link.prefs.setBool('opened_before', true);
    widget.link.addListener(_onLink);
    widget.stage.addListener(_onStage);
  }

  @override
  void dispose() {
    widget.link.removeListener(_onLink);
    widget.stage.removeListener(_onStage);
    super.dispose();
  }

  void _onLink() {
    final has = widget.link.hasPhone;
    if (has && !_hadPhone) setState(() => _splashGen++);
    _hadPhone = has;
  }

  void _onStage() {
    final l = widget.stage.caption?.lang;
    if (l != null && l.isNotEmpty) {
      final short = l.split('-').first; // te-IN -> te
      if (short != _lang) {
        _lang = short;
        widget.link.prefs.setString('child_lang', short);
      }
    }
  }

  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final s = widget.stage;
    final k = e.logicalKey;
    if (s.scene == SceneName.twoChoice) {
      if (k == LogicalKeyboardKey.arrowLeft) s.moveFocus(-1);
      if (k == LogicalKeyboardKey.arrowRight) s.moveFocus(1);
      if (k == LogicalKeyboardKey.select ||
          k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter ||
          k == LogicalKeyboardKey.gameButtonA) {
        final ch = s.choices;
        if (ch != null && ch.isNotEmpty) widget.link.sendTap(ch[s.choiceFocus]);
      }
      return true;
    }
    if (k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.backspace) {
      if (s.scene == SceneName.pairing || s.scene == SceneName.waiting) {
        _askReset();
        return true;
      }
    }
    return false;
  }

  Future<void> _askReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reset pairing?'),
        content: const Text('Every phone will need the code again.'),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(c, false), child: const Text('No')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok == true) await widget.link.resetPairing();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.pBg,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: (_, e) => _onKey(e) ? KeyEventResult.handled : KeyEventResult.ignored,
        // Start animation over the app: at launch and each time a phone connects.
        child: SplashGate(
          key: ValueKey(_splashGen),
          image: const AssetImage('assets/splash.webp'),
          lang: _lang,
          welcomeBack: _openedBefore || _splashGen > 0,
          child: ListenableBuilder(
            listenable: Listenable.merge([widget.link, widget.stage]),
            builder: (context, _) {
              final l = widget.link, scene = widget.stage.scene;
              // Web TV: with no phone, the code is shown instead of the idle scenes (a phone needs it to find the TV).
              final idle = scene == SceneName.waiting || scene == SceneName.goodnight;
              final showPairing =
                  scene == SceneName.pairing || (l.showCode && !l.hasPhone) || (l.viaRelay && !l.hasPhone && idle);
              if (showPairing) return PairingView(link: widget.link);
              return Stage(
                  model: widget.stage,
                  friend: widget.friend,
                  words: widget.words,
                  onTap: widget.link.sendTap,
                  pages3d: widget.pages3d);
            },
          ),
        ),
      ),
    );
  }
}
