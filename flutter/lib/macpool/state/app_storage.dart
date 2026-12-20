// What the state layer persists, and where: secrets in the SecretStore,
// everything else in the CacheStore. All operations run one after another,
// so that a write started before a sign-out cannot land after the sign-out
// has cleared the data.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/api/json.dart';

import 'codec.dart';
import 'storage.dart';

/// Keys used in the two stores.
abstract final class StorageKeys {
  /// Secret: the bearer token.
  static const token = 'macpool.token';

  /// Secret: connection details of the cached machines, by order id.
  static const machineAccess = 'macpool.machine_access';

  /// Cache: the last account summary.
  static const account = 'macpool.account';

  /// Cache: the last machine list (without `access`) and when it was read.
  static const machines = 'macpool.machines';

  /// Cache: the last client config. Not account data: kept on sign-out.
  static const clientConfig = 'macpool.client_config';

  /// Everything that belongs to the signed-in account.
  static const accountSecrets = [token, machineAccess];
  static const accountCache = [account, machines];
}

const _formatVersion = 1;

/// The machine list as last read successfully.
class CachedMachines {
  const CachedMachines({required this.orders, required this.savedAt});

  final List<Order> orders;

  /// When the list was read from the portal.
  final DateTime savedAt;

  @override
  String toString() => 'CachedMachines(${orders.length} orders, $savedAt)';
}

/// Typed access to the two stores.
///
/// [generation] increases on every [clearAccountData]. Writes of account data
/// take the generation their data was read under and are dropped when it is
/// no longer current, so data of a signed-out session is never written back.
///
/// Read failures of a store are treated as "nothing stored". Write failures
/// of cached data are ignored (the data stays in memory); a failure to write
/// the token is passed on to the caller.
class MacPoolStorage {
  MacPoolStorage({required this.secrets, required this.cache});

  final SecretStore secrets;
  final CacheStore cache;

  int _generation = 0;
  int get generation => _generation;

  Future<void> _tail = Future.value();

  Future<T> _serial<T>(Future<T> Function() op) {
    final done = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        done.complete(await op());
      } catch (e, s) {
        done.completeError(e, s);
      }
    });
    return done.future;
  }

  static Future<String?> _read(Future<String?> Function() read) async {
    try {
      return await read();
    } catch (_) {
      return null;
    }
  }

  static Future<void> _ignoreErrors(Future<void> Function() op) async {
    try {
      await op();
    } catch (_) {
      // Cached data stays in memory; nothing else to do.
    }
  }

  /// Removes the token, the machine details and the cached account data.
  /// [generation] increases at once, before the deletion runs.
  Future<void> clearAccountData() {
    _generation++;
    return _serial(() async {
      for (final k in StorageKeys.accountSecrets) {
        await _ignoreErrors(() => secrets.delete(k));
      }
      for (final k in StorageKeys.accountCache) {
        await _ignoreErrors(() => cache.delete(k));
      }
    });
  }

  // --- Token ---

  /// The stored token. Throws when the secret store cannot be read, so that
  /// the caller can tell "no token" from "cannot tell".
  Future<String?> readToken() => _serial(() => secrets.read(StorageKeys.token));

  /// Stores [token] unless [gen] is no longer current. Throws when the
  /// secret store fails.
  Future<void> writeToken(int gen, String token) => _serial(() async {
        if (gen != _generation) return;
        await secrets.write(StorageKeys.token, token);
      });

  // --- Account ---

  Future<Account?> readAccount() => _serial(() async {
        final raw = await _read(() => cache.read(StorageKeys.account));
        if (raw == null) return null;
        try {
          final json = asJsonMap(jsonDecode(raw), 'cached account');
          if (json['version'] != _formatVersion) return null;
          return Account.fromJson(json['account']);
        } on FormatException {
          return null;
        }
      });

  Future<void> writeAccount(int gen, Account account) => _serial(() async {
        if (gen != _generation) return;
        final raw = jsonEncode(
            {'version': _formatVersion, 'account': accountToJson(account)});
        await _ignoreErrors(() => cache.write(StorageKeys.account, raw));
      });

  // --- Machines ---

  /// The cached list with the connection details from the secret store put
  /// back. The orders are parsed by the API layer, so its rules apply as
  /// for a fresh list (e.g. an order on hold never exposes `access`).
  Future<CachedMachines?> readMachines() => _serial(() async {
        final raw = await _read(() => cache.read(StorageKeys.machines));
        if (raw == null) return null;
        try {
          final json = asJsonMap(jsonDecode(raw), 'cached machines');
          if (json['version'] != _formatVersion) return null;
          final savedAt = reqTime(json, 'saved_at');
          final access = await _readAccessMap();
          final orders = <Order>[];
          for (final o in asJsonList(json['orders'], 'cached orders')) {
            final order = Map<String, Object?>.of(asJsonMap(o, 'order'));
            final id = order['id'];
            order['access'] = id is String ? access[id] : null;
            orders.add(Order.fromJson(order));
          }
          return CachedMachines(
              orders: List.unmodifiable(orders), savedAt: savedAt);
        } on FormatException {
          return null;
        }
      });

  Future<Map<String, Object?>> _readAccessMap() async {
    final raw = await _read(() => secrets.read(StorageKeys.machineAccess));
    if (raw == null) return const {};
    try {
      final json = asJsonMap(jsonDecode(raw), 'cached access');
      if (json['version'] != _formatVersion) return const {};
      return asJsonMap(json['access'], 'cached access');
    } on FormatException {
      return const {};
    }
  }

  /// Stores [orders] read at [savedAt]: the orders without `access` in the
  /// cache store, and only the access the client may use now
  /// ([Order.usableAccess]) in the secret store. Access of orders that no
  /// longer have usable access is removed.
  Future<void> writeMachines(int gen, List<Order> orders, DateTime savedAt) =>
      _serial(() async {
        if (gen != _generation) return;
        final access = <String, Object?>{
          for (final o in orders)
            if (o.usableAccess != null) o.id: accessToJson(o.usableAccess!),
        };
        final list = jsonEncode({
          'version': _formatVersion,
          'saved_at': savedAt.toUtc().toIso8601String(),
          'orders': [for (final o in orders) orderToCacheJson(o)],
        });
        await _ignoreErrors(() async {
          if (access.isEmpty) {
            await secrets.delete(StorageKeys.machineAccess);
          } else {
            await secrets.write(StorageKeys.machineAccess,
                jsonEncode({'version': _formatVersion, 'access': access}));
          }
        });
        await _ignoreErrors(() => cache.write(StorageKeys.machines, list));
      });

  // --- Client config (not account data) ---

  Future<ClientConfig?> readClientConfig() => _serial(() async {
        final raw = await _read(() => cache.read(StorageKeys.clientConfig));
        if (raw == null) return null;
        try {
          final json = asJsonMap(jsonDecode(raw), 'cached config');
          if (json['version'] != _formatVersion) return null;
          return ClientConfig.fromJson(json['config']);
        } on FormatException {
          return null;
        }
      });

  Future<void> writeClientConfig(ClientConfig config) => _serial(() async {
        final raw = jsonEncode(
            {'version': _formatVersion, 'config': configToJson(config)});
        await _ignoreErrors(() => cache.write(StorageKeys.clientConfig, raw));
      });

  @override
  String toString() => 'MacPoolStorage(generation: $_generation)';
}
