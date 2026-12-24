import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The evening sky behind what matters now. It turns to a calm night when
/// nobody needs anything.
class Sky extends StatelessWidget {
  const Sky({
    super.key,
    required this.child,
    this.calm = false,
    this.padding = const EdgeInsets.fromLTRB(16, 6, 16, 18),
  });

  final Widget child;
  final bool calm;
  final EdgeInsets padding;

  static const _dusk = [
    Color(0xFF0D3A4A),
    Color(0xFF235660),
    Color(0xFF96544F),
    Color(0xFFA9574A),
  ];
  static const _night = [
    Color(0xFF071C2B),
    Color(0xFF0C3441),
    Color(0xFF17525A),
  ];

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = still ? Duration.zero : const Duration(milliseconds: 900);
    final theme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ClipRect(
        child: Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: _dusk,
                    stops: [0, .42, .84, 1],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: calm ? 1 : 0,
                duration: duration,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: _night,
                      stops: [0, .62, 1],
                    ),
                  ),
                ),
              ),
            ),
            AnimatedPositioned(
              duration: duration,
              curve: Curves.easeInOut,
              top: MediaQuery.paddingOf(context).top + (calm ? 58 : 52),
              right: calm ? 18 : -18,
              child: AnimatedContainer(
                duration: duration,
                width: calm ? 42 : 84,
                height: calm ? 42 : 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: calm
                      ? const Color(0xFFF4EFD9)
                      : const Color(0xFFFFBE8A),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: calm ? 46 : 90,
              child: const CustomPaint(painter: _Hills()),
            ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: padding,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Colors.white),
                  child: Theme(
                    data: theme.copyWith(
                      textTheme: theme.textTheme.apply(
                        bodyColor: Colors.white,
                        displayColor: Colors.white,
                      ),
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hills extends CustomPainter {
  const _Hills();

  @override
  void paint(Canvas canvas, Size size) {
    double x(double v) => v / 400 * size.width;
    double y(double v) => v / 90 * size.height;
    canvas.drawPath(
      Path()
        ..moveTo(0, y(50))
        ..quadraticBezierTo(x(90), y(10), x(190), y(42))
        ..quadraticBezierTo(x(290), y(74), x(400), y(26))
        ..lineTo(x(400), size.height)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = const Color(0x800A2F38),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, y(72))
        ..quadraticBezierTo(x(120), y(38), x(240), y(66))
        ..quadraticBezierTo(x(340), y(88), x(400), y(54))
        ..lineTo(x(400), size.height)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = const Color(0xFF08262E),
    );
  }

  @override
  bool shouldRepaint(_Hills oldDelegate) => false;
}

/// A white button for use on the sky.
ButtonStyle skyButtonStyle() => FilledButton.styleFrom(
  backgroundColor: Colors.white,
  foregroundColor: const Color(0xFF0F2B2A),
);
