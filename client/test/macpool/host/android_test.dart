// Tests for the Android host glue that runs without the RustDesk app: the
// native channel calls (with a fake channel), the foreground flag from the
// app's lifecycle, the links as Android delivers them, and the session
// reports that the mobile session page hands over in-process. All values
// are fake.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_hbb/macpool/host/android_channel.dart';
import 'package:flutter_hbb/macpool/host/foreground.dart';
import 'package:flutter_hbb/macpool/host/links.dart';
import 'package:flutter_hbb/macpool/host/session_events.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// A fake of the native side of "mChannel": records the calls and answers
/// from [answer].
class _FakeNative {
  _FakeNative(this.channel, this.answer) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return answer(call);
    });
  }

  final MethodChannel channel;
  final Object? Function(MethodCall call) answer;
  final calls = <MethodCall>[];

  List<String> get methods => [for (final c in calls) c.method];

  void dispose() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // A channel of its own per test file, so nothing else answers it.
  const channel = MethodChannel('macpool-test-channel');

  _FakeNative fake(Object? Function(MethodCall call) answer) {
    final f = _FakeNative(channel, answer);
    addTearDown(f.dispose);
    return f;
  }

  test('the channel is the one RustDesk\'s Android app already has', () {
    expect(kRustDeskAndroidChannel, 'mChannel');
  });

  group('secret store', () {
    test('with the Keystore: read, write and delete go to the native side',
        () async {
      final files = <String, String>{};
      final native = fake((call) {
        final args = call.arguments as Map?;
        switch (call.method) {
          case 'macpool_secret_available':
            return true;
          case 'macpool_secret_read':
            return files[args!['key']];
          case 'macpool_secret_write':
            files[args!['key'] as String] = args['value'] as String;
            return null;
          case 'macpool_secret_delete':
            files.remove(args!['key']);
            return null;
        }
        throw MissingPluginException();
      });
      final store = AndroidKeystoreSecretStore(channel: channel);
      expect(await store.read('macpool.token'), isNull);
      await store.write('macpool.token', 'fake-token');
      expect(files, {'macpool.token': 'fake-token'});
      expect(await store.read('macpool.token'), 'fake-token');
      await store.delete('macpool.token');
      expect(files, isEmpty);
      expect(native.methods, [
        'macpool_secret_available', // asked once
        'macpool_secret_read',
        'macpool_secret_write',
        'macpool_secret_read',
        'macpool_secret_delete',
      ]);
      expect(native.calls[2].arguments,
          {'key': 'macpool.token', 'value': 'fake-token'});
      expect(await store.usesKeystore, isTrue);
    });

    test('without the Keystore (Android 5.1): memory only, nothing native',
        () async {
      final native = fake((call) =>
          call.method == 'macpool_secret_available' ? false : 'unexpected');
      final store = AndroidKeystoreSecretStore(channel: channel);
      await store.write('macpool.token', 'fake-token');
      expect(await store.read('macpool.token'), 'fake-token');
      await store.delete('macpool.token');
      expect(await store.read('macpool.token'), isNull);
      expect(native.methods, ['macpool_secret_available']);
      expect(await store.usesKeystore, isFalse);
    });

    test('no native side at all: memory only', () async {
      fake((call) => throw MissingPluginException());
      final store = AndroidKeystoreSecretStore(channel: channel);
      await store.write('macpool.machine_access', '{}');
      expect(await store.read('macpool.machine_access'), '{}');
      expect(await store.usesKeystore, isFalse);
    });

    test('native errors reach the caller (storage treats them as nothing)',
        () async {
      fake((call) {
        if (call.method == 'macpool_secret_available') return true;
        throw PlatformException(code: 'macpool_secret', message: 'no_key');
      });
      final store = AndroidKeystoreSecretStore(channel: channel);
      await expectLater(
          store.read('macpool.token'), throwsA(isA<PlatformException>()));
      await expectLater(store.write('macpool.token', 'x'),
          throwsA(isA<PlatformException>()));
    });

    test('a failed read is "no token" for the state layer', () async {
      fake((call) {
        if (call.method == 'macpool_secret_available') return true;
        throw PlatformException(code: 'macpool_secret', message: 'no_key');
      });
      final storage = MacPoolStorage(
          secrets: AndroidKeystoreSecretStore(channel: channel),
          cache: InMemoryCacheStore());
      // readToken throws (cannot tell); the machine details read as none.
      await expectLater(storage.readToken(), throwsA(isA<PlatformException>()));
    });

    test('names with path characters are refused before anything is sent',
        () async {
      final native = fake((call) => true);
      final store = AndroidKeystoreSecretStore(channel: channel);
      for (final key in ['../x', 'a/b', '.hidden', '', 'a b']) {
        expect(() => store.read(key), throwsArgumentError, reason: key);
        expect(() => store.write(key, 'v'), throwsArgumentError, reason: key);
        expect(() => store.delete(key), throwsArgumentError, reason: key);
      }
      expect(native.calls, isEmpty);
    });

    test('the value never appears in toString', () {
      expect(AndroidKeystoreSecretStore(channel: channel).toString(),
          'AndroidKeystoreSecretStore');
    });
  });

  group('device name and back', () {
    test('the device name, trimmed', () async {
      fake((call) => call.method == 'macpool_device_name' ? ' Pixel 7 ' : null);
      expect(await const MacPoolAndroidApp(channel: channel).deviceName(),
          'Pixel 7');
    });

    test('an empty or missing name is null (the fallback name is used)',
        () async {
      fake((call) => '  ');
      expect(
          await const MacPoolAndroidApp(channel: channel).deviceName(), isNull);
    });

    test('no native side: null, and back reports false', () async {
      fake((call) => throw MissingPluginException());
      const app = MacPoolAndroidApp(channel: channel);
      expect(await app.deviceName(), isNull);
      expect(await app.moveTaskToBack(), isFalse);
    });

    test('back at the root moves the task to the background', () async {
      final native = fake((call) => true);
      expect(await const MacPoolAndroidApp(channel: channel).moveTaskToBack(),
          isTrue);
      expect(native.methods, ['macpool_move_task_to_back']);
    });
  });

  group('foreground on Android', () {
    test('active only while resumed and no session page is open', () {
      final changes = <bool>[];
      final t = MobileForegroundTracker(
          onChanged: changes.add, lifecycle: AppLifecycleState.resumed);
      expect(t.active, isTrue);
      t.lifecycle(AppLifecycleState.inactive); // shade, app switcher
      t.lifecycle(AppLifecycleState.hidden);
      t.lifecycle(AppLifecycleState.paused); // in the background
      expect(t.active, isFalse);
      t.lifecycle(AppLifecycleState.resumed);
      expect(t.active, isTrue);
      t.sessionOpened(); // the session page covers the list
      expect(t.active, isFalse);
      t.lifecycle(AppLifecycleState.paused);
      t.lifecycle(AppLifecycleState.resumed); // back to the session
      expect(t.active, isFalse);
      t.sessionClosed(); // its dispose reported the end
      expect(t.active, isTrue);
      t.lifecycle(AppLifecycleState.detached);
      expect(t.active, isFalse);
      // Only real changes are reported.
      expect(changes, [false, true, false, true, false]);
    });

    test('an unknown state at start-up counts as resumed', () {
      expect(MobileForegroundTracker(onChanged: (_) {}).active, isTrue);
      expect(
          MobileForegroundTracker(
                  onChanged: (_) {}, lifecycle: AppLifecycleState.paused)
              .active,
          isFalse);
    });
  });

  group('links as Android delivers them', () {
    // Warm start: uni_links' stream gives a Uri (handleUriLink(uri:)); cold
    // start: getInitialLink() gives the intent's data string
    // (handleUriLink(uriString:)). Both go through MacPoolLinks.intercept.
    test('both forms of the two links', () {
      for (final s in [
        'macpoolremote://signed-in',
        'macpoolremote://signed-in/',
        'macpoolremote://signed-in?from=portal',
      ]) {
        expect(macPoolLinkOf(uri: Uri.parse(s)), MacPoolLink.signedIn,
            reason: s);
        expect(macPoolLinkOf(uriString: s), MacPoolLink.signedIn, reason: s);
      }
      expect(macPoolLinkOf(uri: Uri.parse('macpoolremote://paid')),
          MacPoolLink.paid);
    });

    test('any other link of the scheme is claimed and does nothing', () {
      final seen = <MacPoolLink>[];
      MacPoolLinks.handler = seen.add;
      addTearDown(() => MacPoolLinks.handler = null);
      expect(
          MacPoolLinks.intercept(
              uri: Uri.parse('macpoolremote://connection/new/123456789')),
          isTrue);
      expect(MacPoolLinks.intercept(uriString: 'macpoolremote://123456789'),
          isTrue);
      expect(seen, [MacPoolLink.other, MacPoolLink.other]);
    });
  });

  group('session reports in the same engine', () {
    // On Android the mobile session page hands its report map straight to
    // the MacPool home (no JSON over a window channel).
    test('a report map decodes like the desktop JSON', () {
      final error = sessionReportForMsgbox('123 456 789',
          type: 'error',
          title: 'Connection Error',
          text: 'Reset by the peer',
          connected: true)!;
      final event = decodeSessionEvent(kMacPoolSessionEventMethod, error);
      expect(event, isNotNull);
      expect(event!.peerId, '123456789');
      expect(event.kind, SessionEventKind.error);
      expect(event.connected, isTrue);

      final closed = decodeSessionEvent(kMacPoolSessionEventMethod,
          sessionReportForClose('123456789', connected: false));
      expect(closed!.kind, SessionEventKind.closed);
      expect(closed.connected, isFalse);
    });
  });
}
