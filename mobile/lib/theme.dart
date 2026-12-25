import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

// The website's colours (frontend/tailwind.config.ts).
const canvas = Color(0xff0b1210), surface = Color(0xff101916);
const neutral200 = Color(0xffd3ddd4), neutral300 = Color(0xffb5c4ba), neutral400 = Color(0xff9aad9f);
const neutral500 = Color(0xff829589), neutral600 = Color(0xff62776a), neutral700 = Color(0xff394b42);
const neutral800 = Color(0xff26382e), neutral900 = Color(0xff15211b), neutral950 = Color(0xff101916);
const brand300 = Color(0xff8ce9cb), brand400 = Color(0xff75e2c0), brand500 = Color(0xff52cda7);
const brand600 = Color(0xff27866b), brand950 = Color(0xff102d24);
const accent300 = Color(0xff93c5fd), accent500 = Color(0xff3b82f6), accent600 = Color(0xff2563eb);
const accent950 = Color(0xff172554);
const danger300 = Color(0xfffca5a5), danger400 = Color(0xfff87171), danger500 = Color(0xffef4444);
const warning300 = Color(0xfffcd34d), warning400 = Color(0xfffbbf24), warning500 = Color(0xfff59e0b);
const info400 = Color(0xff38bdf8), info500 = Color(0xff0ea5e9);

/// Headings and other words that carry the brand.
TextStyle display(double size, {FontWeight weight = FontWeight.w700, Color color = Colors.white, double? height}) =>
    TextStyle(
      fontFamily: 'Space Grotesk',
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height ?? 1.25,
      letterSpacing: size * -.035,
    );

TextStyle text(double size, {FontWeight weight = FontWeight.w400, Color color = Colors.white, double height = 1.4}) =>
    TextStyle(fontSize: size, fontWeight: weight, color: color, height: height);

/// Light status bar icons, and no grey bar behind the system's own buttons.
const systemBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.light,
  systemNavigationBarContrastEnforced: false,
);

final theme = () {
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(6),
    borderSide: BorderSide(color: color),
  );
  return ThemeData(
    colorScheme: const ColorScheme.dark(
      primary: brand400,
      onPrimary: Colors.black,
      secondary: accent500,
      surface: surface,
      onSurface: Colors.white,
      onSurfaceVariant: neutral400,
      error: danger400,
    ),
    scaffoldBackgroundColor: canvas,
    fontFamily: 'DM Sans',
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: brand400,
      selectionColor: Color(0x6627866b),
      selectionHandleColor: brand400,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: neutral900,
      hintStyle: text(14, color: neutral500),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      enabledBorder: border(neutral700),
      disabledBorder: border(neutral800),
      focusedBorder: border(brand400),
      errorBorder: border(danger500),
      focusedErrorBorder: border(danger500),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: PredictiveBackPageTransitionsBuilder()},
    ),
  );
}();
