import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../spil/spil.dart';

/// Ali je gumb Špil kje na zaslonu viden (ni skrit levo v pomični vrstici, ni pod drugim zaslonom).
/// Preveri se po vsakem izrisu, brez časovnikov.
class VidnostSpila {
  static final _gumbi = <BuildContext>{};
  static final skrit = ValueNotifier(true);
  static bool _poslusam = false;

  static void prijavi(BuildContext c) {
    _gumbi.add(c);
    if (_poslusam) return;
    _poslusam = true;
    SchedulerBinding.instance.addPersistentFrameCallback((_) => _preveri());
  }

  static void odjavi(BuildContext c) => _gumbi.remove(c);

  static bool _viden(BuildContext c) {
    if (!c.mounted) return false;
    if (!(ModalRoute.of(c)?.isCurrent ?? true)) return false;
    final box = c.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final sredina = box.localToGlobal(box.size.center(Offset.zero));
    final pomik = Scrollable.maybeOf(c)?.context.findRenderObject();
    if (pomik is RenderBox && pomik.attached && pomik.hasSize) {
      final okno = pomik.localToGlobal(Offset.zero) & pomik.size;
      if (!okno.contains(sredina)) return false;
    }
    final zaslon = MediaQuery.sizeOf(c);
    return sredina.dx >= 0 && sredina.dx <= zaslon.width && sredina.dy >= 0 && sredina.dy <= zaslon.height;
  }

  static void _preveri() {
    final s = !_gumbi.toList().any(_viden);
    if (s == skrit.value) return;
    // Sprememba po koncu izrisa (med izrisom se drevo ne sme spreminjati).
    SchedulerBinding.instance.addPostFrameCallback((_) => skrit.value = s);
    SchedulerBinding.instance.scheduleFrame();
  }
}

/// Prijavi gumb Špil za [VidnostSpila].
class SledenjeVidnosti extends StatefulWidget {
  const SledenjeVidnosti({super.key, required this.child});

  final Widget child;

  @override
  State<SledenjeVidnosti> createState() => _SledenjeVidnostiState();
}

class _SledenjeVidnostiState extends State<SledenjeVidnosti> {
  @override
  void initState() {
    super.initState();
    VidnostSpila.prijavi(context);
  }

  @override
  void dispose() {
    VidnostSpila.odjavi(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Majhne pike skrajno zgoraj levo, ko gumb Špil ni viden: sledilec ena (zelena WiFi, modra internet,
/// rdeča brez vodje), vodja po ena za vsakega sledilca, navpično.
class PikaSpila extends StatelessWidget {
  const PikaSpila({super.key, required this.spil});

  final Spil spil;

  static const zelena = Color(0xFF43A047);
  static const modra = Color(0xFF1E88E5);
  static const rdeca = Color(0xFFE53935);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([spil, VidnostSpila.skrit]),
    builder: (context, _) {
      if (!VidnostSpila.skrit.value) return const SizedBox.shrink();
      final pike = switch (spil.vloga) {
        VlogaSpila.vodja => [
          for (var i = 0; i < spil.sledilcev - spil.sledilcevPrekInterneta; i++) zelena,
          for (var i = 0; i < spil.sledilcevPrekInterneta; i++) modra,
        ],
        VlogaSpila.sledilec when spil.povezan => [spil.prekInterneta ? modra : zelena],
        VlogaSpila.sledilec => [rdeca],
        VlogaSpila.nic => const <Color>[],
      };
      if (pike.isEmpty) return const SizedBox.shrink();
      return IgnorePointer(
        child: Padding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 2, left: 2),
          child: Column(
            key: const ValueKey('pika-spila'),
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final b in pike)
                Container(
                  width: 5,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 2),
                  decoration: BoxDecoration(color: b, shape: BoxShape.circle),
                ),
            ],
          ),
        ),
      );
    },
  );
}
