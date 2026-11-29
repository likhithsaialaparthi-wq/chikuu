// Stand-ins for library pictures that are not drawn or photographed yet
// (studio/stand_ins.py builds assets/library/stand_ins.json from the packs).
// Kinds: letter, number, clock, colour (drawn here), photo (a near real photo),
// emoji (with an optional count: "eight diyas" shows 8).
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';

class StandIn {
  final String? letter, clock, colour, photo, emoji;
  final int? number, count;

  /// Coin or note values, drawn each with its number (e.g. [5, 2, 1]).
  final List<int> coins, notes;
  const StandIn(
      {this.letter,
      this.number,
      this.clock,
      this.colour,
      this.photo,
      this.emoji,
      this.count,
      this.coins = const [],
      this.notes = const []});

  factory StandIn.fromJson(Map<String, dynamic> j) => StandIn(
        letter: j['letter'] as String?,
        number: (j['number'] as num?)?.toInt(),
        clock: j['clock'] as String?,
        colour: j['colour'] as String?,
        photo: j['photo'] as String?,
        emoji: j['emoji'] as String?,
        count: (j['count'] as num?)?.toInt(),
        coins: [for (final v in (j['coins'] as List? ?? const [])) (v as num).toInt()],
        notes: [for (final v in (j['notes'] as List? ?? const [])) (v as num).toInt()],
      );
}

class StandIns {
  final Map<String, StandIn> byId;
  StandIns(this.byId);

  /// Set once in main(); null = no stand-ins (plain placeholders).
  static StandIns? instance;

  factory StandIns.parse(String json) => StandIns({
        for (final e in (jsonDecode(json) as Map<String, dynamic>).entries)
          e.key: StandIn.fromJson(e.value as Map<String, dynamic>),
      });

  static Future<void> load() async {
    try {
      instance = StandIns.parse(await rootBundle.loadString('assets/library/stand_ins.json'));
    } catch (_) {
      instance = null; // no table: placeholders as before
    }
  }

  /// Image id of a library path such as `images/graphic/cow.webp`.
  static String idOf(String path) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  StandIn? forPath(String? path) => path == null ? null : byId[idOf(path)];
}

/// Colour names used by colour cards.
const Map<String, Color> kStandInColours = {
  'red': Colors.red,
  'yellow': Colors.yellow,
  'green': Colors.green,
  'blue': Colors.blue,
  'orange': Colors.orange,
  'white': Colors.white,
  'black': Colors.black,
  'brown': Colors.brown,
  'grey': Colors.grey,
  'pink': Colors.pink,
  'purple': Colors.purple,
};

/// Draws a non-photo stand-in, filling the space it is given (a soft card).
class StandInPicture extends StatelessWidget {
  final StandIn s;
  final double? size;
  const StandInPicture(this.s, {super.key, this.size});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = size ?? (box.hasBoundedWidth ? box.maxWidth : 140.0);
        final h = size ?? (box.hasBoundedHeight ? box.maxHeight : math.min(w, 140.0));
        final side = math.min(w, h);
        final colour = s.colour == null ? null : kStandInColours[s.colour];
        return Container(
          width: w,
          height: h,
          alignment: Alignment.center,
          padding: EdgeInsets.all(side * 0.08),
          decoration: BoxDecoration(
            color: colour ?? C.biscuit,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: C.pLine),
          ),
          child: colour != null ? null : _body(side),
        );
      });

  Widget _body(double side) {
    if (s.letter != null || s.number != null) {
      return FittedBox(
        child: Text(s.letter ?? '${s.number}', style: headStyle(size: side * 0.6, color: C.orange)),
      );
    }
    if (s.clock != null) {
      return SizedBox.square(dimension: side * 0.84, child: CustomPaint(painter: _ClockPainter(s.clock!)));
    }
    if (s.coins.isNotEmpty || s.notes.isNotEmpty) return _money(side);
    final e = s.emoji ?? '⭐';
    final n = (s.count ?? 1).clamp(1, 20);
    if (n == 1) return FittedBox(child: Text(e, style: TextStyle(fontSize: side * 0.6)));
    // n things in rows of up to 5 (ten-frames read easily), sized to fit
    final perRow = n <= 5 ? n : 5;
    final rows = (n / perRow).ceil();
    final cell = math.min(side * 0.84 / perRow, side * 0.84 / rows);
    return Wrap(
      alignment: WrapAlignment.center,
      runAlignment: WrapAlignment.center,
      children: [
        for (var i = 0; i < n; i++)
          SizedBox.square(dimension: cell, child: FittedBox(child: Text(e, style: TextStyle(fontSize: cell * 0.8)))),
      ],
    );
  }
}

extension on StandInPicture {
  /// Coins: gold circles with the value; notes: green notes with ₹ and the value.
  Widget _money(double side) {
    final items = [for (final v in s.coins) (v, false), for (final v in s.notes) (v, true)];
    final perRow = items.length <= 3 ? items.length : (items.length <= 6 ? 3 : 5);
    final cell = side * 0.84 / perRow;
    return Wrap(alignment: WrapAlignment.center, runAlignment: WrapAlignment.center, children: [
      for (final (v, note) in items)
        Padding(
          padding: EdgeInsets.all(cell * 0.05),
          child: Container(
            width: note ? cell * 0.9 : cell * 0.82,
            height: note ? cell * 0.5 : cell * 0.82,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: note ? C.greenSoft : C.sun,
              shape: note ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: note ? BorderRadius.circular(cell * 0.06) : null,
              border: Border.all(color: note ? C.green : C.orangeDeep, width: cell * 0.04),
            ),
            child: Padding(
              padding: EdgeInsets.all(cell * 0.1),
              child: FittedBox(child: Text(note ? '₹$v' : '$v', style: headStyle(size: cell * 0.4, color: C.pInk))),
            ),
          ),
        ),
    ]);
  }
}

class _ClockPainter extends CustomPainter {
  final String time; // "H:MM"
  _ClockPainter(this.time);

  @override
  void paint(Canvas canvas, Size size) {
    final parts = time.split(':');
    final h = int.tryParse(parts.first) ?? 12, m = int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0;
    final c = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = Colors.white);
    canvas.drawCircle(c, r, Paint()
      ..color = C.orange
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07);
    for (var i = 1; i <= 12; i++) {
      final a = i * math.pi / 6 - math.pi / 2;
      final tp = TextPainter(
        text: TextSpan(text: '$i', style: headStyle(size: r * 0.2, color: C.pInk)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c + Offset(math.cos(a), math.sin(a)) * r * 0.78 - Offset(tp.width / 2, tp.height / 2));
    }
    void hand(double turns, double len, double width) {
      final a = turns * 2 * math.pi - math.pi / 2;
      canvas.drawLine(c, c + Offset(math.cos(a), math.sin(a)) * len, Paint()
        ..color = C.pInk
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round);
    }

    hand(((h % 12) + m / 60) / 12, r * 0.45, r * 0.09); // hour
    hand(m / 60, r * 0.68, r * 0.06); // minute
    canvas.drawCircle(c, r * 0.06, Paint()..color = C.orange);
  }

  @override
  bool shouldRepaint(_ClockPainter old) => old.time != time;
}
