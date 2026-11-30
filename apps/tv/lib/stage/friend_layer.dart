// The friend on the stage. With 3D pages: the speaking friend (the cue's
// actor, else the lead) stands big in a WebView with a name tag; at most two
// friends' WebViews stay alive (the other one Offstage and paused) so switching
// speakers does not reload a page. If the WebViews' renderer dies (Android) every
// kept page is made again, at most twice a minute; after that the friend is drawn
// in 2D. Stage reacts, pauses and goodnight set the friend's
// mood, and a spoken cue makes the friend talk for its length. The base mood
// is sent again every [kKeepAwake] so a page does not fall asleep on the TV.
// The remote turns, zooms and greets the friend ([FriendRemote]). Without 3D
// pages (or for a friend with no page) the 2D renderer draws as before.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import '../ui/tv_theme.dart';
import 'friend_3d_view.dart';
import 'scenes.dart';
import 'stage.dart';
import 'stage_layout.dart';
import 'stage_model.dart';
import 'webview_guard.dart';

/// Key of the 3D view for friend [id] (used by tests).
ValueKey<String> friend3dKey(String id) => ValueKey('friend3d-$id');

/// Key of the slot holding friend [id]'s kept view, so a kept view keeps its page while others
/// come and go. [generation] counts the times the pages were made again after their renderer died.
ValueKey<String> friend3dSlotKey(String id, int generation) => ValueKey('slot-$id@$generation');

/// How often the base mood is sent again (a page sleeps when no mood comes).
const kKeepAwake = Duration(seconds: 15);

/// Remote keys for the friend shown in 3D (main.dart). Each call returns
/// false when no 3D friend is shown (the key is then left to the app).
class FriendRemote {
  _FriendLayerState? _layer;

  FriendMoods? get _shown {
    final l = _layer;
    final id = l?._shown;
    return l == null || id == null ? null : l._moodsFor(id);
  }

  /// Turns the friend a step (+1 / -1).
  bool turnBy(int steps) {
    final f = _shown;
    f?.turnBy(steps);
    return f != null;
  }

  /// Zooms the friend in (> 1) or out (< 1).
  bool zoom(double factor) {
    final f = _shown;
    f?.zoom(factor);
    return f != null;
  }

  /// The friend waves hello and says its voice line.
  bool hello() => _layer?._hello() ?? false;
}

class FriendLayer extends StatefulWidget {
  final StageModel model;
  final FriendRenderer friend;

  /// Friend ids that have a bundled 3D page; empty = 2D stage.
  final Set<String> pages3d;
  final StageLayout layout;

  /// Remote keys for the shown friend (optional).
  final FriendRemote? remote;
  const FriendLayer(
      {super.key, required this.model, required this.friend, required this.pages3d, required this.layout, this.remote});

  @override
  State<FriendLayer> createState() => _FriendLayerState();
}

class _FriendLayerState extends State<FriendLayer> {
  /// Friends whose WebView is alive, in the order they were first shown (at most two).
  final List<String> _kept = [];
  String? _lastShown;
  final Map<String, FriendMoods> _moods = {};

  /// Pages made again after their (shared) renderer died, and whether 3D was given up (drawn in 2D).
  int _generation = 0;
  bool _no3d = false;
  final ReloadBudget _reloads = ReloadBudget();

  ReactEvent? _seenReact;
  String _base = 'neutral';
  Timer? _calm;
  Timer? _talkTimer;
  String? _talkKey;
  Timer? _awake;

  StageModel get _m => widget.model;

  @override
  void initState() {
    super.initState();
    _seenReact = _m.react;
    _base = _baseMood();
    _m.addListener(_onModel);
    _scheduleTalk();
    _awake = Timer.periodic(kKeepAwake, (_) => _keepAwake());
    widget.remote?._layer = this;
  }

  @override
  void didUpdateWidget(FriendLayer old) {
    super.didUpdateWidget(old);
    if (old.model != widget.model) {
      old.model.removeListener(_onModel);
      widget.model.addListener(_onModel);
    }
    if (old.remote != widget.remote) {
      if (old.remote?._layer == this) old.remote?._layer = null;
      widget.remote?._layer = this;
    }
  }

  @override
  void dispose() {
    _m.removeListener(_onModel);
    _calm?.cancel();
    _talkTimer?.cancel();
    _awake?.cancel();
    if (widget.remote?._layer == this) widget.remote?._layer = null;
    super.dispose();
  }

  /// The friend drawn in 3D now, or null.
  String? get _shown {
    final s = _m.speaker;
    return s != null && !_no3d && widget.pages3d.contains(s) ? s : null;
  }

  /// All kept WebViews share one renderer: when one made in [generation] reports it died, every
  /// kept page is made again (or, after [ReloadBudget.perMinute] in a minute, drawn in 2D).
  void _rendererGone(int generation) {
    if (!mounted || generation != _generation || _no3d) return;
    setState(() {
      if (_reloads.take()) {
        _generation++;
      } else {
        _no3d = true;
        _kept.clear();
      }
    });
  }

  FriendMoods _moodsFor(String id) => _moods.putIfAbsent(id, () => FriendMoods()..last = _base);

  String _baseMood() => _m.paused || _m.scene == SceneName.goodnight ? 'sleepy' : 'neutral';

  void _onModel() {
    if (widget.pages3d.isEmpty) return;
    final base = _baseMood();
    if (base != _base) {
      _base = base;
      _calm?.cancel();
      for (final id in _kept) {
        _moodsFor(id).play(base);
      }
    }
    final r = _m.react;
    if (r != null && !identical(r, _seenReact)) {
      _seenReact = r;
      final mood = moodForReact(r.kind);
      final who = _shown;
      if (mood != null && who != null && _base != 'sleepy') {
        _moodsFor(who).play(mood);
        _calm?.cancel();
        _calm = Timer(const Duration(milliseconds: 2400), () => _moodsFor(who).play(_base));
      }
    }
    _scheduleTalk();
  }

  /// Sends the base mood again (not while a react or hello plays; the page
  /// ignores it mid-gesture).
  void _keepAwake() {
    if (widget.pages3d.isEmpty || (_calm?.isActive ?? false)) return;
    for (final id in _kept) {
      _moodsFor(id).play(_base);
    }
  }

  /// Remote OK: the shown friend waves hello and says its voice line, then calms down.
  bool _hello() {
    final who = _shown;
    if (who == null) return false;
    final f = _moodsFor(who)..play('hello');
    f.say();
    _calm?.cancel();
    _calm = Timer(const Duration(milliseconds: 2400), () => f.play(_base));
    return true;
  }

  /// Talks once per cue (again when cue.started moves its start), for the cue's length.
  void _scheduleTalk() {
    if (widget.pages3d.isEmpty) return;
    final c = _m.cue;
    if (c == null || _m.paused || c.done) {
      _talkTimer?.cancel();
      _talkKey = null;
      return;
    }
    final key = '${c.cueId}@${c.at}';
    if (key == _talkKey) return;
    _talkKey = key;
    _talkTimer?.cancel();
    final wait = c.at - _m.nowMs;
    final ms = c.durMs > 0 ? c.durMs - (wait < 0 ? -wait : 0) : 3000;
    if (ms <= 0) return;
    void go() {
      final who = _shown;
      if (who != null) _moodsFor(who).talk(ms / 1000);
    }

    if (wait <= 0) {
      go();
    } else {
      _talkTimer = Timer(Duration(milliseconds: wait), go);
    }
  }

  String _name(String id) => _m.registry.byId(id)?.name(_m.lang) ?? kPrototype3dNames[id] ?? '';

  @override
  Widget build(BuildContext context) {
    final l = widget.layout;
    Widget child;
    if (widget.pages3d.isEmpty) {
      child = FriendGroup(model: _m, friend: widget.friend);
    } else {
      final shown = _shown;
      if (shown != null && !_kept.contains(shown)) {
        if (_kept.length >= 2) _kept.remove(_kept.firstWhere((id) => id != _lastShown));
        _kept.add(shown);
      }
      if (shown != null) _lastShown = shown;
      final speaker = _m.speaker;
      final name = shown == null ? '' : _name(shown);
      final generation = _generation;
      child = Stack(fit: StackFit.expand, children: [
        for (final id in _kept)
          Offstage(
            key: friend3dSlotKey(id, generation),
            offstage: id != shown,
            child: Friend3dView(
              key: friend3dKey(id),
              friendId: id,
              moods: _moodsFor(id),
              paused: id != shown,
              onRendererGone: () => _rendererGone(generation),
            ),
          ),
        if (shown == null && speaker != null) widget.friend.build(context, _m, speaker),
        if (name.isNotEmpty && l.scene != SceneName.goodnight)
          Align(
            alignment: l.isLesson ? Alignment.bottomLeft : Alignment.bottomCenter,
            child: StatusPill(name, key: const ValueKey('friend-name'), scale: l.s),
          ),
      ]);
    }
    if (l.scene == SceneName.goodnight) {
      // a cream window in the night, so the friend's page is not a bright box
      child = Container(
        decoration: BoxDecoration(color: C.pBg, borderRadius: BorderRadius.circular(l.friend.shortestSide / 2)),
        clipBehavior: Clip.antiAlias,
        padding: EdgeInsets.all(l.friend.shortestSide * 0.06),
        child: child,
      );
    }
    return child;
  }
}
