/// The MacPool screens: theme, strings, sign-in, the machine list, a
/// machine's detail page, the acceleration confirmation, buying traffic and
/// waiting for the payment, notifications, settings and about, what to do
/// when a remote session failed or ended, connecting with a device code, and
/// the root widget that moves between them, for the desktop and for phones
/// (`mobile/`), and an adaptive root that picks one by the space available.
/// Plain Flutter widgets on top of the state layer; no RustDesk imports.
library;

export 'acceleration.dart';
export 'adaptive.dart';
export 'app.dart';
export 'art.dart';
export 'device_code.dart';
export 'dialog_frame.dart';
export 'dialogs.dart';
export 'format.dart';
export 'icons.dart';
export 'layout.dart';
export 'licenses.dart';
export 'machine_card.dart';
export 'machine_detail.dart';
export 'machine_list.dart';
export 'menus.dart';
export 'mobile/mobile_detail.dart';
export 'mobile/mobile_frame.dart';
export 'mobile/mobile_home.dart';
export 'mobile/mobile_me.dart';
export 'mobile/mobile_outcome.dart';
export 'notifications_page.dart';
export 'portal_failure.dart';
export 'preferences.dart';
export 'session_outcome.dart';
export 'settings_page.dart';
export 'shell.dart';
export 'sign_in.dart';
export 'startup.dart';
export 'strings.dart';
export 'svg_path.dart';
export 'theme.dart';
export 'traffic_purchase.dart';
export 'widgets.dart';
