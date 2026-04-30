// ============================================================================
//  Root Widget: AegisMeshApp
//  Layer: Presentation
//
//  Defines the MaterialApp configuration: theme, routes, and the initial
//  screen (onboarding on first launch, dashboard thereafter).
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screens/splash_screen.dart';

/// Root widget of the Aegis Mesh application.
///
/// Uses [ConsumerWidget] so it can access Riverpod providers for theme
/// customisation and initial route determination.
class AegisMeshApp extends ConsumerWidget {
  const AegisMeshApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Aegis Mesh',
      debugShowCheckedModeBanner: false,

      // ── Theme ─────────────────────────────────────────────────────────────
      themeMode: ThemeMode.dark,
      darkTheme: _buildDarkTheme(),
      theme: _buildDarkTheme(), // Only dark theme for disaster scenarios

      // ── Initial Route ─────────────────────────────────────────────────────
      // SplashScreen handles first-launch detection and routes to either
      // OnboardingScreen or DashboardScreen.
      home: const SplashScreen(),
    );
  }

  ThemeData _buildDarkTheme() {
    const seedColor = Color(0xFFFF4444); // Rescue red — the brand colour

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF0A0A0F),
      cardTheme: const CardThemeData(
        color: Color(0xFF141420),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: Color(0xFF2A2A3A), width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0A0A0F),
        elevation: 0,
        centerTitle: false,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: seedColor,
          foregroundColor: Colors.white,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            letterSpacing: 0.5,
          ),
        ),
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: 48,
        ),
        titleLarge: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        bodyMedium: TextStyle(color: Color(0xFFCCCCDD)),
        labelSmall: TextStyle(color: Color(0xFF8888AA), letterSpacing: 1.2),
      ),
    );
  }
}
