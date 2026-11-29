// Chikuu TV look: the phone kid side's warm palette (apps/phone/lib/app/theme.dart),
// sized for a TV seen from across the room. The one file in the TV app that
// may hold colour literals. Sizes are given for a 1920x1080 screen and scaled
// with [tvScale], so the same layout fits 1280x720 or a 960x540 TV.
import 'package:flutter/material.dart';

abstract final class C {
  static const pBg = Color(0xFFFFF8EE); // canvas cream (also the 3D pages' background)
  static const pCard = Color(0xFFFFFFFF);
  static const pInk = Color(0xFF3A2A1C);
  static const pMute = Color(0xFF7A6956);
  static const pLine = Color(0xFFEFE4D3); // warm biscuit outline
  static const pAmber = Color(0xFF904D00);
  static const pAmberSoft = Color(0xFFFFEADB);
  static const orange = Color(0xFFE8892B);
  static const orangeDeep = Color(0xFFC96E1A);
  static const green = Color(0xFF4E9A51);
  static const greenSoft = Color(0xFFE8F4E6);
  static const biscuit = Color(0xFFF5ECE0);
  static const danger = Color(0xFFBA1A1A);
  static const tvDark = Color(0xFF3D2D1F);
  static const sun = Color(0xFFF2B84B);
  static const leaf = Color(0xFF4E9A51);
  static const sky = Color(0xFF9CCFE0);
  static const grape = Color(0xFF8E6BB5);
  static const pink = Color(0xFFD9765B);
  static const shadow = Color(0x143A2A1C); // warm ink, soft
}

/// Size factor against a 1920x1080 screen (the smaller of width and height).
double tvScale(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return scaleFor(s);
}

double scaleFor(Size s) {
  final f = (s.width / 1920) < (s.height / 1080) ? s.width / 1920 : s.height / 1080;
  return f <= 0 ? 1 : f;
}

/// The phone uses Quicksand / Nunito Sans through google_fonts, which loads
/// fonts over the network; the TV stays offline, so it uses the system font
/// with the same weights and the Indic fallbacks.
const _indicFallback = ['Noto Sans Telugu', 'Noto Sans Kannada', 'Noto Sans Devanagari'];

/// Heading text; [size] is for a 1080p screen, times [scale].
TextStyle headStyle({double size = 48, double scale = 1, FontWeight weight = FontWeight.w800, Color color = C.pInk}) =>
    TextStyle(fontSize: size * scale, fontWeight: weight, color: color, height: 1.2, fontFamilyFallback: _indicFallback);

/// Body text; [size] is for a 1080p screen, times [scale].
TextStyle bodyStyle({double size = 32, double scale = 1, FontWeight weight = FontWeight.w600, Color color = C.pInk}) =>
    TextStyle(fontSize: size * scale, fontWeight: weight, color: color, height: 1.3, fontFamilyFallback: _indicFallback);

const ambientShadow = [BoxShadow(color: C.shadow, blurRadius: 32, offset: Offset(0, 8))];

/// White rounded card with the biscuit outline and a soft shadow.
BoxDecoration cardBox({Color color = C.pCard, double radius = 36, Color line = C.pLine, double lineWidth = 3, bool shadow = true}) =>
    BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: line, width: lineWidth),
      boxShadow: shadow ? ambientShadow : null,
    );

/// Rounded name tag (the friend's name under the friend).
class StatusPill extends StatelessWidget {
  final String text;
  final double scale;
  final Color fg;
  final Color bg;
  const StatusPill(this.text, {super.key, this.scale = 1, this.fg = C.pInk, this.bg = C.biscuit});
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 28 * scale, vertical: 10 * scale),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(28 * scale), boxShadow: ambientShadow),
        child: Text(text, maxLines: 1, style: headStyle(size: 36, scale: scale, color: fg)),
      );
}

ThemeData tvTheme() => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: C.orange).copyWith(primary: C.orange, surface: C.pBg, onSurface: C.pInk),
      scaffoldBackgroundColor: C.pBg,
    );
