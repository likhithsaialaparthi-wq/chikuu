// Colours from 03-screens.html.
import 'package:flutter/material.dart';

abstract final class C {
  // parent screens
  static const pBg = Color(0xFFF6F4EF);
  static const pCard = Color(0xFFFFFFFF);
  static const pInk = Color(0xFF1F2A37);
  static const pMute = Color(0xFF667085);
  static const pLine = Color(0xFFE5E1D8);
  static const pTeal = Color(0xFF1F6F65);
  static const pTealSoft = Color(0xFFE3F1EE);
  static const pAmber = Color(0xFFB54708);
  static const pAmberSoft = Color(0xFFFEF0C7);
  // child screens
  static const kidInk = Color(0xFF2B1B4A);
  static const mango = Color(0xFFFF8A1F);
  static const sun = Color(0xFFFFC83D);
  static const leaf = Color(0xFF3BB273);
  static const sky = Color(0xFF8ED8FF);
  static const grape = Color(0xFF7B5CFF);
  static const pink = Color(0xFFFF6FA3);
}

ThemeData parentTheme() => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: C.pTeal, surface: C.pBg),
      scaffoldBackgroundColor: C.pBg,
      useMaterial3: true,
      appBarTheme: const AppBarTheme(backgroundColor: C.pBg, foregroundColor: C.pInk, elevation: 0),
      cardTheme: CardThemeData(
        color: C.pCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: C.pLine),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: C.pTeal,
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
    );
