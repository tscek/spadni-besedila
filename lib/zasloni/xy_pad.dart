import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../midi/luci.dart';
import '../midi/midi.dart';
import '../midi/ukazi.dart';
import '../midi/xy.dart';
import '../zvok_spila.dart';
import 'drsnik.dart';

/// Gumbi in pad: vodoravno pošilja CC osi X, navpično CC osi Y. Začne na sredini in ne pošlje nič,
/// dokler ga ne premakneš.
class XyPad extends StatefulWidget {
  const XyPad({super.key, required this.knjiznica});

  final KnjiznicaMidi knjiznica;

  @override
  State<XyPad> createState() => _XyPadState();
}

class _XyPadState extends State<XyPad> {
  Offset _v = const Offset(0.5, 0.5);
  bool _premaknjen = false;

  /// Izbrana skupina osi; zapomni se do zaprtja aplikacije.
  static int _skupina = 0;

  SkupinaXy? get _izbrana {
    final s = Midi.aplikacija.xy.skupine;
    return s.isEmpty ? null : s[_skupina.clamp(0, s.length - 1)];
  }

  late final _posiljalec = PosiljalecVrednosti(
    () {
      final s = _izbrana;
      final k = widget.knjiznica;
      if (s == null) return const <PoslaniUkaz>[];
      if (jeVse(s)) {
        return [PoslaniUkaz(MidiUkaz.xr('LUCI vse ${(_v.dx * 127).round()} ${((1 - _v.dy) * 127).round()}'), '')];
      }
      return [?ukazDrsnika(k, s.x, (_v.dx * 127).round()), ?ukazDrsnika(k, s.y, ((1 - _v.dy) * 127).round())];
    },
    widget.knjiznica,
    fx: true,
  );

  @override
  void dispose() {
    _posiljalec.dispose();
    super.dispose();
  }

  void _nastavi(Offset lokalno, double stranica) {
    setState(() {
      _v = Offset((lokalno.dx / stranica).clamp(0.0, 1.0), (lokalno.dy / stranica).clamp(0.0, 1.0));
      _premaknjen = true;
    });
    _posiljalec.premik();
  }

  /// Način urejanja: namesto skupin spodaj preseti luči in barve (zapomni se do zaprtja aplikacije).
  static bool _urejam = false;

  bool get _luci => widget.knjiznica.imeKanala(ShranjeneLuci.kanal).isNotEmpty;

  void _poslji(String zapis) => ZvokSpila.aplikacija.posljiMidiZapis(zapis, widget.knjiznica);

  /// »LUCI shrani N« samo za pade in barve izbrane skupine (Vse: vse).
  String _zapisShrani(int mesto) {
    final s = _izbrana;
    if (s == null || jeVse(s)) return 'LUCI shrani $mesto';
    final cc = <int>{
      for (final z in [s.x, s.y])
        if (ukazDrsnika(widget.knjiznica, z, 0) case final u? when u.ukaz.kanal == ShranjeneLuci.kanal) u.ukaz.stevilka,
    };
    final r = ShranjeneLuci.barvneSkupine(s.ime);
    return 'LUCI shrani $mesto cc=${cc.join(',')}${r.isEmpty ? '' : ' r=${r.join(',')}'}';
  }

  /// 10 shranjenih položajev luči QLC+: dotik pokliče, dolg pritisk shrani izbrano skupino.
  Widget _preseti(BuildContext context, {required int stolpcev}) {
    final s = _izbrana;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Dotik pokliče, dolg pritisk shrani ${s == null || jeVse(s) ? 'vse' : s.ime}',
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: stolpcev * 48.0,
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              for (var i = 1; i <= ShranjeneLuci.mest; i++)
                SizedBox(
                  width: 44,
                  height: 36,
                  child: OutlinedButton(
                    key: ValueKey('luci-mesto-$i'),
                    style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => _poslji('LUCI poklici $i'),
                    onLongPress: () {
                      _poslji(_zapisShrani(i));
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        SnackBar(
                          content: Text('${s == null || jeVse(s) ? 'Luči' : s.ime}: shranjeno na $i'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                    child: Text('$i'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static const _barveZaslona = [
    Colors.red,
    Colors.blue,
    Colors.green,
    Colors.white,
    Colors.purple,
    Colors.cyan,
    Colors.yellow,
    Colors.pink,
  ];

  /// 8 osnovnih barv za izbrano skupino (gobo, washi, spoti; Vse: vse tri) in Sredina.
  Widget _barve(BuildContext context, {required int stolpcev}) {
    final s = _izbrana;
    final skupine = s == null ? const <int>[] : ShranjeneLuci.barvneSkupine(s.ime);
    final luci = Midi.aplikacija.luci;
    final izbrana = skupine.isEmpty ? null : luci.barva(skupine.first);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (skupine.isNotEmpty) ...[
          Text('Barva', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          SizedBox(
            width: stolpcev * 44.0,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (var b = 0; b < ShranjeneLuci.barve.length; b++)
                  Tooltip(
                    message: ShranjeneLuci.barve[b],
                    child: InkWell(
                      key: ValueKey('luci-barva-$b'),
                      customBorder: const CircleBorder(),
                      onTap: () async {
                        await ZvokSpila.aplikacija.posljiMidi([
                          for (final sk in skupine)
                            PoslaniUkaz(
                              MidiUkaz(
                                ime: 'Luči barva ${ShranjeneLuci.barve[b]}',
                                vrsta: VrstaUkaza.nota,
                                kanal: ShranjeneLuci.kanal,
                                stevilka: ShranjeneLuci.nota(sk, b),
                                vrednost: 127,
                              ),
                              Midi.aplikacija.izhodLuci(0),
                            ),
                        ], knjiznica: widget.knjiznica);
                        if (mounted) setState(() {});
                      },
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: _barveZaslona[b],
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: izbrana == b ? Theme.of(context).colorScheme.onSurface : Colors.black26,
                            width: izbrana == b ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('luci-sredina'),
              onPressed: () => _poslji('LUCI sredina'),
              icon: const Icon(Icons.center_focus_strong, size: 18),
              label: const Text('Sredina'),
            ),
            OutlinedButton(
              key: const ValueKey('luci-ugasni-barve'),
              onPressed: () => _poslji('CC ${ShranjeneLuci.kanal} ${ShranjeneLuci.ccUgasniRocno} 127'),
              child: const Text('Ugasni barve'),
            ),
          ],
        ),
      ],
    );
  }

  void _izberi(int i) => setState(() {
    _skupina = i;
    _v = const Offset(0.5, 0.5);
    _premaknjen = false;
  });

  Widget _ploskev(double stranica, ThemeData tema) => GestureDetector(
    key: const ValueKey('xy-ploskev'),
    onPanDown: (d) => _nastavi(d.localPosition, stranica),
    onPanUpdate: (d) => _nastavi(d.localPosition, stranica),
    onPanEnd: (_) => _posiljalec.konec(),
    child: CustomPaint(
      size: Size.square(stranica),
      painter: XySlikar(_v, tema.colorScheme.primary, tema.colorScheme.surfaceContainerHighest),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final n = Midi.aplikacija.xy;
    final tema = Theme.of(context);
    if (!n.nastavljen) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'XY pad še ni nastavljen. Administrator ga nastavi v Nastavitve MIDI (skupine osi X in Y ter gumbi).',
        ),
      );
    }
    final urejam = _urejam && _luci;
    final izbrana = _izbrana;
    return LayoutBuilder(
      builder: (context, meje) {
        final siroko = meje.maxWidth > meje.maxHeight * 1.3 && meje.maxWidth >= 480;
        final vrh = Row(
          children: [
            if (_luci)
              IconButton(
                key: const ValueKey('xy-urejanje'),
                tooltip: urejam ? 'Nazaj na skupine' : 'Preseti in barve luči',
                isSelected: urejam,
                icon: const Icon(Icons.edit_outlined),
                selectedIcon: const Icon(Icons.edit),
                onPressed: () => setState(() => _urejam = !_urejam),
              ),
            if (urejam && n.skupine.length > 1)
              PopupMenuButton<int>(
                key: const ValueKey('xy-skupina-izbira'),
                tooltip: 'Skupina luči',
                onSelected: _izberi,
                itemBuilder: (_) => [
                  for (var i = 0; i < n.skupine.length; i++) PopupMenuItem(value: i, child: Text(n.skupine[i].ime)),
                ],
                child: Chip(label: Text(izbrana?.ime ?? ''), avatar: const Icon(Icons.arrow_drop_down, size: 18)),
              ),
            for (var i = 0; i < n.gumbi.length; i++) ...[
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.tonal(
                  key: ValueKey('xy-gumb-$i'),
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                  // Brez MIDI na tej napravi gre ukaz prek špila na napravo z efekti (PC).
                  onPressed: () => _poslji(n.gumbi[i].ukazi),
                  child: Text(n.gumbi[i].napis, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            if (n.gumbi.isEmpty) const Spacer(),
            // Prostor za gumb za zapiranje okna zgoraj desno.
            const SizedBox(width: 44),
          ],
        );
        final napis = izbrana == null
            ? const SizedBox.shrink()
            : Text(
                _premaknjen
                    ? 'X ${(_v.dx * 127).round()} · Y ${((1 - _v.dy) * 127).round()}'
                    : jeVse(izbrana)
                    ? 'Vse luči skupaj'
                    : [
                        if (izbrana.x.isNotEmpty) 'X: ${izbrana.x}',
                        if (izbrana.y.isNotEmpty) 'Y: ${izbrana.y}',
                      ].join(' · '),
                style: tema.textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
        final pad = izbrana == null
            ? const SizedBox.shrink()
            : LayoutBuilder(
                builder: (context, m) {
                  final stranica = math.max(80.0, math.min(m.maxWidth, m.maxHeight));
                  return Center(child: _ploskev(stranica, tema));
                },
              );
        final skupine = n.skupine.length < 2
            ? const SizedBox.shrink()
            : SizedBox(
                height: 40,
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < n.skupine.length; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: ChoiceChip(
                              key: ValueKey('xy-skupina-$i'),
                              label: Text(n.skupine[i].ime),
                              selected: i == _skupina.clamp(0, n.skupine.length - 1),
                              // Nova skupina začne na sredini in ne pošlje nič, dokler pada ne premakneš.
                              onSelected: (_) => _izberi(i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
        final Widget sredina;
        if (urejam && siroko) {
          sredina = Row(
            children: [
              SizedBox(
                width: 210,
                child: Center(child: SingleChildScrollView(child: _preseti(context, stolpcev: 4))),
              ),
              Expanded(child: pad),
              SizedBox(
                width: 210,
                child: Center(child: SingleChildScrollView(child: _barve(context, stolpcev: 4))),
              ),
            ],
          );
        } else if (urejam) {
          sredina = Column(
            children: [
              Expanded(child: pad),
              const SizedBox(height: 6),
              _preseti(context, stolpcev: 10),
              const SizedBox(height: 6),
              _barve(context, stolpcev: 8),
            ],
          );
        } else {
          sredina = pad;
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Column(
            children: [
              vrh,
              const SizedBox(height: 4),
              Expanded(child: sredina),
              const SizedBox(height: 4),
              napis,
              if (!urejam) skupine,
            ],
          ),
        );
      },
    );
  }
}

/// Skupina XY pada, ki premika vse luči skupaj (os X »LUCI vse«).
bool jeVse(SkupinaXy s) => s.x.trim().toUpperCase().startsWith('LUCI VSE');

/// Ploskev XY pada s piko (v: 0–1, zgoraj levo 0,0).
class XySlikar extends CustomPainter {
  XySlikar(this.v, this.barva, this.ozadje);

  final Offset v;
  final Color barva;
  final Color ozadje;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    canvas.drawRRect(r, Paint()..color = ozadje);
    final mreza = Paint()
      ..color = barva.withValues(alpha: 0.2)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(size.width * i / 4, 0), Offset(size.width * i / 4, size.height), mreza);
      canvas.drawLine(Offset(0, size.height * i / 4), Offset(size.width, size.height * i / 4), mreza);
    }
    final p = Offset(v.dx * size.width, v.dy * size.height);
    final crta = Paint()
      ..color = barva.withValues(alpha: 0.6)
      ..strokeWidth = 2;
    canvas.drawLine(Offset(p.dx, 0), Offset(p.dx, size.height), crta);
    canvas.drawLine(Offset(0, p.dy), Offset(size.width, p.dy), crta);
    canvas.drawCircle(p, 16, Paint()..color = barva);
    canvas.drawCircle(p, 6, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(XySlikar o) => o.v != v || o.barva != barva || o.ozadje != ozadje;
}
