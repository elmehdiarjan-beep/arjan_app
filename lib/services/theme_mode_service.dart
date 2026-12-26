import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// إدارة الوضع الليلي والفاتح وحفظ التفضيل محلياً
class ThemeModeService {
  ThemeModeService._();

  static const String _prefsKey = 'arjan_theme_mode';
  static final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.dark);

  static bool get isDark => themeModeNotifier.value == ThemeMode.dark;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey) ?? 'dark';
      themeModeNotifier.value =
          saved == 'light' ? ThemeMode.light : ThemeMode.dark;
    } catch (_) {}
  }

  static Future<void> setMode(ThemeMode mode) async {
    themeModeNotifier.value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        mode == ThemeMode.light ? 'light' : 'dark',
      );
    } catch (_) {}
  }

  static Future<void> toggle() async {
    await setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }
}
