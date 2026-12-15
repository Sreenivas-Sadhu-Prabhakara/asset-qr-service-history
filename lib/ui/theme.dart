import 'package:flutter/material.dart';

import '../domain/history.dart';

/// The look of the app, built for one situation: a technician standing in a
/// plant room with a torch, phone in one hand, writing up a visit before they
/// forget it.
///
/// Large tap targets, strong contrast, and the warnings loud enough to read
/// over a running chiller, because this app's whole job is to say what a
/// record does not contain.
class AppTheme {
  AppTheme._();

  /// The one brand colour.
  static const Color accent = Color(0xFF0F766E);

  /// Something is wrong and a reader must see it.
  static const Color severeInk = Color(0xFF8A1C1C);

  /// Something weakens the record.
  static const Color warningInk = Color(0xFF8A5A1C);

  /// Nothing smaller than this is ever tapped.
  static const double tapTarget = 52;

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    );
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      // The bundled family. Named explicitly so the engine never decides to
      // fetch a font of its own.
      fontFamily: 'Roboto',
    );

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: base.textTheme.copyWith(
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontSize: 24,
          fontWeight: FontWeight.w700,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontSize: 21,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 16),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 15),
        labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 16),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(tapTarget),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(tapTarget),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 16,
        ),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide.none,
        ),
        labelStyle: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
      ),
      listTileTheme: const ListTileThemeData(minVerticalPadding: 12),
      dividerTheme: const DividerThemeData(space: 1, thickness: 1),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// The colour a finding is written in. Dark mode gets lighter inks so the
  /// warnings stay the loudest thing on the screen.
  static Color findingInk(FindingLevel level, ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return switch (level) {
      FindingLevel.severe => dark ? const Color(0xFFFF8A80) : severeInk,
      FindingLevel.warning => dark ? const Color(0xFFFFC777) : warningInk,
      FindingLevel.notice => scheme.onSurfaceVariant,
    };
  }
}
