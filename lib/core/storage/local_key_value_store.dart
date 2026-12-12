import 'package:shared_preferences/shared_preferences.dart';

abstract interface class LocalKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
  Future<void> clearWasfaData();
}

abstract interface class AtomicLocalKeyValueStore
    implements LocalKeyValueStore {
  Future<void> update(String key, String? Function(String? current) transform);
}

class SharedPreferencesLocalKeyValueStore implements LocalKeyValueStore {
  SharedPreferencesLocalKeyValueStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  @override
  Future<String?> read(String key) => _preferences.getString(key);

  @override
  Future<void> write(String key, String value) =>
      _preferences.setString(key, value);

  @override
  Future<void> remove(String key) => _preferences.remove(key);

  @override
  Future<void> clearWasfaData() async {
    final keys = await _preferences.getKeys();
    await _preferences.clear(
      allowList: keys
          .where(
            (key) =>
                (key.startsWith('wasfa.') &&
                    !key.startsWith('wasfa.account.') &&
                    key != 'wasfa.activeAccount.v1') ||
                key.startsWith('local_overdue_notified:'),
          )
          .toSet(),
    );
  }
}
