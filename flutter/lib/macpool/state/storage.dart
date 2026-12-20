// Storage interfaces for the state layer, with in-memory implementations.
// Real implementations (system keychain, app support directory) are added
// with the platform work.

/// Storage for secrets: the bearer token and machine connection details.
///
/// Implementations must keep values in the system's secure storage and must
/// never log them. Nothing secret is written anywhere else.
abstract class SecretStore {
  /// The value stored under [key], or null.
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  /// Removes [key]; does nothing when it is not set.
  Future<void> delete(String key);
}

/// Storage for data that is not secret: cached lists without their
/// passwords, the last account summary, timestamps, the last client config.
abstract class CacheStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

/// [SecretStore] that keeps values in memory, for tests and as a stand-in
/// until the platform implementation exists. Values are lost on exit.
class InMemorySecretStore implements SecretStore {
  final Map<String, String> _values = {};

  /// The keys currently set. Never exposes the values.
  Iterable<String> get keys => _values.keys;

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  String toString() => 'InMemorySecretStore(${_values.length} entries)';
}

/// [CacheStore] that keeps values in memory.
class InMemoryCacheStore implements CacheStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  String toString() => 'InMemoryCacheStore(${values.length} entries)';
}
