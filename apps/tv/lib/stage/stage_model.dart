// What the stage shows. The link server writes it from packets; any stage
// renderer (the 2D one now, a 3D one later) only reads it.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';

class ActiveCue {
  final String cueId;
  final String actor;
  int at; // TV clock ms; moved by cue.started
  final int durMs;
  final String? pose;
  final Caption? caption;
  bool done = false;
  int? doneAtMs;
  ActiveCue(this.cueId, this.actor, this.at, this.durMs, this.pose, this.caption);
}

class ReactEvent {
  final String kind;
  final int atMs;
  const ReactEvent(this.kind, this.atMs);
}

class StageModel extends ChangeNotifier {
  /// TV monotonic clock (ms since launch). Cue times use this clock.
  final Stopwatch clock = Stopwatch()..start();
  int get nowMs => clock.elapsedMilliseconds;

  StageModel({this.registry = const FriendRegistry([]), this.guests = const {}});

  /// Friends outside the registry that are still shown when they speak (the
  /// 3D friends with a bundled page, see main.dart).
  final Set<String> guests;

  /// The friends (names, art). Starts as the bundled `characters.json`; the
  /// phone replaces it with a `friends` packet after pairing ([setRegistry]).
  FriendRegistry registry;

  String scene = SceneName.pairing;

  /// The cast as the phone sent it. What the stage draws is [actors].
  List<String> cast = const [];
  String? look;

  /// The lesson's title from the phone, shown in the title band.
  String? title;
  String? cardShow;
  String cardMode = 'one';
  List<String>? choices;
  int choiceFocus = 0;
  ActiveCue? cue;
  Caption? caption;
  bool listening = false;
  double level = 0;
  ReactEvent? react;
  bool paused = false;
  final List<String> shownCards = []; // for the summary board
  bool linked = false;

  void apply(Packet p) {
    switch (p) {
      case Scene():
        scene = p.scene;
        cast = p.cast;
        look = p.look;
        title = p.title;
        if (p.scene == SceneName.tvRoom || p.scene == SceneName.card) choices = null;
      case Cue():
        cue = ActiveCue(p.cueId, p.actor, p.at, p.durMs, p.pose, p.caption);
        caption = p.caption;
        if (p.card != null) _showCard(p.card!);
      case CueStarted():
        if (cue?.cueId == p.cueId) cue!.at = p.at;
      case LineDone():
        if (cue?.cueId == p.cueId) {
          cue!.done = true;
          cue!.doneAtMs = nowMs;
        }
      case Card():
        cardMode = p.mode;
        choices = p.choices;
        choiceFocus = 0;
        if (p.show != null) {
          _showCard(p.show!);
        } else {
          cardShow = null;
        }
        if (p.mode == 'two') scene = SceneName.twoChoice;
      case Listen():
        listening = p.on;
        if (!p.on) level = 0;
      case Level():
        level = p.v;
      case React():
        react = ReactEvent(p.kind, nowMs);
      case Snapshot():
        scene = p.scene;
        cast = p.cast;
        look = p.look;
        title = p.title;
        paused = p.paused;
        caption = p.caption;
        final c = p.card;
        if (c != null) {
          cardMode = c.mode;
          choices = c.choices;
          cardShow = c.show;
        }
        final q = p.cue;
        if (q != null) cue = ActiveCue(q.cueId, q.actor, q.at, q.durMs, q.pose, q.caption);
      case Pause():
        paused = true;
        cue = null;
      case Resume():
        paused = false;
      case End():
        listening = false;
        cue = null;
      default:
        return;
    }
    notifyListeners();
  }

  /// A `friends` packet from the phone. An empty list keeps the current
  /// (bundled) registry.
  void setRegistry(FriendRegistry r) {
    if (r.isEmpty) return;
    registry = r;
    notifyListeners();
  }

  /// Friend ids on stage, in registry order. A cast naming two or more known
  /// friends is used as given; otherwise (the usual one-friend cast) every
  /// registry friend is shown.
  List<String> get actors {
    final known = [for (final id in cast) if (registry.byId(id) != null) id];
    if (known.length >= 2) return known;
    if (registry.isEmpty) return cast;
    return [for (final f in registry.friends) f.id];
  }

  /// Who is talking (drawn in front): the cue's actor when it is on stage or
  /// a [guests] friend, else the registry lead.
  String? get speaker {
    final a = actors;
    final c = cue?.actor;
    if (c != null && (a.contains(c) || guests.contains(c))) return c;
    final lead = registry.lead?.id;
    if (lead != null && a.contains(lead)) return lead;
    return a.isEmpty ? null : a.first;
  }

  /// Language for names and captions on screen.
  String get lang => caption?.lang ?? 'en';

  /// [mouthTimeMs] for [actor] only when it is the speaker.
  double? mouthTimeFor(String actor) => actor == speaker ? mouthTimeMs() : null;

  /// Art pose keys in `characters.json`.
  static const poseKeys = {'neutral', 'happy', 'thinking', 'surprised', 'cheer', 'wave', 'sleep'};

  /// The art pose key for [actor] now; `neutral` when nothing applies.
  String poseFor(String actor) {
    if (scene == SceneName.goodnight) return 'sleep';
    final r = react;
    if (r != null && nowMs - r.atMs < 1400) {
      switch (r.kind) {
        case ReactKind.cheer || ReactKind.giggle:
          return 'cheer';
        case ReactKind.think:
          return 'thinking';
        case ReactKind.gasp:
          return 'surprised';
        case ReactKind.nod:
          return 'happy';
      }
    }
    final p = cue?.pose;
    if (p != null && mouthTimeFor(actor) != null && poseKeys.contains(p)) return p;
    return 'neutral';
  }

  void _showCard(String id) {
    cardShow = id;
    if (!shownCards.contains(id)) shownCards.add(id);
  }

  void setScene(String s) {
    if (scene == s) return;
    scene = s;
    if (s == SceneName.pairing || s == SceneName.waiting || s == SceneName.goodnight) {
      cue = null;
      listening = false;
    }
    notifyListeners();
  }

  void newSession() {
    shownCards.clear();
    cardShow = null;
    choices = null;
    caption = null;
  }

  void moveFocus(int d) {
    final c = choices;
    if (c == null || c.isEmpty) return;
    choiceFocus = (choiceFocus + d) % c.length;
    if (choiceFocus < 0) choiceFocus += c.length;
    notifyListeners();
  }

  /// Mouth time per LLD 4.3: the mouth leads the voice by 40 ms. Returns
  /// null when no line is being spoken.
  double? mouthTimeMs() {
    final c = cue;
    if (c == null || paused) return null;
    final m = nowMs - (c.at - 40);
    if (m < 0) return null;
    if (c.done && nowMs - (c.doneAtMs ?? 0) > 80) return null;
    if (m >= c.durMs && !c.done) return null;
    return m.toDouble();
  }
}
