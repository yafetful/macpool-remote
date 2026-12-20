// Tests for the file-backed stores, in a temporary directory. The DPAPI
// cipher itself needs Windows; here a fake cipher stands in for it.
// All values are fake.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_hbb/macpool/host/file_stores.dart';
import 'package:flutter_hbb/macpool/host/owner_only.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Not encryption: flips every byte and adds a marker, so that the tests
/// can see the files hold no plaintext and that unprotect is called.
class _FakeCipher implements SecretCipher {
  int protects = 0;

  @override
  Uint8List protect(Uint8List plain) {
    protects++;
    return Uint8List.fromList([0x4d, ...plain.map((b) => b ^ 0xff)]);
  }

  @override
  Uint8List unprotect(Uint8List sealed) {
    if (sealed.isEmpty || sealed.first != 0x4d) {
      throw StateError('cannot decrypt');
    }
    return Uint8List.fromList(sealed.skip(1).map((b) => b ^ 0xff).toList());
  }
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('macpool_host_test');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  group('FileCacheStore', () {
    File file() => File('${tmp.path}/sub/cache.json');

    test('writes, reads and deletes, and keeps values across instances',
        () async {
      final a = FileCacheStore(() async => file());
      expect(await a.read('k'), isNull);
      await a.write('k', 'v1');
      await a.write('other', 'x');
      await a.write('k', 'v2');
      expect(await a.read('k'), 'v2');

      final b = FileCacheStore(() async => file());
      expect(await b.read('k'), 'v2');
      await b.delete('k');
      expect(await b.read('k'), isNull);
      expect(await FileCacheStore(() async => file()).read('other'), 'x');
      expect(jsonDecode(await file().readAsString()), {'other': 'x'});
      expect(await File('${file().path}.tmp').exists(), isFalse);
    });

    test('an unreadable file counts as empty and is replaced', () async {
      await file().parent.create(recursive: true);
      await file().writeAsString('{not json');
      final s = FileCacheStore(() async => file());
      expect(await s.read('k'), isNull);
      await s.write('k', 'v');
      expect(jsonDecode(await file().readAsString()), {'k': 'v'});
    });

    test('operations run in order', () async {
      final s = FileCacheStore(() async => file());
      final futures = [
        s.write('k', '1'),
        s.write('k', '2'),
        s.delete('k'),
        s.write('k', '3'),
      ];
      final read = s.read('k');
      await Future.wait(futures);
      expect(await read, '3');
    });
  });

  group('EncryptedFileSecretStore', () {
    Directory dir() => Directory('${tmp.path}/secrets');

    test('round trip; the files hold no plaintext', () async {
      final cipher = _FakeCipher();
      final s = EncryptedFileSecretStore(() async => dir(), cipher);
      expect(await s.read('macpool.token'), isNull);
      await s.write('macpool.token', 'fake-token-123');
      expect(await s.read('macpool.token'), 'fake-token-123');
      expect(cipher.protects, 1);

      final raw = await File('${dir().path}/macpool.token.secret').readAsBytes();
      expect(utf8.decode(raw, allowMalformed: true),
          isNot(contains('fake-token-123')));

      await s.delete('macpool.token');
      expect(await s.read('macpool.token'), isNull);
      await s.delete('macpool.token'); // deleting twice is fine
    });

    test('a file that cannot be decrypted is a read error', () async {
      final s = EncryptedFileSecretStore(() async => dir(), _FakeCipher());
      await dir().create(recursive: true);
      await File('${dir().path}/macpool.token.secret')
          .writeAsBytes([1, 2, 3]);
      expect(s.read('macpool.token'), throwsStateError);
    });

    test('keys must be plain names', () async {
      final s = EncryptedFileSecretStore(() async => dir(), _FakeCipher());
      for (final key in ['../x', 'a/b', '', '.hidden', r'a\b']) {
        expect(s.write(key, 'v'), throwsArgumentError, reason: key);
      }
    });

    test('toString shows no values', () async {
      final s = EncryptedFileSecretStore(() async => dir(), _FakeCipher());
      await s.write('macpool.token', 'fake-token-123');
      expect(s.toString(), isNot(contains('fake')));
    });
  });

  group('owner-only permissions (macOS, Linux)', () {
    final posix = Platform.isMacOS || Platform.isLinux;
    int mode(String path) => FileStat.statSync(path).mode & 0x1ff;
    const wide = 0x1a4; // 0644
    const wideDir = 0x1ed; // 0755

    test('chmod is available here', () {
      expect(ownerOnlyModesApply, isTrue);
    }, skip: posix ? false : 'POSIX only');

    test('the cache file is created 0600', () async {
      final f = File('${tmp.path}/sub/cache.json');
      await FileCacheStore(() async => f).write('k', 'v');
      expect(mode(f.path), kOwnerOnlyFileMode);
    }, skip: posix ? false : 'POSIX only');

    test('an existing cache file with wider permissions is narrowed',
        () async {
      final f = File('${tmp.path}/cache.json');
      await f.writeAsString(jsonEncode({'k': 'v'}));
      expect(restrictToOwner(f.path, wide), isTrue);
      expect(mode(f.path), wide);
      // Reading alone narrows it.
      expect(await FileCacheStore(() async => f).read('k'), 'v');
      expect(mode(f.path), kOwnerOnlyFileMode);
      // And so does a write (through the temporary file).
      restrictToOwner(f.path, wide);
      await FileCacheStore(() async => f).write('k', 'w');
      expect(mode(f.path), kOwnerOnlyFileMode);
    }, skip: posix ? false : 'POSIX only');

    test('secret files 0600, their directory 0700, also when they existed',
        () async {
      final dir = Directory('${tmp.path}/secrets');
      final s = EncryptedFileSecretStore(() async => dir, _FakeCipher());
      await s.write('macpool.token', 'fake-token-123');
      final file = '${dir.path}/macpool.token.secret';
      expect(mode(dir.path), kOwnerOnlyDirectoryMode);
      expect(mode(file), kOwnerOnlyFileMode);

      restrictToOwner(dir.path, wideDir);
      restrictToOwner(file, wide);
      expect(await s.read('macpool.token'), 'fake-token-123');
      expect(mode(dir.path), kOwnerOnlyDirectoryMode);
      expect(mode(file), kOwnerOnlyFileMode);

      restrictToOwner(dir.path, wideDir);
      restrictToOwner(file, wide);
      await s.write('macpool.token', 'fake-token-456');
      expect(mode(dir.path), kOwnerOnlyDirectoryMode);
      expect(mode(file), kOwnerOnlyFileMode);
    }, skip: posix ? false : 'POSIX only');
  });

  test('MacPoolStorage on the file stores keeps the token secret', () async {
    final cache = FileCacheStore(() async => File('${tmp.path}/cache.json'));
    final secrets = EncryptedFileSecretStore(
        () async => Directory('${tmp.path}/secrets'), _FakeCipher());
    final storage = MacPoolStorage(secrets: secrets, cache: cache);
    await storage.writeToken(storage.generation, 'fake-token-456');
    expect(await storage.readToken(), 'fake-token-456');
    final cacheFile = File('${tmp.path}/cache.json');
    if (await cacheFile.exists()) {
      expect(await cacheFile.readAsString(), isNot(contains('fake-token')));
    }
  });
}
