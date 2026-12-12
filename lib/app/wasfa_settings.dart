import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/storage/local_key_value_store.dart';

enum WasfaTextSize {
  balanced(1),
  large(1.5),
  extraLarge(2);

  const WasfaTextSize(this.scale);

  final double scale;
}

class WasfaSettings extends ChangeNotifier {
  // ignore: prefer_initializing_formals, preserve the public parameter name.
  WasfaSettings({LocalKeyValueStore? storage}) : _storage = storage;

  static const _storageKey = 'wasfa.settings.v1';

  final LocalKeyValueStore? _storage;
  Locale _locale = const Locale('ar', 'EG');
  ThemeMode _themeMode = ThemeMode.light;
  WasfaTextSize _textSize = WasfaTextSize.balanced;
  bool _highContrast = false;
  Future<void> _saveQueue = Future.value();

  Locale get locale => _locale;
  ThemeMode get themeMode => _themeMode;
  WasfaTextSize get textSize => _textSize;
  bool get highContrast => _highContrast;

  Future<void> restore() async {
    final saved = await _storage?.read(_storageKey);
    if (saved == null || saved.isEmpty) return;
    final decoded = jsonDecode(saved);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Saved display settings are invalid.');
    }

    final language = decoded['languageCode'];
    final theme = decoded['themeMode'];
    final textSize = decoded['textSize'];
    final highContrast = decoded['highContrast'];
    if (language is! String ||
        !const {'ar', 'en'}.contains(language) ||
        theme is! String ||
        !const {'light', 'dark'}.contains(theme) ||
        textSize is! int ||
        textSize < 0 ||
        textSize >= WasfaTextSize.values.length ||
        highContrast is! bool) {
      throw const FormatException('Saved display settings are invalid.');
    }

    _locale = language == 'ar' ? const Locale('ar', 'EG') : const Locale('en');
    _themeMode = theme == 'dark' ? ThemeMode.dark : ThemeMode.light;
    _textSize = WasfaTextSize.values[textSize];
    _highContrast = highContrast;
    notifyListeners();
  }

  Future<void> reset({bool persist = true}) async {
    _locale = const Locale('ar', 'EG');
    _themeMode = ThemeMode.light;
    _textSize = WasfaTextSize.balanced;
    _highContrast = false;
    notifyListeners();
    if (persist) {
      _scheduleSave();
      await flushPersistence();
    }
  }

  Future<void> flushPersistence() => _saveQueue;

  void toggleLocale() {
    _locale = _locale.languageCode == 'ar'
        ? const Locale('en')
        : const Locale('ar', 'EG');
    notifyListeners();
    _scheduleSave();
  }

  void toggleTheme() {
    _themeMode = _themeMode == ThemeMode.light
        ? ThemeMode.dark
        : ThemeMode.light;
    notifyListeners();
    _scheduleSave();
  }

  void setLocale(Locale locale) {
    if (locale.languageCode == _locale.languageCode) return;
    _locale = locale;
    notifyListeners();
    _scheduleSave();
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    _scheduleSave();
  }

  void setTextSize(WasfaTextSize size) {
    if (_textSize == size) return;
    _textSize = size;
    notifyListeners();
    _scheduleSave();
  }

  void setHighContrast(bool value) {
    if (_highContrast == value) return;
    _highContrast = value;
    notifyListeners();
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveQueue = _saveQueue.then((_) => _save()).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa settings persistence',
        ),
      );
    });
    unawaited(_saveQueue);
  }

  Future<void> _save() async {
    final storage = _storage;
    if (storage == null) return;
    await storage.write(
      _storageKey,
      jsonEncode({
        'languageCode': _locale.languageCode,
        'themeMode': _themeMode == ThemeMode.dark ? 'dark' : 'light',
        'textSize': _textSize.index,
        'highContrast': _highContrast,
      }),
    );
  }
}

class WasfaSettingsScope extends InheritedNotifier<WasfaSettings> {
  const WasfaSettingsScope({
    required WasfaSettings settings,
    required super.child,
    super.key,
  }) : super(notifier: settings);

  static WasfaSettings of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<WasfaSettingsScope>();
    if (scope?.notifier case final settings?) return settings;
    throw StateError('WasfaSettingsScope is missing from the widget tree.');
  }
}
