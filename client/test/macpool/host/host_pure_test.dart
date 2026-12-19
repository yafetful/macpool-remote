// Tests for the host glue that does not need the RustDesk app: version and
// platform values, links, the foreground flag and what "Connect" starts.
// All values are fake.

import 'dart:ffi' show Abi;

import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/host/app_info.dart';
import 'package:flutter_hbb/macpool/host/connect_request.dart';
import 'package:flutter_hbb/macpool/host/foreground.dart';
import 'package:flutter_hbb/macpool/host/links.dart';
import 'package:flutter_test/flutter_test.dart';

import '../api/fixtures.dart';

void main() {
  group('app info', () {
    test('the app version is 2.0.0 and a valid three-part version', () {
      expect(kMacPoolAppVersion, '2.0.0');
      expect(AppVersion.tryParse(kMacPoolAppVersion), const AppVersion(2, 0, 0));
    });

    test('the app version is not the RustDesk version', () {
      // Peers see RustDesk's 1.5.5 (Cargo.toml); never mix the two.
      expect(kMacPoolAppVersion, isNot('1.5.5'));
    });

    test('platform, system and architecture values', () {
      expect(clientPlatformFor('macos'), ClientPlatform.macOS);
      expect(clientPlatformFor('windows'), ClientPlatform.windows);
      expect(clientPlatformFor('android'), ClientPlatform.android);
      expect(clientPlatformFor('linux'), ClientPlatform.other);
      expect(systemNameFor('macos'), 'macOS');
      expect(systemNameFor('windows'), 'Windows');
      expect(archFor(Abi.macosArm64), 'arm64');
      expect(archFor(Abi.macosX64), 'x86_64');
      expect(archFor(Abi.windowsX64), 'x86_64');
      expect(archFor(Abi.windowsArm64), 'arm64');
    });

    test('the User-Agent the portal document shows', () {
      expect(
        buildUserAgent(
          version: kMacPoolAppVersion,
          system: systemNameFor('macos'),
          arch: archFor(Abi.macosArm64),
        ),
        'MacPoolRemote/2.0.0 (macOS; arm64)',
      );
    });

    test('device name from the host name', () {
      expect(deviceNameFromHostname('Test-MacBook.local'), 'Test-MacBook');
      expect(deviceNameFromHostname('Test-MacBook.LOCAL '), 'Test-MacBook');
      expect(deviceNameFromHostname('TEST-PC'), 'TEST-PC');
      expect(deviceNameFromHostname('  '), '');
    });

    test('the scheme is the lowercase internal name', () {
      expect(kMacPoolUriScheme, 'MacPoolRemote'.toLowerCase());
    });
  });

  group('links', () {
    test('the two documented links', () {
      expect(macPoolLinkOf(uriString: 'macpoolremote://signed-in'),
          MacPoolLink.signedIn);
      expect(macPoolLinkOf(uriString: 'macpoolremote://paid'),
          MacPoolLink.paid);
    });

    test('as a parsed Uri and as the first start-up argument', () {
      expect(macPoolLinkOf(uri: Uri.parse('macpoolremote://signed-in')),
          MacPoolLink.signedIn);
      expect(macPoolLinkOf(cmdArgs: ['macpoolremote://paid']),
          MacPoolLink.paid);
      expect(macPoolLinkOf(cmdArgs: ['"macpoolremote://paid/"']),
          MacPoolLink.paid);
    });

    test('a trailing slash, upper case, parameters and spaces are tolerated',
        () {
      expect(macPoolLinkOf(uriString: 'macpoolremote://signed-in/'),
          MacPoolLink.signedIn);
      expect(macPoolLinkOf(uriString: 'MacPoolRemote://Signed-In'),
          MacPoolLink.signedIn);
      expect(macPoolLinkOf(uriString: ' macpoolremote://paid?x=1#y '),
          MacPoolLink.paid);
    });

    test("RustDesk's own link actions with our scheme are refused", () {
      for (final s in [
        'macpoolremote://123456789',
        'macpoolremote://connect/123456789?password=fake',
        'macpoolremote://file-transfer/123456789',
        'macpoolremote://connection/new/123456789',
        'macpoolremote://config/abc',
        'macpoolremote://signed-in/extra',
        'macpoolremote://',
        'macpoolremote:',
      ]) {
        expect(macPoolLinkOf(uriString: s), MacPoolLink.other, reason: s);
      }
    });

    test('other input is left to RustDesk', () {
      expect(macPoolLinkOf(uriString: 'rustdesk://123456789'), isNull);
      expect(macPoolLinkOf(uriString: 'https://macpool.io/paid'), isNull);
      expect(macPoolLinkOf(cmdArgs: ['--connect', '123456789']), isNull);
      expect(macPoolLinkOf(cmdArgs: []), isNull);
      expect(macPoolLinkOf(), isNull);
    });

    test('intercept passes our links to the handler and claims them', () {
      final seen = <MacPoolLink>[];
      MacPoolLinks.handler = seen.add;
      addTearDown(() => MacPoolLinks.handler = null);
      expect(MacPoolLinks.intercept(uriString: 'macpoolremote://paid'), isTrue);
      expect(MacPoolLinks.intercept(uri: Uri.parse('macpoolremote://x/y')),
          isTrue);
      expect(MacPoolLinks.intercept(cmdArgs: ['--connect', '1']), isFalse);
      expect(MacPoolLinks.intercept(uriString: 'rustdesk://1'), isFalse);
      expect(seen, [MacPoolLink.paid, MacPoolLink.other]);
    });

    test('without a handler our links are still claimed', () {
      MacPoolLinks.handler = null;
      expect(MacPoolLinks.intercept(uriString: 'macpoolremote://signed-in'),
          isTrue);
    });
  });

  group('foreground', () {
    test('active only while visible, not minimised and focused', () {
      final changes = <bool>[];
      final f = ForegroundTracker(onChanged: changes.add);
      expect(f.active, isTrue);
      f.blurred();
      f.focused();
      f.minimized();
      expect(f.active, isFalse);
      f.restored(); // the focus was not lost in between
      expect(f.active, isTrue);
      f.hidden();
      f.blurred(); // no change: already inactive
      f.focused(); // shown again by the dock icon or a link
      expect(changes, [false, true, false, true, false, true]);
    });

    test('starts from the given focus', () {
      final changes = <bool>[];
      final f = ForegroundTracker(onChanged: changes.add, focused: false);
      expect(f.active, isFalse);
      f.minimized();
      f.restored();
      expect(changes, isEmpty);
    });
  });

  group('connect request', () {
    Order order(Map<String, dynamic> json) => Order.fromJson(json);

    test('a machine that can be connected', () {
      final r = connectRequestFor(order(orderJson()));
      expect(r, isNotNull);
      expect(r!.peerId, 'RD-TEST-0001');
      expect(r.password, 'fake-remote-password');
    });

    test('the password is never in toString', () {
      final r = connectRequestFor(order(orderJson()))!;
      expect(r.toString(), isNot(contains('fake-remote-password')));
    });

    test('spaces in the ID are removed', () {
      final access = accessJson()..['rustdesk_id'] = '123 456 789';
      expect(connectRequestFor(order(orderJson(access: access)))!.peerId,
          '123456789');
    });

    test('nothing when the view does not allow connecting', () {
      for (final json in [
        orderJson(rdHub: rdHubJson(on: false)),
        orderJson(rdHub: rdHubJson(settled: false)),
        orderJson(rdHub: rdHubJson(traffic: trafficJson(exhausted: true))),
        orderJson(rdHub: null),
        orderJson(onHold: true, holdReason: 'abuse'),
        orderJson(reconfiguring: true),
        orderJson(moving: true),
        orderJson(access: null),
        orderJson(state: 'ended'),
      ]) {
        expect(connectRequestFor(order(json)), isNull, reason: '$json');
      }
    });
  });
}
