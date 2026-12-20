import 'dart:ui';

// A small parser for SVG path data (the `d` attribute), enough for the icon
// outlines and illustrations of this UI. Drawing them with a CustomPainter
// keeps the UI free of asset files and renders synchronously in tests.

/// Parses SVG path data into a [Path]. Supports every path command
/// (M, L, H, V, C, S, Q, T, A, Z and their relative forms).
Path parseSvgPath(String data) {
  final p = _PathParser(data);
  return p.parse();
}

class _PathParser {
  _PathParser(this.s);

  final String s;
  int i = 0;
  final path = Path();

  double x = 0, y = 0;
  double startX = 0, startY = 0;
  // Last control point, for S and T.
  double? cx, cy;
  String last = '';

  Path parse() {
    String? cmd;
    while (true) {
      _skipSeparators();
      if (i >= s.length) break;
      final c = s[i];
      if (_isCommand(c)) {
        cmd = c;
        i++;
      } else if (cmd == null) {
        throw FormatException('path data must start with a command', s, i);
      } else if (cmd == 'M') {
        // Coordinates after a moveto are implicit linetos.
        cmd = 'L';
      } else if (cmd == 'm') {
        cmd = 'l';
      }
      _run(cmd);
    }
    return path;
  }

  bool _isCommand(String c) => 'MmLlHhVvCcSsQqTtAaZz'.contains(c);

  void _skipSeparators() {
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c == 0x20 || c == 0x2c || c == 0x0a || c == 0x0d || c == 0x09) {
        i++;
      } else {
        break;
      }
    }
  }

  double _num() {
    _skipSeparators();
    final start = i;
    if (i < s.length && (s[i] == '-' || s[i] == '+')) i++;
    var seenDot = false;
    var seenExp = false;
    while (i < s.length) {
      final c = s[i];
      if (c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39) {
        i++;
      } else if (c == '.' && !seenDot && !seenExp) {
        seenDot = true;
        i++;
      } else if ((c == 'e' || c == 'E') && !seenExp) {
        seenExp = true;
        i++;
        if (i < s.length && (s[i] == '-' || s[i] == '+')) i++;
      } else {
        break;
      }
    }
    if (start == i) throw FormatException('number expected', s, i);
    return double.parse(s.substring(start, i));
  }

  bool _flag() {
    _skipSeparators();
    if (i >= s.length) throw FormatException('flag expected', s, i);
    final c = s[i++];
    if (c == '0') return false;
    if (c == '1') return true;
    throw FormatException('flag expected', s, i - 1);
  }

  void _run(String cmd) {
    final rel = cmd.toLowerCase() == cmd;
    final ox = rel ? x : 0.0;
    final oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + _num();
        y = oy + _num();
        path.moveTo(x, y);
        startX = x;
        startY = y;
        cx = cy = null;
      case 'L':
        x = ox + _num();
        y = oy + _num();
        path.lineTo(x, y);
        cx = cy = null;
      case 'H':
        x = ox + _num();
        path.lineTo(x, y);
        cx = cy = null;
      case 'V':
        y = oy + _num();
        path.lineTo(x, y);
        cx = cy = null;
      case 'C':
        final x1 = ox + _num(), y1 = oy + _num();
        final x2 = ox + _num(), y2 = oy + _num();
        x = ox + _num();
        y = oy + _num();
        path.cubicTo(x1, y1, x2, y2, x, y);
        cx = x2;
        cy = y2;
        last = 'C';
        return;
      case 'S':
        final x1 = last == 'C' && cx != null ? 2 * x - cx! : x;
        final y1 = last == 'C' && cy != null ? 2 * y - cy! : y;
        final x2 = ox + _num(), y2 = oy + _num();
        x = ox + _num();
        y = oy + _num();
        path.cubicTo(x1, y1, x2, y2, x, y);
        cx = x2;
        cy = y2;
        last = 'C';
        return;
      case 'Q':
        final x1 = ox + _num(), y1 = oy + _num();
        x = ox + _num();
        y = oy + _num();
        path.quadraticBezierTo(x1, y1, x, y);
        cx = x1;
        cy = y1;
        last = 'Q';
        return;
      case 'T':
        final x1 = last == 'Q' && cx != null ? 2 * x - cx! : x;
        final y1 = last == 'Q' && cy != null ? 2 * y - cy! : y;
        x = ox + _num();
        y = oy + _num();
        path.quadraticBezierTo(x1, y1, x, y);
        cx = x1;
        cy = y1;
        last = 'Q';
        return;
      case 'A':
        final rx = _num(), ry = _num();
        final rotation = _num();
        final large = _flag();
        final sweep = _flag();
        x = ox + _num();
        y = oy + _num();
        path.arcToPoint(Offset(x, y),
            radius: Radius.elliptical(rx, ry),
            rotation: rotation,
            largeArc: large,
            clockwise: sweep);
        cx = cy = null;
      case 'Z':
        path.close();
        x = startX;
        y = startY;
        cx = cy = null;
    }
    last = cmd.toUpperCase();
  }
}
