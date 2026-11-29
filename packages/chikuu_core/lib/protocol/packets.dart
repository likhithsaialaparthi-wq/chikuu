// Phone <-> TV packet types (LLD section 2.2).
//
// Every packet is a plain value object with a JSON body. The envelope
// ({v, t, id, body}) is added by codec.dart.

import '../content/friends.dart';

/// Who a packet is about on stage.
typedef Actor = String;

sealed class Packet {
  const Packet();

  /// The `t` field of the envelope.
  String get type;

  /// The `body` object.
  Map<String, Object?> toBody();

  /// Builds a packet from `t` and `body`. Returns null for unknown types.
  /// Throws [FormatException] when the body is malformed.
  static Packet? fromBody(String t, Map<String, Object?> b) {
    final f = _decoders[t];
    return f?.call(b);
  }

  static final Map<String, Packet Function(Map<String, Object?>)> _decoders = {
    Hello.t: Hello.fromBody,
    Welcome.t: Welcome.fromBody,
    PairRequired.t: (_) => const PairRequired(),
    Pair.t: Pair.fromBody,
    PairOk.t: PairOk.fromBody,
    PairFail.t: PairFail.fromBody,
    Unpair.t: (_) => const Unpair(),
    ClockPing.t: ClockPing.fromBody,
    ClockReply.t: ClockReply.fromBody,
    PacksNeed.t: PacksNeed.fromBody,
    PacksReady.t: PacksReady.fromBody,
    Scene.t: Scene.fromBody,
    Cue.t: Cue.fromBody,
    CueStarted.t: CueStarted.fromBody,
    LineDone.t: LineDone.fromBody,
    Card.t: Card.fromBody,
    Listen.t: Listen.fromBody,
    Level.t: Level.fromBody,
    React.t: React.fromBody,
    Tap.t: Tap.fromBody,
    Snapshot.t: Snapshot.fromBody,
    Pause.t: (_) => const Pause(),
    Resume.t: (_) => const Resume(),
    End.t: End.fromBody,
    Beat.t: (_) => const Beat(),
    ErrorPacket.t: ErrorPacket.fromBody,
    Friends.t: Friends.fromBody,
  };

  /// All known packet type names.
  static Iterable<String> get knownTypes => _decoders.keys;
}

// ---- body helpers -------------------------------------------------------

T _req<T>(Map<String, Object?> b, String k) {
  final v = b[k];
  if (v is T) return v;
  if (T == double && v is num) return v.toDouble() as T;
  if (T == int && v is num && v == v.roundToDouble()) return v.toInt() as T;
  throw FormatException('field "$k" missing or not $T');
}

T? _opt<T>(Map<String, Object?> b, String k) {
  final v = b[k];
  if (v == null) return null;
  return _req<T>(b, k);
}

Map<String, Object?> _clean(Map<String, Object?> m) =>
    Map.of(m)..removeWhere((_, v) => v == null);

class PackRef {
  final String pack;
  final int version;
  const PackRef(this.pack, this.version);
  Map<String, Object?> toJson() => {'pack': pack, 'version': version};
  static PackRef fromJson(Object? o) {
    if (o is! Map) throw const FormatException('pack ref');
    final m = o.cast<String, Object?>();
    return PackRef(_req<String>(m, 'pack'), _req<int>(m, 'version'));
  }

  @override
  bool operator ==(Object other) =>
      other is PackRef && other.pack == pack && other.version == version;
  @override
  int get hashCode => Object.hash(pack, version);
}

List<PackRef> _packs(Map<String, Object?> b, String k) =>
    (_req<List>(b, k)).map(PackRef.fromJson).toList();

// ---- packets --------------------------------------------------------------

class Hello extends Packet {
  static const t = 'hello';
  final String app;
  final int proto;
  final String? token;
  final String phoneId;
  const Hello({this.app = 'phone', this.proto = 1, this.token, required this.phoneId});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() =>
      _clean({'app': app, 'proto': proto, 'token': token, 'phoneId': phoneId});
  static Hello fromBody(Map<String, Object?> b) => Hello(
      app: _req<String>(b, 'app'),
      proto: _req<int>(b, 'proto'),
      token: _opt<String>(b, 'token'),
      phoneId: _req<String>(b, 'phoneId'));
}

class Welcome extends Packet {
  static const t = 'welcome';
  final String tvId, tvName, bootId;
  final List<PackRef> packs;
  final int screenW, screenH;
  const Welcome(
      {required this.tvId,
      required this.tvName,
      required this.bootId,
      this.packs = const [],
      this.screenW = 1920,
      this.screenH = 1080});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {
        'tvId': tvId,
        'tvName': tvName,
        'bootId': bootId,
        'packs': packs.map((p) => p.toJson()).toList(),
        'screen': {'w': screenW, 'h': screenH},
      };
  static Welcome fromBody(Map<String, Object?> b) {
    final s = (_req<Map>(b, 'screen')).cast<String, Object?>();
    return Welcome(
        tvId: _req<String>(b, 'tvId'),
        tvName: _req<String>(b, 'tvName'),
        bootId: _req<String>(b, 'bootId'),
        packs: _packs(b, 'packs'),
        screenW: _req<int>(s, 'w'),
        screenH: _req<int>(s, 'h'));
  }
}

class PairRequired extends Packet {
  static const t = 'pair.required';
  const PairRequired();
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {};
}

class Pair extends Packet {
  static const t = 'pair';
  final String code;
  const Pair(this.code);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'code': code};
  static Pair fromBody(Map<String, Object?> b) => Pair(_req<String>(b, 'code'));
}

class PairOk extends Packet {
  static const t = 'pair.ok';
  final String token;
  const PairOk(this.token);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'token': token};
  static PairOk fromBody(Map<String, Object?> b) => PairOk(_req<String>(b, 'token'));
}

class PairFail extends Packet {
  static const t = 'pair.fail';
  final int triesLeft, cooldownSec;
  const PairFail({required this.triesLeft, required this.cooldownSec});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'triesLeft': triesLeft, 'cooldownSec': cooldownSec};
  static PairFail fromBody(Map<String, Object?> b) => PairFail(
      triesLeft: _req<int>(b, 'triesLeft'), cooldownSec: _req<int>(b, 'cooldownSec'));
}

class Unpair extends Packet {
  static const t = 'unpair';
  const Unpair();
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {};
}

class ClockPing extends Packet {
  static const t = 'clock';
  final int t0;
  const ClockPing(this.t0);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'t0': t0};
  static ClockPing fromBody(Map<String, Object?> b) => ClockPing(_req<int>(b, 't0'));
}

class ClockReply extends Packet {
  static const t = 'clock.r';
  final int t0, tv;
  const ClockReply(this.t0, this.tv);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'t0': t0, 'tv': tv};
  static ClockReply fromBody(Map<String, Object?> b) =>
      ClockReply(_req<int>(b, 't0'), _req<int>(b, 'tv'));
}

class PacksNeed extends Packet {
  static const t = 'packs.need';
  final List<PackRef> packs;
  const PacksNeed(this.packs);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'packs': packs.map((p) => p.toJson()).toList()};
  static PacksNeed fromBody(Map<String, Object?> b) => PacksNeed(_packs(b, 'packs'));
}

class PacksReady extends Packet {
  static const t = 'packs.ready';
  final List<PackRef> packs, missing;
  const PacksReady(this.packs, {this.missing = const []});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {
        'packs': packs.map((p) => p.toJson()).toList(),
        'missing': missing.map((p) => p.toJson()).toList(),
      };
  static PacksReady fromBody(Map<String, Object?> b) => PacksReady(_packs(b, 'packs'),
      missing: b['missing'] == null ? const [] : _packs(b, 'missing'));
}

/// Scene names (LLD 2.2).
abstract final class SceneName {
  static const pairing = 'pairing',
      waiting = 'waiting',
      tvRoom = 'tv-room',
      card = 'card',
      twoChoice = 'two-choice',
      summary = 'summary',
      goodnight = 'goodnight';
  static const all = {pairing, waiting, tvRoom, card, twoChoice, summary, goodnight};
}

class Scene extends Packet {
  static const t = 'scene';
  final String scene;
  final List<Actor> cast;
  final String? look;

  /// What the lesson is about (e.g. "Animals · Fruits"), shown in the TV's title band.
  final String? title;
  const Scene(this.scene, {this.cast = const ['surya'], this.look, this.title});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => _clean({'scene': scene, 'cast': cast, 'look': look, 'title': title});
  static Scene fromBody(Map<String, Object?> b) {
    final s = _req<String>(b, 'scene');
    if (!SceneName.all.contains(s)) throw FormatException('unknown scene $s');
    return Scene(s,
        cast: (_req<List>(b, 'cast')).cast<String>(), look: _opt<String>(b, 'look'), title: _opt<String>(b, 'title'));
  }
}

class Caption {
  final String text, lang;
  const Caption(this.text, this.lang);
  Map<String, Object?> toJson() => {'text': text, 'lang': lang};
  static Caption? fromJson(Object? o) {
    if (o == null) return null;
    if (o is! Map) throw const FormatException('caption');
    final m = o.cast<String, Object?>();
    return Caption(_req<String>(m, 'text'), _req<String>(m, 'lang'));
  }
}

class Cue extends Packet {
  static const t = 'cue';
  final String cueId;
  final Actor actor;
  final String lineId;
  final int at, durMs;
  final String? pose, face, card;
  final Caption? caption;
  const Cue(
      {required this.cueId,
      required this.actor,
      required this.lineId,
      required this.at,
      required this.durMs,
      this.pose,
      this.face,
      this.caption,
      this.card});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => _clean({
        'cueId': cueId,
        'actor': actor,
        'lineId': lineId,
        'at': at,
        'durMs': durMs,
        'pose': pose,
        'face': face,
        'caption': caption?.toJson(),
        'card': card,
      });
  static Cue fromBody(Map<String, Object?> b) => Cue(
      cueId: _req<String>(b, 'cueId'),
      actor: _req<String>(b, 'actor'),
      lineId: _req<String>(b, 'lineId'),
      at: _req<int>(b, 'at'),
      durMs: _req<int>(b, 'durMs'),
      pose: _opt<String>(b, 'pose'),
      face: _opt<String>(b, 'face'),
      caption: Caption.fromJson(b['caption']),
      card: _opt<String>(b, 'card'));
}

class CueStarted extends Packet {
  static const t = 'cue.started';
  final String cueId;
  final int at;
  const CueStarted(this.cueId, this.at);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'cueId': cueId, 'at': at};
  static CueStarted fromBody(Map<String, Object?> b) =>
      CueStarted(_req<String>(b, 'cueId'), _req<int>(b, 'at'));
}

class LineDone extends Packet {
  static const t = 'line.done';
  final String cueId;
  const LineDone(this.cueId);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'cueId': cueId};
  static LineDone fromBody(Map<String, Object?> b) => LineDone(_req<String>(b, 'cueId'));
}

class Card extends Packet {
  static const t = 'card';
  final String? show;
  final String mode; // "one" | "two"
  final List<String>? choices;
  const Card({this.show, this.mode = 'one', this.choices});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {
        'show': show,
        'mode': mode,
        if (choices != null) 'choices': choices,
      };
  static Card fromBody(Map<String, Object?> b) {
    final mode = _req<String>(b, 'mode');
    if (mode != 'one' && mode != 'two') throw FormatException('card mode $mode');
    final ch = b['choices'];
    return Card(
        show: _opt<String>(b, 'show'),
        mode: mode,
        choices: ch == null ? null : (ch as List).cast<String>());
  }
}

class Listen extends Packet {
  static const t = 'listen';
  final bool on;
  final Actor who;
  const Listen(this.on, {this.who = 'surya'});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'on': on, 'who': who};
  static Listen fromBody(Map<String, Object?> b) =>
      Listen(_req<bool>(b, 'on'), who: _req<String>(b, 'who'));
}

class Level extends Packet {
  static const t = 'level';
  final double v;
  const Level(this.v);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'v': v};
  static Level fromBody(Map<String, Object?> b) {
    final v = _req<double>(b, 'v');
    if (v < 0 || v > 1) throw const FormatException('level out of range');
    return Level(v);
  }
}

abstract final class ReactKind {
  static const cheer = 'cheer', giggle = 'giggle', nod = 'nod', gasp = 'gasp', think = 'think', yawn = 'yawn';
  static const all = {cheer, giggle, nod, gasp, think, yawn};
}

class React extends Packet {
  static const t = 'react';
  final Actor actor;
  final String kind;
  const React(this.kind, {this.actor = 'surya'});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'actor': actor, 'kind': kind};
  static React fromBody(Map<String, Object?> b) {
    final k = _req<String>(b, 'kind');
    if (!ReactKind.all.contains(k)) throw FormatException('react kind $k');
    return React(k, actor: _req<String>(b, 'actor'));
  }
}

class Tap extends Packet {
  static const t = 'tap';
  final String wordId;
  const Tap(this.wordId);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'wordId': wordId};
  static Tap fromBody(Map<String, Object?> b) => Tap(_req<String>(b, 'wordId'));
}

class Snapshot extends Packet {
  static const t = 'snapshot';
  final String scene;
  final List<Actor> cast;
  final String? look;
  final Card? card;
  final Caption? caption;
  final bool paused;
  final Cue? cue;
  final String? title;
  const Snapshot(
      {required this.scene,
      this.cast = const ['surya'],
      this.look,
      this.title,
      this.card,
      this.caption,
      this.paused = false,
      this.cue});
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => _clean({
        'scene': scene,
        'cast': cast,
        'look': look,
        'title': title,
        'card': card?.toBody(),
        'caption': caption?.toJson(),
        'paused': paused,
        'cue': cue?.toBody(),
      });
  static Snapshot fromBody(Map<String, Object?> b) => Snapshot(
      scene: _req<String>(b, 'scene'),
      cast: (_req<List>(b, 'cast')).cast<String>(),
      look: _opt<String>(b, 'look'),
      title: _opt<String>(b, 'title'),
      card: b['card'] == null ? null : Card.fromBody((b['card'] as Map).cast()),
      caption: Caption.fromJson(b['caption']),
      paused: _req<bool>(b, 'paused'),
      cue: b['cue'] == null ? null : Cue.fromBody((b['cue'] as Map).cast()));
}

class Pause extends Packet {
  static const t = 'pause';
  const Pause();
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {};
}

class Resume extends Packet {
  static const t = 'resume';
  const Resume();
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {};
}

class End extends Packet {
  static const t = 'end';
  final String reason; // done | timeUp | parent
  const End(this.reason);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'reason': reason};
  static End fromBody(Map<String, Object?> b) {
    final r = _req<String>(b, 'reason');
    if (!{'done', 'timeUp', 'parent'}.contains(r)) throw FormatException('end reason $r');
    return End(r);
  }
}

class Beat extends Packet {
  static const t = 'beat';
  const Beat();
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {};
}

class ErrorPacket extends Packet {
  static const t = 'error';
  final String code, msg;
  const ErrorPacket(this.code, this.msg);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'code': code, 'msg': msg};
  static ErrorPacket fromBody(Map<String, Object?> b) =>
      ErrorPacket(_req<String>(b, 'code'), _req<String>(b, 'msg'));
}

/// Phone -> TV after `welcome`: the friend registry (ids, names, art keys),
/// so the TV draws whichever friends the phone's library names. A TV that
/// never gets one uses its bundled copy of characters.json.
class Friends extends Packet {
  static const t = 'friends';
  final FriendRegistry registry;
  const Friends(this.registry);
  @override
  String get type => t;
  @override
  Map<String, Object?> toBody() => {'friends': registry.toLinkJson()};
  static Friends fromBody(Map<String, Object?> b) {
    if (b['friends'] is! List) throw const FormatException('field "friends" missing or not List');
    return Friends(FriendRegistry.fromJson(b['friends']));
  }
}
