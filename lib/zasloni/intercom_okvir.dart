import 'package:flutter/material.dart';

import '../mikser/mikser.dart';

/// Rdeč okvir čez celo aplikacijo, ko ima kdo vklopljen intercom; zgoraj na sredini je, kdo govori.
class IntercomOkvir extends StatelessWidget {
  const IntercomOkvir({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Mikser.aplikacija,
    builder: (context, _) {
      final g = Mikser.aplikacija.govorijo;
      if (g.isEmpty) return const SizedBox.shrink();
      return IgnorePointer(
        key: const ValueKey('intercom-okvir'),
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _RisarOkvirja())),
            Align(
              alignment: Alignment.topCenter,
              child: SafeArea(
                child: Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                  decoration: BoxDecoration(color: Colors.red.shade700, borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    'Intercom: ${g.join(', ')}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Rob je močno rdeč, proti sredini prehaja v prosojno.
class _RisarOkvirja extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    const sirina = 36.0;
    final barve = [Colors.red.withValues(alpha: 0.9), Colors.red.withValues(alpha: 0)];
    void pas(Rect r, Alignment od, Alignment do_) =>
        c.drawRect(r, Paint()..shader = LinearGradient(begin: od, end: do_, colors: barve).createShader(r));
    pas(Rect.fromLTWH(0, 0, s.width, sirina), Alignment.topCenter, Alignment.bottomCenter);
    pas(Rect.fromLTWH(0, s.height - sirina, s.width, sirina), Alignment.bottomCenter, Alignment.topCenter);
    pas(Rect.fromLTWH(0, 0, sirina, s.height), Alignment.centerLeft, Alignment.centerRight);
    pas(Rect.fromLTWH(s.width - sirina, 0, sirina, s.height), Alignment.centerRight, Alignment.centerLeft);
  }

  @override
  bool shouldRepaint(_RisarOkvirja o) => false;
}
