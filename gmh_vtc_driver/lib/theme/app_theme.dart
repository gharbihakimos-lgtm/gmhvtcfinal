import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

extension ThemeContext on BuildContext {
  ColorScheme get scheme => Theme.of(this).colorScheme;
  Color get bg => Theme.of(this).scaffoldBackgroundColor;
  Color get surface => scheme.surface;
  Color get primary => scheme.primary;
  Color get textPrimary => scheme.onSurface;
  Color get textSecondary => scheme.onSurfaceVariant;
  Color get divider => Theme.of(this).dividerColor;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get success => AppTheme.success;
  Color get warning => AppTheme.warning;
  Color get info => AppTheme.info;
  Color get online => AppTheme.online;
  Color get offline => AppTheme.offline;
}

class AppTheme {
  // Common Constants
  static const double radiusSm = 12.0;
  static const double radiusMd = 20.0;
  static const double radiusLg = 24.0;
  static const double radiusXl = 32.0;

  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color info = Color(0xFF3B82F6);
  static const Color online = Color(0xFF2ECA7F);
  static const Color offline = Color(0xFFEF4444);

  // ─── PREMIUM DARK THEME (True Black & Gold/Platinum) ───
  static ThemeData get darkTheme {
    const bg = Color(0xFF000000); // True OLED Black
    const surface = Color(0xFF0F0F13); // Deep Charcoal
    const primary = Color(0xFFE5C158); // Luxury Gold
    const textPrimary = Color(0xFFF8F9FA);
    const textSecondary = Color(0xFFA0A5B1);

    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      textTheme: GoogleFonts.outfitTextTheme(ThemeData.dark().textTheme).copyWith(
        displayLarge: GoogleFonts.cinzel(color: textPrimary, fontWeight: FontWeight.bold),
        displayMedium: GoogleFonts.cinzel(color: textPrimary, fontWeight: FontWeight.bold),
      ),
      colorScheme: const ColorScheme.dark(
        surface: surface,
        primary: primary,
        secondary: Color(0xFFE2E8F0),
        onSurface: textPrimary,
        onSurfaceVariant: textSecondary,
      ),
      dividerColor: const Color(0xFF1E1E24),
      useMaterial3: true,
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: Color(0xFF1E1E24), width: 1.0),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.black,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSm)),
          padding: const EdgeInsets.symmetric(vertical: 16),
          textStyle: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16, letterSpacing: 0.5),
        ),
      ),
    );
  }

  // ─── PREMIUM LIGHT THEME (Pearl White & Carbon) ───
  static ThemeData get lightTheme {
    const bg = Color(0xFFFAFAFA);
    const surface = Colors.white;
    const primary = Color(0xFF111111); // Carbon Black
    const textPrimary = Color(0xFF111111);
    const textSecondary = Color(0xFF6B7280);

    return ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: bg,
      textTheme: GoogleFonts.outfitTextTheme(ThemeData.light().textTheme).copyWith(
        displayLarge: GoogleFonts.cinzel(color: textPrimary, fontWeight: FontWeight.bold),
        displayMedium: GoogleFonts.cinzel(color: textPrimary, fontWeight: FontWeight.bold),
      ),
      colorScheme: const ColorScheme.light(
        surface: surface,
        primary: primary,
        secondary: Color(0xFFD4AF37), // Accent Gold
        onSurface: textPrimary,
        onSurfaceVariant: textSecondary,
      ),
      dividerColor: const Color(0xFFE5E7EB),
      useMaterial3: true,
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: Color(0xFFE5E7EB), width: 1.0),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSm)),
          padding: const EdgeInsets.symmetric(vertical: 16),
          textStyle: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16, letterSpacing: 0.5),
        ),
      ),
    );
  }

  // Gradient helper for Primary actions
  static LinearGradient getPrimaryGradient(BuildContext context) {
    if (context.isDark) {
      return const LinearGradient(
        colors: [Color(0xFFF3D573), Color(0xFFC49F38)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    }
    return const LinearGradient(
      colors: [Color(0xFF2E2E2E), Color(0xFF000000)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }
}

// ─── PREMIUM GLASSMORPHISM WIDGET ───
class GlassContainer extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final bool border;
  
  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = AppTheme.radiusMd,
    this.padding,
    this.border = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: isDark 
              ? Colors.black.withValues(alpha: 0.4) 
              : Colors.white.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(borderRadius),
            border: border ? Border.all(
              color: isDark 
                ? Colors.white.withValues(alpha: 0.1) 
                : Colors.black.withValues(alpha: 0.05),
              width: 1.5,
            ) : null,
          ),
          child: child,
        ),
      ),
    );
  }
}
