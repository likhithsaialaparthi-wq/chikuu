// Chikuu parent look: "Warm Organic Studio" (design/stitch/warm_organic_studio/DESIGN.md).
// Reusable pieces for every parent screen: class C (colours), cardBox(),
// ambientShadow, labelStyle(), headStyle(), bodyStyle(), StatusPill, BigButton, parentTheme().
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class C {
  // parent screens (old names kept, repointed to the warm palette)
  static const pBg = Color(0xFFFFF8EE); // canvas cream
  static const pCard = Color(0xFFFFFFFF);
  static const pInk = Color(0xFF3A2A1C);
  static const pMute = Color(0xFF7A6956);
  static const pLine = Color(0xFFEFE4D3); // warm biscuit outline
  static const pTeal = Color(0xFFE8892B); // main action colour (now Surya orange)
  static const pTealSoft = Color(0xFFF5ECE0); // active biscuit fill
  static const pAmber = Color(0xFF904D00);
  static const pAmberSoft = Color(0xFFFFEADB);
  // new design tokens
  static const orange = Color(0xFFE8892B);
  static const orangePressed = Color(0xFFD47A22);
  static const orangeDeep = Color(0xFFC96E1A); // bottom edge of the big button
  static const green = Color(0xFF4E9A51);
  static const greenSoft = Color(0xFFE8F4E6);
  static const biscuit = Color(0xFFF5ECE0);
  static const danger = Color(0xFFBA1A1A);
  static const dangerSoft = Color(0xFFFDEEEC);
  static const tvDark = Color(0xFF3D2D1F);
  // child screens
  static const kidInk = Color(0xFF3A2A1C);
  static const mango = Color(0xFFE8892B);
  static const sun = Color(0xFFF2B84B);
  static const leaf = Color(0xFF4E9A51);
  static const sky = Color(0xFF9CCFE0);
  static const grape = Color(0xFF8E6BB5);
  static const pink = Color(0xFFD9765B);
}

/// Warm ink ambient shadow from DESIGN.md (0 4px 16px rgba(58,42,28,.05)).
const ambientShadow = [
  BoxShadow(color: Color(0x0D3A2A1C), blurRadius: 16, offset: Offset(0, 4)),
];

const _indicFallback = ['Noto Sans Telugu', 'Noto Sans Kannada', 'Noto Sans Devanagari'];

/// Quicksand and Nunito Sans are bundled in assets/fonts (OFL, the weights
/// the app uses): never fetched from the internet at run time.
void _bundledFontsOnly() => GoogleFonts.config.allowRuntimeFetching = false;

TextStyle _quick(double size, FontWeight w, {Color color = C.pInk, double? height}) {
  _bundledFontsOnly();
  return GoogleFonts.quicksand(fontSize: size, fontWeight: w, color: color, height: height)
      .copyWith(fontFamilyFallback: _indicFallback);
}

TextStyle _nunito(double size, FontWeight w, {Color color = C.pInk, double? height}) {
  _bundledFontsOnly();
  return GoogleFonts.nunitoSans(fontSize: size, fontWeight: w, color: color, height: height)
      .copyWith(fontFamilyFallback: _indicFallback);
}

/// Heading text (Quicksand).
TextStyle headStyle({double size = 24, FontWeight weight = FontWeight.w700, Color color = C.pInk}) =>
    _quick(size, weight, color: color, height: 1.25);

/// Body text (Nunito Sans).
TextStyle bodyStyle({double size = 16, FontWeight weight = FontWeight.w500, Color color = C.pInk}) =>
    _nunito(size, weight, color: color, height: 1.4);

/// Small caps-ish section label ("NICKNAME").
TextStyle labelStyle({Color color = C.pMute}) =>
    _nunito(13, FontWeight.w600, color: color).copyWith(letterSpacing: 0.8);

/// White rounded card with biscuit outline and ambient shadow.
BoxDecoration cardBox({Color color = C.pCard, double radius = 22, bool shadow = true}) => BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: C.pLine, width: 1.5),
      boxShadow: shadow ? ambientShadow : null,
    );

/// Small rounded status badge (e.g. "Ready", "Required").
class StatusPill extends StatelessWidget {
  final String text;
  final Color fg;
  final Color bg;
  const StatusPill(this.text, {super.key, this.fg = C.green, this.bg = C.greenSoft});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: bodyStyle(size: 13, weight: FontWeight.w700, color: fg)),
      );
}

/// The big orange primary button with a darker bottom edge.
class BigButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  const BigButton({super.key, required this.label, this.icon, required this.onPressed});
  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onPressed,
        child: Container(
          height: 60,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? C.orange : C.pLine,
            borderRadius: BorderRadius.circular(20),
            border: Border(bottom: BorderSide(color: on ? C.orangeDeep : C.pLine, width: 4)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: headStyle(size: 19, color: on ? Colors.white : C.pMute)),
            if (icon != null) ...[
              const SizedBox(width: 8),
              Icon(icon, color: on ? Colors.white : C.pMute, size: 24),
            ],
          ]),
        ),
      ),
    );
  }
}

ThemeData parentTheme() {
  _bundledFontsOnly();
  final scheme = ColorScheme.fromSeed(
    seedColor: C.orange,
    brightness: Brightness.light,
  ).copyWith(
    primary: C.orange,
    onPrimary: Colors.white,
    secondary: C.green,
    surface: C.pBg,
    onSurface: C.pInk,
    outline: C.pMute,
    outlineVariant: C.pLine,
    error: C.danger,
    surfaceContainerHighest: C.biscuit,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, scaffoldBackgroundColor: C.pBg);
  final text = GoogleFonts.nunitoSansTextTheme(base.textTheme)
      .apply(bodyColor: C.pInk, displayColor: C.pInk)
      .copyWith(
        titleLarge: _quick(22, FontWeight.w700),
        titleMedium: _quick(18, FontWeight.w700),
        headlineSmall: _quick(24, FontWeight.w700),
        labelLarge: _nunito(16, FontWeight.w700),
      );
  return base.copyWith(
    textTheme: text.apply(fontFamilyFallback: _indicFallback),
    appBarTheme: AppBarTheme(
      backgroundColor: C.pBg,
      foregroundColor: C.pInk,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: _quick(20, FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: C.pCard,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: C.pLine, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.orange,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        textStyle: _nunito(17, FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.pInk,
        backgroundColor: Colors.white,
        minimumSize: const Size(64, 56),
        side: const BorderSide(color: C.pLine, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        textStyle: _nunito(16, FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: C.pLine, width: 1.5)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: C.pLine, width: 1.5)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: C.orange, width: 2)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: C.biscuit,
      side: const BorderSide(color: C.pLine, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      labelStyle: _nunito(15, FontWeight.w600, color: C.pMute),
      checkmarkColor: C.orange,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? C.green : Colors.transparent),
      side: const BorderSide(color: C.pLine, width: 2),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.pLine)),
    ),
  );
}
