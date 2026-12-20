import 'package:flutter/widgets.dart';

import 'svg_path.dart';

// Icon outlines from Lucide (https://lucide.dev), ISC License, Copyright (c)
// Lucide Contributors. Drawn on a 24 x 24 grid with a round stroke, as in the
// design.

/// One icon: SVG path data on a 24 x 24 grid.
class MacPoolIconData {
  const MacPoolIconData(this.paths);

  final List<String> paths;
}

/// The icons the UI uses.
abstract final class MacPoolIcons {
  static const monitor = MacPoolIconData([
    'M4 3h16a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2Z',
    'M8 21L16 21',
    'M12 17L12 21',
  ]);
  static const monitorUp = MacPoolIconData([
    'm9 10 3-3 3 3',
    'M12 13V7',
    'M4 3h16a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2Z',
    'M12 17v4',
    'M8 21h8',
  ]);
  static const circleUserRound = MacPoolIconData([
    'M18 20a6 6 0 0 0-12 0',
    'M8 10a4 4 0 1 0 8 0a4 4 0 1 0 -8 0Z',
    'M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z',
  ]);
  static const bell = MacPoolIconData([
    'M10.268 21a2 2 0 0 0 3.464 0',
    'M3.262 15.326A1 1 0 0 0 4 17h16a1 1 0 0 0 .74-1.673C19.41 13.956 18 12.499 18 8A6 6 0 0 0 6 8c0 4.499-1.411 5.956-2.738 7.326',
  ]);
  static const circleHelp = MacPoolIconData([
    'M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z',
    'M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3',
    'M12 17h.01',
  ]);
  static const settings = MacPoolIconData([
    'M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z',
    'M9 12a3 3 0 1 0 6 0a3 3 0 1 0 -6 0Z',
  ]);
  static const settings2 = MacPoolIconData([
    'M14 17H5',
    'M19 7h-9',
    'M14 17a3 3 0 1 0 6 0a3 3 0 1 0 -6 0Z',
    'M4 7a3 3 0 1 0 6 0a3 3 0 1 0 -6 0Z',
  ]);
  static const arrowUpRight = MacPoolIconData([
    'M7 7h10v10',
    'M7 17 17 7',
  ]);
  static const arrowRight = MacPoolIconData([
    'M5 12h14',
    'm12 5 7 7-7 7',
  ]);
  static const chevronsUpDown = MacPoolIconData([
    'm7 15 5 5 5-5',
    'm7 9 5-5 5 5',
  ]);
  static const refreshCw = MacPoolIconData([
    'M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8',
    'M21 3v5h-5',
    'M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16',
    'M8 16H3v5',
  ]);
  static const zap = MacPoolIconData([
    'M4 14a1 1 0 0 1-.78-1.63l9.9-10.2a.5.5 0 0 1 .86.46l-1.92 6.02A1 1 0 0 0 13 10h7a1 1 0 0 1 .78 1.63l-9.9 10.2a.5.5 0 0 1-.86-.46l1.92-6.02A1 1 0 0 0 11 14z',
  ]);
  static const loaderCircle = MacPoolIconData([
    'M21 12a9 9 0 1 1-6.219-8.56',
  ]);
  static const lockKeyhole = MacPoolIconData([
    'M11 16a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z',
    'M5 10h14a2 2 0 0 1 2 2v8a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2v-8a2 2 0 0 1 2 -2Z',
    'M7 10V7a5 5 0 0 1 10 0v3',
  ]);
  static const clock3 = MacPoolIconData([
    'M12 6v6h4',
    'M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z',
  ]);
  static const cloudOff = MacPoolIconData([
    'm2 2 20 20',
    'M5.782 5.782A7 7 0 0 0 9 19h8.5a4.5 4.5 0 0 0 1.307-.193',
    'M21.532 16.5A4.5 4.5 0 0 0 17.5 10h-1.79A7.008 7.008 0 0 0 10 5.07',
  ]);
  static const triangleAlert = MacPoolIconData([
    'm21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3',
    'M12 9v4',
    'M12 17h.01',
  ]);
  static const info = MacPoolIconData([
    'M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z',
    'M12 16v-4',
    'M12 8h.01',
  ]);
  static const x = MacPoolIconData([
    'M18 6 6 18',
    'm6 6 12 12',
  ]);
  static const globe = MacPoolIconData([
    'M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z',
    'M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20',
    'M2 12h20',
  ]);
  static const languages = MacPoolIconData([
    'm5 8 6 6',
    'm4 14 6-6 2-3',
    'M2 5h12',
    'M7 2h1',
    'm22 22-5-10-5 10',
    'M14 18h6',
  ]);
  static const logOut = MacPoolIconData([
    'm16 17 5-5-5-5',
    'M21 12H9',
    'M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4',
  ]);
  static const plus = MacPoolIconData([
    'M5 12h14',
    'M12 5v14',
  ]);
  static const circleAlert = MacPoolIconData([
    'M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z',
    'M12 8L12 12',
    'M12 16L12.01 16',
  ]);
  static const ellipsis = MacPoolIconData([
    'M11 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z',
    'M18 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z',
    'M4 12a1 1 0 1 0 2 0a1 1 0 1 0 -2 0Z',
  ]);
  static const arrowLeftRight = MacPoolIconData([
    'M8 3 4 7l4 4',
    'M4 7h16',
    'm16 21 4-4-4-4',
    'M20 17H4',
  ]);
  static const check = MacPoolIconData([
    'M20 6 9 17l-5-5',
  ]);
  static const shoppingBag = MacPoolIconData([
    'M16 10a4 4 0 0 1-8 0',
    'M3.103 6.034h17.794',
    'M3.4 5.467a2 2 0 0 0-.4 1.2V20a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6.667a2 2 0 0 0-.4-1.2l-2-2.667A2 2 0 0 0 17 2H7a2 2 0 0 0-1.6.8z',
  ]);
  static const circleCheck = MacPoolIconData([
    'M2 12a10 10 0 1 0 20 0a10 10 0 1 0 -20 0Z',
    'm9 12 2 2 4-4',
  ]);
  static const chevronDown = MacPoolIconData([
    'm6 9 6 6 6-6',
  ]);
  static const copy = MacPoolIconData([
    'M10 8h10a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-10a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2Z',
    'M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2',
  ]);
  static const ticket = MacPoolIconData([
    'M2 9a3 3 0 0 1 0 6v2a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-2a3 3 0 0 1 0-6V7a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2Z',
    'M13 5v2',
    'M13 17v2',
    'M13 11v2',
  ]);
  static const arrowLeft = MacPoolIconData([
    'm12 19-7-7 7-7',
    'M19 12H5',
  ]);
  static const chevronRight = MacPoolIconData([
    'm9 18 6-6-6-6',
  ]);
  static const eye = MacPoolIconData([
    'M2.062 12.348a1 1 0 0 1 0-.696 10.75 10.75 0 0 1 19.876 0 1 1 0 0 1 0 .696 10.75 10.75 0 0 1-19.876 0',
    'M9 12a3 3 0 1 0 6 0a3 3 0 1 0 -6 0Z',
  ]);
  static const eyeOff = MacPoolIconData([
    'M10.733 5.076a10.744 10.744 0 0 1 11.205 6.575 1 1 0 0 1 0 .696 10.747 10.747 0 0 1-1.444 2.49',
    'M14.084 14.158a3 3 0 0 1-4.242-4.242',
    'M17.479 17.499a10.75 10.75 0 0 1-15.417-5.151 1 1 0 0 1 0-.696 10.75 10.75 0 0 1 4.446-5.143',
    'm2 2 20 20',
  ]);
  static const userRound = MacPoolIconData([
    'M7 8a5 5 0 1 0 10 0a5 5 0 1 0 -10 0Z',
    'M20 21a8 8 0 0 0-16 0',
  ]);
  static const slidersHorizontal = MacPoolIconData([
    'M21 4L14 4',
    'M10 4L3 4',
    'M21 12L12 12',
    'M8 12L3 12',
    'M21 20L16 20',
    'M12 20L3 20',
    'M14 2L14 6',
    'M8 10L8 14',
    'M16 18L16 22',
  ]);
  static const network = MacPoolIconData([
    'M17 16h4a1 1 0 0 1 1 1v4a1 1 0 0 1 -1 1h-4a1 1 0 0 1 -1 -1v-4a1 1 0 0 1 1 -1Z',
    'M3 16h4a1 1 0 0 1 1 1v4a1 1 0 0 1 -1 1h-4a1 1 0 0 1 -1 -1v-4a1 1 0 0 1 1 -1Z',
    'M10 2h4a1 1 0 0 1 1 1v4a1 1 0 0 1 -1 1h-4a1 1 0 0 1 -1 -1v-4a1 1 0 0 1 1 -1Z',
    'M5 16v-3a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v3',
    'M12 12V8',
  ]);
  static const creditCard = MacPoolIconData([
    'M4 5h16a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2Z',
    'M2 10L22 10',
  ]);
  static const calendarDays = MacPoolIconData([
    'M8 2v4',
    'M16 2v4',
    'M5 4h14a2 2 0 0 1 2 2v14a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2v-14a2 2 0 0 1 2 -2Z',
    'M3 10h18',
    'M8 14h.01',
    'M12 14h.01',
    'M16 14h.01',
    'M8 18h.01',
    'M12 18h.01',
    'M16 18h.01',
  ]);
  static const keyRound = MacPoolIconData([
    'M2.586 17.414A2 2 0 0 0 2 18.828V21a1 1 0 0 0 1 1h3a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h1a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h.172a2 2 0 0 0 1.414-.586l.814-.814a6.5 6.5 0 1 0-4-4z',
    'M16 7.5a.5 .5 0 1 0 1 0a.5 .5 0 1 0 -1 0Z',
  ]);
  static const bellOff = MacPoolIconData([
    'M10.268 21a2 2 0 0 0 3.464 0',
    'M17 17H4a1 1 0 0 1-.74-1.673C4.59 13.956 6 12.499 6 8a6 6 0 0 1 .258-1.742',
    'm2 2 20 20',
    'M8.668 3.01A6 6 0 0 1 18 8c0 2.687.77 4.653 1.707 6.05',
  ]);
  static const checkCheck = MacPoolIconData([
    'M18 6 7 17l-5-5',
    'm22 10-7.5 7.5L13 16',
  ]);
  static const sunMoon = MacPoolIconData([
    'M12 2v2',
    'M13 8.129A4 4 0 0 1 15.873 11',
    'm19 5-1.256 1.256',
    'M20 12h2',
    'M9 8a5 5 0 1 0 7 7 7 7 0 1 1-7-7',
  ]);
  static const sun = MacPoolIconData([
    'M8 12a4 4 0 1 0 8 0a4 4 0 1 0 -8 0Z',
    'M12 2v2',
    'M12 20v2',
    'm4.93 4.93 1.41 1.41',
    'm17.66 17.66 1.41 1.41',
    'M2 12h2',
    'M20 12h2',
    'm6.34 17.66-1.41 1.41',
    'm19.07 4.93-1.41 1.41',
  ]);
  static const moon = MacPoolIconData([
    'M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z',
  ]);
  static const codeXml = MacPoolIconData([
    'm18 16 4-4-4-4',
    'm6 8-4 4 4 4',
    'm14.5 4-5 16',
  ]);
  static const download = MacPoolIconData([
    'M12 15V3',
    'M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4',
    'm7 10 5 5 5-5',
  ]);

  /// Every icon above, for tests.
  static const all = [
    monitor, monitorUp, circleUserRound, bell, circleHelp, settings, settings2, arrowUpRight,
    arrowRight, chevronsUpDown, refreshCw, zap, loaderCircle, lockKeyhole,
    clock3, cloudOff, triangleAlert, info, x, globe, languages, logOut, plus,
    circleAlert, ellipsis, arrowLeftRight, check, shoppingBag, circleCheck,
    chevronDown, copy, ticket, arrowLeft, chevronRight, eye, eyeOff,
    userRound, slidersHorizontal, network, creditCard, calendarDays,
    keyRound, bellOff, checkCheck, sunMoon, sun, moon, codeXml, download,
  ];
}

final _cache = <MacPoolIconData, Path>{};

Path _pathOf(MacPoolIconData icon) => _cache.putIfAbsent(icon, () {
      final p = Path();
      for (final d in icon.paths) {
        p.addPath(parseSvgPath(d), Offset.zero);
      }
      return p;
    });

/// Draws a [MacPoolIconData] in [color] (default: the ambient text colour).
class MacPoolIcon extends StatelessWidget {
  const MacPoolIcon(
    this.icon, {
    super.key,
    this.size = 16,
    this.color,
    this.strokeWidth = 1.8,
    this.semanticLabel,
  });

  final MacPoolIconData icon;
  final double size;
  final Color? color;

  /// In units of the 24 x 24 grid, like SVG's `stroke-width`.
  final double strokeWidth;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = color ??
        DefaultTextStyle.of(context).style.color ??
        const Color(0xFF000000);
    final paint = CustomPaint(
      size: Size.square(size),
      painter: _IconPainter(icon, c, strokeWidth),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: paint);
    return Semantics(label: semanticLabel, image: true, child: paint);
  }
}

class _IconPainter extends CustomPainter {
  _IconPainter(this.icon, this.color, this.strokeWidth);

  final MacPoolIconData icon;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24;
    canvas.save();
    canvas.scale(scale);
    canvas.drawPath(
      _pathOf(icon),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.icon != icon || old.color != color || old.strokeWidth != strokeWidth;
}
