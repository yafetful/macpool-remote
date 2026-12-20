import 'package:flutter/widgets.dart';

import 'svg_path.dart';
import 'theme.dart';

// The logo and the Mac mini illustration of the design, drawn from their
// SVG sources.

const _squircle = 'M45 24C45 25.83 45 27.66 44.99 29.63C44.98 31.59 44.99 '
    '33.71 44.74 35.97C44.49 38.24 43.88 40.69 42.28 42.28C40.69 43.88 38.24 '
    '44.49 35.97 44.74C33.71 44.99 31.59 44.98 29.63 44.99C27.66 45 25.83 45 '
    '24 45C22.17 45 20.34 45 18.37 44.99C16.41 44.98 14.29 44.99 12.03 '
    '44.74C9.76 44.49 7.31 43.88 5.72 42.28C4.12 40.69 3.51 38.24 3.26 '
    '35.97C3.01 33.71 3.02 31.59 3.01 29.63C3 27.66 3 25.83 3 24C3 22.17 3 '
    '20.34 3.01 18.37C3.02 16.41 3.01 14.29 3.26 12.03C3.51 9.76 4.12 7.31 '
    '5.72 5.72C7.31 4.12 9.76 3.51 12.03 3.26C14.29 3.01 16.41 3.02 18.37 '
    '3.01C20.34 3 22.17 3 24 3C25.83 3 27.66 3 29.63 3.01C31.59 3.02 33.71 '
    '3.01 35.97 3.26C38.24 3.51 40.69 4.12 42.28 5.72C43.88 7.31 44.49 9.76 '
    '44.74 12.03C44.99 14.29 44.98 16.41 44.99 18.37C45 20.34 45 22.17 45 24Z';
const _dot = 'M37.5 33.0a4.5 4.5 0 1 0 -9.0 0a4.5 4.5 0 1 0 9.0 0Z';

final _squirclePath = parseSvgPath(_squircle);
final _dotPath = parseSvgPath(_dot);

/// The MacPool Remote mark: a blue rounded square with a white dot.
class MacPoolMark extends StatelessWidget {
  const MacPoolMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
            size: Size.square(size), painter: const _MarkPainter()),
      );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // viewBox 3 3 42 42
    canvas.save();
    canvas.scale(size.width / 42);
    canvas.translate(-3, -3);
    canvas.drawPath(
        _squirclePath, Paint()..color = MacPoolTokens.brandBlue);
    canvas.drawPath(_dotPath, Paint()..color = MacPoolTokens.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}

/// The logo: the mark and the word mark, laid out as in the logo files
/// (600 x 120). [width] is the logo's width.
class MacPoolLogo extends StatelessWidget {
  const MacPoolLogo({super.key, this.width = 180});

  final double width;

  @override
  Widget build(BuildContext context) {
    final t = context.mp;
    final k = width / 600;
    return Semantics(
      label: 'MacPool Remote',
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: 120 * k,
          child: Stack(
            children: [
              Positioned(
                left: (4 + 3 * 2.25) * k,
                top: (6 + 3 * 2.25) * k,
                child: MacPoolMark(size: 42 * 2.25 * k),
              ),
              Positioned(
                left: 122 * k,
                top: 0,
                bottom: 0,
                right: 0,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'MacPool Remote',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: context.mpText.body.copyWith(
                      fontSize: 50 * k,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.1 * k,
                      color: t.logoText,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final _miniPort = parseSvgPath('M16 55h84v7c0 9-84 9-84 0Z');
final _miniBody =
    parseSvgPath('M4 31h108v22c0 7-5 10-14 10H18c-9 0-14-3-14-10Z');
final _miniLid = parseSvgPath('M4 32Q4 29 7 25l11-14q3-4 11-4h58q8 0 11 4l11 '
    '14q3 4 3 7c0 5-6 7-14 7H18C10 39 4 37 4 32Z');
final _miniRim = parseSvgPath('M6 36Q9 39 19 39H97Q107 39 110 36');

/// The Mac mini illustration (116 x 76). Greyed out when [faded].
class MacMiniArt extends StatelessWidget {
  const MacMiniArt({super.key, this.width = 72, this.faded = false});

  final double width;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final art = CustomPaint(
      size: Size(width, width * 76 / 116),
      painter: _MiniPainter(context.mp),
    );
    return Semantics(
      label: 'Mac mini',
      image: true,
      child: ExcludeSemantics(
        child: faded ? Opacity(opacity: 0.42, child: art) : art,
      ),
    );
  }
}

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.t);

  final MacPoolTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 116);
    canvas.drawPath(_miniPort, Paint()..color = t.machinePort);

    final bodyBounds = _miniBody.getBounds();
    canvas.drawPath(
      _miniBody,
      Paint()
        ..shader = LinearGradient(
          colors: [
            t.machineSide,
            t.machineFace,
            t.machineLight,
            t.machineFace,
            t.machineSide,
          ],
          stops: const [0, 0.065, 0.27, 0.88, 1],
        ).createShader(bodyBounds),
    );
    canvas.drawPath(
      _miniBody,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = t.machineSide,
    );

    // x1=0 y1=0 x2=0.9 y2=0.4 in the lid's bounding box.
    final lid = _miniLid.getBounds();
    canvas.drawPath(
      _miniLid,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment(-1 + 0.9 * 2, -1 + 0.4 * 2),
          colors: [t.machineTop, t.machineEdge],
        ).createShader(lid),
    );
    canvas.drawPath(
      _miniLid,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = t.machineFace,
    );
    canvas.drawPath(
      _miniRim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = t.machineTop,
    );

    final port = Paint()..color = t.machinePort;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(20, 50, 8, 2.5), const Radius.circular(1.25)),
        port);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(33, 50, 8, 2.5), const Radius.circular(1.25)),
        port);
    canvas.drawCircle(const Offset(85, 51), 2.2, port);
    canvas.drawCircle(
        const Offset(95, 51), 1.4, Paint()..color = MacPoolTokens.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MiniPainter old) => old.t != t;
}
