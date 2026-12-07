import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../spaced_repetition/domain/fsrs_models.dart';

class AppSettingsState {
  const AppSettingsState({
    this.localeCode,
    this.themeMode = ThemeMode.system,
    this.desiredRetention = 0.90,
    this.maximumIntervalDays = 36500,
  });

  /// `null` means follow system locale; `'ar'` or `'en'` overrides it.
  final String? localeCode;
  final ThemeMode themeMode;
  final double desiredRetention;
  final int maximumIntervalDays;

  Locale? get locale => localeCode == null ? null : Locale(localeCode!);

  FsrsConfig toFsrsConfig() {
    return FsrsConfig(
      desiredRetention: desiredRetention,
      maximumIntervalDays: maximumIntervalDays,
    );
  }

  AppSettingsState copyWith({
    String? localeCode,
    bool clearLocale = false,
    ThemeMode? themeMode,
    double? desiredRetention,
    int? maximumIntervalDays,
  }) {
    return AppSettingsState(
      localeCode: clearLocale ? null : (localeCode ?? this.localeCode),
      themeMode: themeMode ?? this.themeMode,
      desiredRetention: desiredRetention ?? this.desiredRetention,
      maximumIntervalDays: maximumIntervalDays ?? this.maximumIntervalDays,
    );
  }
}

/// Persists language, theme, and FSRS settings locally (FR-SET-01..05).
class SettingsRepository {
  SettingsRepository(this._prefs);

  final SharedPreferences _prefs;

  static const _kLocaleKey = 'pref_locale';
  static const _kThemeKey = 'pref_theme_mode';
  static const _kRetentionKey = 'pref_fsrs_retention';
  static const _kMaxIntervalKey = 'pref_fsrs_max_interval';

  AppSettingsState load() {
    final locale = _prefs.getString(_kLocaleKey);
    final themeStr = _prefs.getString(_kThemeKey);
    final retention = _prefs.getDouble(_kRetentionKey) ?? 0.90;
    final maxInterval = _prefs.getInt(_kMaxIntervalKey) ?? 36500;

    final themeMode = switch (themeStr) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    return AppSettingsState(
      localeCode: (locale == 'ar' || locale == 'en') ? locale : null,
      themeMode: themeMode,
      desiredRetention: retention.clamp(0.75, 0.97),
      maximumIntervalDays: maxInterval.clamp(30, 36500),
    );
  }

  Future<void> saveLocaleCode(String? code) async {
    if (code == null) {
      await _prefs.remove(_kLocaleKey);
    } else {
      await _prefs.setString(_kLocaleKey, code);
    }
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final val = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs.setString(_kThemeKey, val);
  }

  Future<void> saveFsrsSettings({
    required double desiredRetention,
    required int maximumIntervalDays,
  }) async {
    await _prefs.setDouble(_kRetentionKey, desiredRetention.clamp(0.75, 0.97));
    await _prefs.setInt(_kMaxIntervalKey, maximumIntervalDays.clamp(30, 36500));
  }
}
