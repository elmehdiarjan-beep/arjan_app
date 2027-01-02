import 'package:flutter/material.dart';

/// نفس نظام الألوان الاحترافي لتطبيق التدبير الإداري لضمان تطابق الهوية البصرية
/// في الوضعين الليلي والفاتح.
class TeacherThemeHelper {
  TeacherThemeHelper._();

  static bool isLight(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light;

  static LinearGradient pageGradient(BuildContext context) {
    if (isLight(context)) {
      return const LinearGradient(
        colors: [Color(0xFFE0ECFF), Color(0xFFF3F4F6)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );
    }
    return const LinearGradient(
      colors: [Color(0xFF1E1B4B), Color(0xFF111827)],
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
    );
  }

  static Color surface(BuildContext context) =>
      isLight(context) ? Colors.white : const Color(0xFF1F2937);

  static Color surfaceAlt(BuildContext context) =>
      isLight(context) ? const Color(0xFFF8FAFC) : const Color(0xFF111827);

  static Color cardMuted(BuildContext context) =>
      isLight(context) ? const Color(0xFFF1F5F9) : const Color(0xFF374151);

  static Color textPrimary(BuildContext context) =>
      isLight(context) ? const Color(0xFF111827) : Colors.white;

  static Color textSecondary(BuildContext context) =>
      isLight(context) ? const Color(0xFF475569) : Colors.white70;

  static Color accentTitle(BuildContext context) =>
      isLight(context) ? const Color(0xFFB45309) : const Color(0xFFFDE047);

  static Color accentLink(BuildContext context) =>
      isLight(context) ? const Color(0xFF0369A1) : const Color(0xFF38BDF8);

  static Color accentSubLink(BuildContext context) =>
      isLight(context) ? const Color(0xFF1D4ED8) : const Color(0xFF93C5FD);

  static Color border(BuildContext context) =>
      isLight(context) ? const Color(0xFFCBD5E1) : const Color(0xFF374151);
}
