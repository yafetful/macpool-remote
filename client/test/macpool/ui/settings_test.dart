import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../state/harness.dart';
import 'ui_harness.dart';

// Settings (design C2) and About (C3). All values are fake.

const _zh = MacPoolStrings(MacPoolLanguage.zh);
const _en = MacPoolStrings(MacPoolLanguage.en);
const _webLink = 'POST /api/client/web-link';

Finder _key(String k) => find.byKey(ValueKey(k));
MpButton _btn(WidgetTester t, String key) => t.widget<MpButton>(_key(key));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await UiHarness.settle(t);
}

Future<void> _dialog(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> _openMenu(WidgetTester t) async {
  await t.tap(_key('macpool-account'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
}

void _webLinks(FakePortal p) => p.json(
    _webLink, {'url': '$kBase/api/client/web?code=x&next=y', 'expires_in': 60}, 201);

Future<UiHarness> _start(WidgetTester tester,
    {void Function(FakePortal p)? configure,
    bool networkSettings = false,
    MacPoolLanguage language = MacPoolLanguage.zh}) async {
  await useWindow(tester, const Size(1100, 1400));
  return signedIn(tester,
      configure: configure,
      networkSettings: networkSettings,
      language: language);
}

Future<void> _openSettings(WidgetTester t, [SettingsTab? tab]) async {
  await _tap(t, _key('macpool-nav-settings'));
  expect(_key('macpool-settings'), findsOneWidget);
  if (tab != null) await _tap(t, _key('macpool-settings-tab-${tab.name}'));
}

/// The brightness the UI is drawn in.
Brightness _brightness(WidgetTester t) =>
    Theme.of(t.element(_key('macpool-shell'))).brightness;

void main() {
  group('account', () {
    testWidgets('email, the web pages, nothing else', (tester) async {
      final h = await _start(tester, configure: _webLinks);
      await _openSettings(tester);
      expect(_key('macpool-settings-account'), findsOneWidget);
      expect(find.text('c@example.com'), findsWidgets);
      expect(find.text(_zh[S.verified]), findsOneWidget);
      // No password change, no 2FA, no device list in the client.
      expect(find.textContaining('密码'), findsNothing);
      expect(find.textContaining('两步'), findsNothing);
      await _tap(tester, _key('macpool-settings-devices'));
      await _tap(tester, _key('macpool-settings-billing'));
      expect(h.portal.of(_webLink).map((r) => jsonDecode(r.body)['path']),
          [WebPaths.devices, WebPaths.billing]);
      expect(h.opened, hasLength(2));
      await h.tearDown(tester);
    });

    testWidgets('a web page that cannot be opened says so', (tester) async {
      final h = await _start(tester,
          configure: (p) => p.on(_webLink, networkDown));
      await _openSettings(tester);
      await _tap(tester, _key('macpool-settings-devices'));
      expect(_key('macpool-portal-failure'), findsOneWidget);
      expect(find.text(_zh[S.portalOffline]), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('sign out asks first', (tester) async {
      final h = await _start(tester);
      await h.preferences.setAppearance(AppearanceChoice.dark);
      await _openSettings(tester);
      await tester.tap(_key('macpool-settings-sign-out'));
      await _dialog(tester);
      expect(_key('macpool-sign-out-dialog'), findsOneWidget);
      expect(find.text(_zh[S.signOutBody]), findsOneWidget);
      await tester.tap(_key('macpool-sign-out-cancel'));
      await _dialog(tester);
      expect(h.session.isSignedIn, isTrue);
      expect(h.portal.count('POST /api/logout'), 0);
      await tester.tap(_key('macpool-settings-sign-out'));
      await _dialog(tester);
      await tester.tap(_key('macpool-sign-out-confirm'));
      await _dialog(tester);
      await UiHarness.settle(tester);
      expect(h.portal.count('POST /api/logout'), 1);
      expect(h.session.isSignedIn, isFalse);
      expect(_key('macpool-sign-in'), findsOneWidget);
      // Preferences are not account data: kept.
      expect(h.cache.values.containsKey(MacPoolPreferences.storageKey), isTrue);
      expect(h.preferences.appearance, AppearanceChoice.dark);
      await h.tearDown(tester);
    });
  });

  group('preferences', () {
    testWidgets('language: follows the system or is chosen; persisted',
        (tester) async {
      final h = await _start(tester);
      await _openSettings(tester, SettingsTab.preferences);
      await _tap(tester, _key('macpool-language-en'));
      expect(find.text(_en[S.settingsTitle]), findsOneWidget);
      expect(h.preferences.language, LanguageChoice.en);
      expect(
          jsonDecode(h.cache.values[MacPoolPreferences.storageKey]!)['language'],
          'en');
      // Follow the system: Chinese on a Chinese system.
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await _tap(tester, _key('macpool-language-system'));
      expect(find.text(_zh[S.settingsTitle]), findsOneWidget);
      // ... and English on any other.
      tester.platformDispatcher.localeTestValue = const Locale('de');
      await UiHarness.settle(tester);
      expect(find.text(_en[S.settingsTitle]), findsOneWidget);
      expect(
          jsonDecode(h.cache.values[MacPoolPreferences.storageKey]!)['language'],
          'system');
      await h.tearDown(tester);
    });

    testWidgets('appearance: light, dark, follow the system; persisted',
        (tester) async {
      final h = await _start(tester);
      expect(h.preferences.appearance, AppearanceChoice.system);
      expect(_brightness(tester), Brightness.light);
      await _openSettings(tester, SettingsTab.preferences);
      await _tap(tester, _key('macpool-appearance-dark'));
      expect(_brightness(tester), Brightness.dark);
      expect(
          jsonDecode(
              h.cache.values[MacPoolPreferences.storageKey]!)['appearance'],
          'dark');
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(
          tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await _tap(tester, _key('macpool-appearance-light'));
      expect(_brightness(tester), Brightness.light);
      await _tap(tester, _key('macpool-appearance-system'));
      expect(_brightness(tester), Brightness.dark);
      await h.tearDown(tester);
    });

    test('stored values are read back; a change before loading wins',
        () async {
      final cache = InMemoryCacheStore();
      final a = MacPoolPreferences(store: cache);
      await a.setLanguage(LanguageChoice.en);
      await a.setAppearance(AppearanceChoice.dark);
      final b = MacPoolPreferences(store: cache);
      await b.load();
      expect((b.language, b.appearance),
          (LanguageChoice.en, AppearanceChoice.dark));
      final c = MacPoolPreferences(store: cache);
      final changed = c.setLanguage(LanguageChoice.zh);
      await c.load();
      await changed;
      expect((c.language, c.appearance),
          (LanguageChoice.zh, AppearanceChoice.dark));
      // Unreadable data is ignored.
      cache.values[MacPoolPreferences.storageKey] = '{not json';
      final d = MacPoolPreferences(store: cache);
      await d.load();
      expect(d.language, LanguageChoice.system);
      expect(d.languageFor(const Locale('zh')), MacPoolLanguage.zh);
      expect(d.languageFor(const Locale('fr')), MacPoolLanguage.en);
      expect(d.brightnessFor(Brightness.dark), Brightness.dark);
      for (final p in [a, b, c, d]) {
        p.dispose();
      }
    });
  });

  group('network', () {
    testWidgets('calls the host; disabled without it', (tester) async {
      final h = await _start(tester);
      await _openSettings(tester, SettingsTab.network);
      expect(_btn(tester, 'macpool-settings-open-network').onPressed, isNull);
      expect(find.textContaining(_zh[S.notAvailableYet]), findsOneWidget);
      await h.tearDown(tester);
      final h2 = await _start(tester, networkSettings: true);
      await _openSettings(tester, SettingsTab.network);
      await _tap(tester, _key('macpool-settings-open-network'));
      expect(h2.networkSettingsOpened, 1);
      await h2.tearDown(tester);
    });
  });

  group('about', () {
    testWidgets('from the account menu: versions, licence, source code',
        (tester) async {
      final h = await _start(tester);
      await _openMenu(tester);
      await _tap(tester, find.text(_zh[S.menuAbout]));
      expect(_key('macpool-settings-about'), findsOneWidget);
      expect(tester.widget<Text>(_key('macpool-about-version')).data,
          '版本 2.0.0');
      expect(find.text('RustDesk 1.5.5'), findsOneWidget);
      expect(find.text('AGPL-3.0'), findsOneWidget);
      // The source code link is present, visible as text and works.
      expect(find.text('https://github.com/yafetful/macpool-remote'),
          findsOneWidget);
      await _tap(tester, _key('macpool-about-source'));
      expect(h.downloads, ['https://github.com/yafetful/macpool-remote']);
      await _tap(tester, _key('macpool-about-upstream'));
      expect(h.downloads.last, 'https://github.com/rustdesk/rustdesk');
      // Third-party notices, offline.
      await tester.tap(_key('macpool-about-notices'));
      await _dialog(tester);
      expect(_key('macpool-notices-dialog'), findsOneWidget);
      expect(find.textContaining('ISC License'), findsOneWidget);
      expect(find.textContaining('Lucide'), findsWidgets);
      await tester.tap(_key('macpool-notices-close'));
      await _dialog(tester);
      expect(_key('macpool-notices-dialog'), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('check for updates: latest, available, failed',
        (tester) async {
      final h = await _start(tester);
      await _openSettings(tester, SettingsTab.about);
      await _tap(tester, _key('macpool-about-check'));
      expect(_key('macpool-about-latest'), findsOneWidget);
      h.portal.json('GET /api/client/config', configJson(latest: '2.1.0'));
      await _tap(tester, _key('macpool-about-check'));
      expect(_key('macpool-about-update'), findsOneWidget);
      expect(find.text('有新版本 2.1.0'), findsWidgets);
      await _tap(tester, _key('macpool-about-download'));
      expect(h.downloads, ['$kBase/remote']);
      h.portal.on('GET /api/client/config', networkDown);
      await _tap(tester, _key('macpool-about-check'));
      expect(_key('macpool-about-check-failed'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('works while the portal cannot be reached', (tester) async {
      final h = await _start(tester);
      h.portal.allDown();
      h.portal.on(_webLink, networkDown);
      await h.machines.refresh();
      await UiHarness.settle(tester);
      await _openSettings(tester, SettingsTab.about);
      expect(_key('macpool-about-open-source'), findsOneWidget);
      await _tap(tester, _key('macpool-about-source'));
      expect(h.downloads, ['https://github.com/yafetful/macpool-remote']);
      // Public pages open directly, without a sign-in link.
      await _tap(tester, _key('macpool-about-help'));
      expect(h.opened.single.toString(), '$kBase/help');
      expect(h.portal.count(_webLink), 0);
      await _openSettings(tester, SettingsTab.preferences);
      await _tap(tester, _key('macpool-language-en'));
      expect(find.text(_en[S.settingsTitle]), findsOneWidget);
      await h.tearDown(tester);
    });
  });
}
