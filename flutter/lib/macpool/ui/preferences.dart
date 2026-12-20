import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Brightness;

import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/state/state.dart';

import 'strings.dart';

// The UI's own preferences (language, appearance), kept in the non-secret
// store. They belong to this computer, not to the account: signing out
// keeps them.

/// The language setting: the system's, or one of the UI languages.
enum LanguageChoice {
  system,
  zh,
  en;

  static LanguageChoice of(MacPoolLanguage l) =>
      l == MacPoolLanguage.zh ? zh : en;
}

/// The appearance setting.
enum AppearanceChoice { system, light, dark }

/// Language and appearance, persisted under [storageKey] in a [CacheStore].
///
/// [load] reads the stored values once; a value changed before it finishes
/// wins over the stored one. Every change is written at once, one write
/// after another; a store that fails is ignored (the value stays for this
/// run).
class MacPoolPreferences extends ChangeNotifier {
  MacPoolPreferences({
    this.store,
    LanguageChoice language = LanguageChoice.system,
    AppearanceChoice appearance = AppearanceChoice.system,
  })  : _language = language,
        _appearance = appearance;

  static const storageKey = 'macpool.ui_preferences';
  static const _formatVersion = 1;

  /// Null: kept in memory only.
  final CacheStore? store;

  LanguageChoice _language;
  AppearanceChoice _appearance;
  bool _languageSet = false;
  bool _appearanceSet = false;
  bool _disposed = false;
  Future<void> _tail = Future.value();

  LanguageChoice get language => _language;
  AppearanceChoice get appearance => _appearance;

  /// The UI language for [platformLocale] (the system's).
  MacPoolLanguage languageFor(Locale? platformLocale) => switch (_language) {
        LanguageChoice.zh => MacPoolLanguage.zh,
        LanguageChoice.en => MacPoolLanguage.en,
        LanguageChoice.system => MacPoolLanguage.fromLocale(platformLocale),
      };

  /// The brightness for [platform] (the system's).
  Brightness brightnessFor(Brightness platform) => switch (_appearance) {
        AppearanceChoice.light => Brightness.light,
        AppearanceChoice.dark => Brightness.dark,
        AppearanceChoice.system => platform,
      };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Reads the stored values. Values not stored, unreadable or changed
  /// meanwhile stay as they are.
  Future<void> load() async {
    final s = store;
    if (s == null) return;
    String? raw;
    try {
      raw = await s.read(storageKey);
    } catch (_) {
      return;
    }
    if (raw == null || _disposed) return;
    Map<String, dynamic> json;
    try {
      final v = jsonDecode(raw);
      if (v is! Map<String, dynamic> || v['version'] != _formatVersion) return;
      json = v;
    } on FormatException {
      return;
    }
    var changed = false;
    final l = _byName(LanguageChoice.values, json['language']);
    if (l != null && !_languageSet && l != _language) {
      _language = l;
      changed = true;
    }
    final a = _byName(AppearanceChoice.values, json['appearance']);
    if (a != null && !_appearanceSet && a != _appearance) {
      _appearance = a;
      changed = true;
    }
    if (changed) _notify();
  }

  static T? _byName<T extends Enum>(List<T> values, Object? name) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return null;
  }

  Future<void> setLanguage(LanguageChoice value) {
    _languageSet = true;
    if (value == _language) return _tail;
    _language = value;
    _notify();
    return _save();
  }

  Future<void> setAppearance(AppearanceChoice value) {
    _appearanceSet = true;
    if (value == _appearance) return _tail;
    _appearance = value;
    _notify();
    return _save();
  }

  Future<void> _save() {
    final s = store;
    if (s == null) return _tail;
    final raw = jsonEncode({
      'version': _formatVersion,
      'language': _language.name,
      'appearance': _appearance.name,
    });
    return _tail = _tail.then((_) async {
      try {
        await s.write(storageKey, raw);
      } catch (_) {
        // The value stays in memory for this run.
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  String toString() =>
      'MacPoolPreferences(${_language.name}, ${_appearance.name})';
}
