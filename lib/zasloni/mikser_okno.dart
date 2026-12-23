import 'package:flutter/material.dart';

import '../mikser/idca.dart';
import '../mikser/mikser.dart';
import '../mikser/osc.dart';
import '../nastavitve.dart';
import 'fx_panel.dart';

/// Ali je okno mešalke odprto (gumb v orodni vrstici).
abstract final class MikserPrikaz {
  static final odprt = ValueNotifier(false);

  /// Izbran pogled: 0 = glavni mix (LR), 1–6 = AUX; null = kot v nastavitvah (moj AUX).
  static final pogled = ValueNotifier<int?>(null);
}

/// Gumb mešalke v orodni vrstici: odpre ali zapre okno s fejderji.
class MikserGumb extends StatelessWidget {
  const MikserGumb({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([MikserPrikaz.odprt, Mikser.aplikacija]),
    builder: (context, _) {
      final odprt = MikserPrikaz.odprt.value;
      final m = Mikser.aplikacija;
      return IconButton(
        key: const ValueKey('mikser'),
        tooltip: m.povezan ? 'Mešalka XR18' : 'Mešalka XR18 (ni povezave)',
        isSelected: odprt,
        onPressed: () {
          MikserPrikaz.odprt.value = !odprt;
          if (!odprt) FxPrikaz.odprt.value = false;
        },
        icon: Badge(
          isLabelVisible: !m.povezan,
          smallSize: 8,
          backgroundColor: Colors.orange,
          child: const Icon(Icons.tune),
        ),
      );
    },
  );
}

/// Okno mešalke: trakovi s fejderji (glavni mix ali AUX), mute in »mix on«; vrstica se pomika levo-desno.
class MikserOkno extends StatelessWidget {
  const MikserOkno({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Mikser.aplikacija, Nastavitve.aplikacija, MikserPrikaz.pogled]),
    builder: (context, _) {
      final m = Mikser.aplikacija;
      final n = Nastavitve.aplikacija;
      final tema = Theme.of(context);
      final mojAux = n.mikserAux;
      final pogled = n.mikserSamoAux && mojAux > 0 ? mojAux : (MikserPrikaz.pogled.value ?? mojAux);
      final izbrani = n.mikserTrakovi.toSet();
      final viri = [
        for (final t in Trak.viri)
          if (izbrani.isEmpty || izbrani.contains(t.id)) t,
      ];
      final glavni = pogled == 0 ? Trak.glavni : Trak.aux(pogled);
      final skupine = m.skupine;
      final trakovi = <Widget>[
        for (var i = 0; i < skupine.length; i++) _TrakIdca(st: i + 1, skupina: skupine[i]),
        for (final t in viri) _TrakMesalke(trak: t, aux: pogled),
        _TrakMesalke(trak: glavni, aux: 0, glavni: true),
      ];
      // Brez mešalke je okno sivo in zaklenjeno, da se nič ne pošlje na slepo.
      final sporocilo = m.povezan
          ? null
          : !m.vidno && n.mikserIp.isEmpty
          ? 'Ni povezano: na vodji vpiši naslov IP v Nastavitve → Mešalka XR18'
          : 'Ni povezave z XR18${m.napaka != null ? ': ${m.napaka}' : ''}';
      return Material(
        key: const ValueKey('mikser-okno'),
        elevation: 8,
        color: tema.colorScheme.surfaceContainerHigh,
        child: Column(
          children: [
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Icon(Icons.circle, size: 10, color: m.povezan ? Colors.green : Colors.orange),
                  const SizedBox(width: 6),
                  Text('XR18', style: tema.textTheme.titleSmall),
                  const SizedBox(width: 8),
                  Expanded(
                    child: n.mikserSamoAux && mojAux > 0
                        ? Text('Moj AUX $mojAux', style: tema.textTheme.labelLarge)
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (var a = 0; a <= 6; a++)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: ChoiceChip(
                                      key: ValueKey('mikser-pogled-$a'),
                                      visualDensity: VisualDensity.compact,
                                      label: Text(a == 0 ? 'LR' : m.ime(Trak.aux(a))),
                                      selected: pogled == a,
                                      onSelected: (_) => MikserPrikaz.pogled.value = a,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                  ),
                  IconButton(
                    tooltip: 'Zapri',
                    icon: const Icon(Icons.close),
                    onPressed: () => MikserPrikaz.odprt.value = false,
                  ),
                ],
              ),
            ),
            if (sporocilo != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Text(
                  sporocilo,
                  key: const ValueKey('mikser-ni-povezave'),
                  style: TextStyle(color: tema.colorScheme.error),
                ),
              ),
            Expanded(
              child: Opacity(
                opacity: m.povezan ? 1 : 0.4,
                child: ListView(
                  // Pomikanje deluje tudi brez povezave, fejderji in gumbi pa ne.
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  children: trakovi,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

Color _barva(int i) => Color(barvaTraku(i));

/// En trak: ime v barvi z mešalke, fejder (glavni ali pošiljanje na AUX), mute in »mix on«.
class _TrakMesalke extends StatelessWidget {
  const _TrakMesalke({required this.trak, required this.aux, this.glavni = false});

  final Trak trak;
  final int aux;
  final bool glavni;

  @override
  Widget build(BuildContext context) {
    final m = Mikser.aplikacija;
    final aktivno = m.povezan;
    final naslov = trak.fejderZa(aux);
    final f = m.fejder(naslov);
    final vklop = m.vklopljen(trak.vklop);
    final barva = _barva(m.barva(trak));
    final tema = Theme.of(context);
    return _Okvir(
      kljuc: 'trak-${trak.id}',
      ime: m.ime(trak),
      barva: barva,
      glavni: glavni,
      fejder: Stack(
        children: [
          Positioned.fill(
            child: _Fejder(
              kljuc: 'fejder-${trak.id}',
              vrednost: f,
              barva: barva,
              onChanged: aktivno ? (v) => m.nastavi(naslov, v) : null,
              privzeto: 0.75,
            ),
          ),
          Positioned(right: 5, top: 14, bottom: 14, width: 5, child: _Merilnik(trak: trak.id)),
        ],
      ),
      vrednost: aktivno ? dbBesedilo(dbIzFejderja(f)) : '—',
      gumbi: [
        _Gumb(
          kljuc: 'mute-${trak.id}',
          napis: 'M',
          vklopljen: !vklop,
          barva: Colors.red,
          onTap: aktivno ? () => m.preklopi(trak.vklop) : null,
        ),
        if (aux == 0 && trak.jeVir)
          _Gumb(
            kljuc: 'lr-${trak.id}',
            napis: 'LR',
            vklopljen: m.vklopljen(trak.lr),
            barva: Colors.green,
            onTap: aktivno ? () => m.preklopi(trak.lr) : null,
          )
        else
          SizedBox(height: tema.visualDensity == VisualDensity.compact ? 28 : 32),
      ],
    );
  }
}

/// Raven signala traku (zelena, rumena od −12 dB, rdeča od −3 dB).
class _Merilnik extends StatelessWidget {
  const _Merilnik({required this.trak});

  final String trak;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Mikser.aplikacija.meritve,
    builder: (context, m, _) {
      final v = m[trak] ?? 0;
      final barva = v > 0.95 ? Colors.red : (v > 0.8 ? Colors.amber : Colors.green);
      return DecoratedBox(
        key: ValueKey('merilnik-$trak'),
        decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(2)),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            heightFactor: v,
            widthFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(color: barva, borderRadius: BorderRadius.circular(2)),
            ),
          ),
        ),
      );
    },
  );
}

/// Virtualni DCA: fejder premika vse trakove skupine za enako število dB (0 dB = brez dviga).
class _TrakIdca extends StatelessWidget {
  const _TrakIdca({required this.st, required this.skupina});

  final int st;
  final Idca skupina;

  @override
  Widget build(BuildContext context) {
    final m = Mikser.aplikacija;
    final db = m.idca[st] ?? 0;
    const barva = Colors.deepPurple;
    return _Okvir(
      kljuc: 'idca-$st',
      ime: skupina.ime.isEmpty ? 'iDCA $st' : skupina.ime,
      barva: barva,
      fejder: _Fejder(
        kljuc: 'fejder-idca-$st',
        vrednost: fejderIzDb(db),
        barva: barva,
        najmanj: fejderIzDb(-30),
        onChanged: m.povezan ? (v) => m.nastaviIdca(st, (dbIzFejderja(v) * 2).roundToDouble() / 2) : null,
        privzeto: 0.75,
      ),
      vrednost: db == 0 ? '0 dB' : dbBesedilo(db),
      gumbi: [
        Text(skupina.aux == 0 ? 'LR' : 'AUX ${skupina.aux}', style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 20),
      ],
    );
  }
}

class _Okvir extends StatelessWidget {
  const _Okvir({
    required this.kljuc,
    required this.ime,
    required this.barva,
    required this.fejder,
    required this.vrednost,
    required this.gumbi,
    this.glavni = false,
  });

  final String kljuc;
  final String ime;
  final Color barva;
  final Widget fejder;
  final String vrednost;
  final List<Widget> gumbi;
  final bool glavni;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Container(
      key: ValueKey(kljuc),
      width: 68,
      margin: EdgeInsets.only(right: 6, left: glavni ? 10 : 0),
      decoration: BoxDecoration(
        color: glavni ? tema.colorScheme.surfaceContainerHighest : tema.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            decoration: BoxDecoration(
              color: barva,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: Text(
              ime,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: barva.computeLuminance() > 0.5 ? Colors.black : Colors.white,
              ),
            ),
          ),
          Expanded(child: fejder),
          Text(vrednost, style: tema.textTheme.labelSmall),
          const SizedBox(height: 2),
          ...gumbi,
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _Gumb extends StatelessWidget {
  const _Gumb({required this.kljuc, required this.napis, required this.vklopljen, required this.barva, this.onTap});

  final String kljuc;
  final String napis;
  final bool vklopljen;
  final Color barva;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: SizedBox(
      width: 52,
      height: 29,
      child: Material(
        color: vklopljen ? barva : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          key: ValueKey(kljuc),
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Center(
            child: Text(
              napis,
              style: TextStyle(fontWeight: FontWeight.bold, color: vklopljen ? Colors.white : null),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Navpičen fejder: premakne se samo z vlečenjem (dotik ne skoči), dvojni tap postavi 0 dB.
class _Fejder extends StatefulWidget {
  const _Fejder({
    required this.kljuc,
    required this.vrednost,
    required this.barva,
    required this.onChanged,
    required this.privzeto,
    this.najmanj = 0,
  });

  final String kljuc;
  final double vrednost;
  final Color barva;
  final ValueChanged<double>? onChanged;
  final double privzeto;
  final double najmanj;

  @override
  State<_Fejder> createState() => _FejderState();
}

class _FejderState extends State<_Fejder> {
  double? _vlecem;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, meje) {
      const rob = 14.0;
      final visina = (meje.maxHeight - 2 * rob).clamp(1.0, double.infinity);
      final v = _vlecem ?? widget.vrednost;
      final tema = Theme.of(context);
      final ob = widget.onChanged;
      return GestureDetector(
        key: ValueKey(widget.kljuc),
        behavior: HitTestBehavior.opaque,
        onDoubleTap: ob == null ? null : () => ob(widget.privzeto),
        onVerticalDragStart: ob == null ? null : (_) => setState(() => _vlecem = widget.vrednost),
        onVerticalDragUpdate: ob == null
            ? null
            : (d) {
                final nov = ((_vlecem ?? widget.vrednost) - d.delta.dy / visina).clamp(widget.najmanj, 1.0);
                setState(() => _vlecem = nov);
                ob(nov);
              },
        onVerticalDragEnd: (_) => setState(() => _vlecem = null),
        onVerticalDragCancel: () => setState(() => _vlecem = null),
        child: CustomPaint(
          size: Size.infinite,
          painter: _RisarFejderja(
            vrednost: v,
            barva: widget.barva,
            ozadje: tema.colorScheme.outlineVariant,
            oznaka: tema.colorScheme.onSurfaceVariant,
            rob: rob,
            nic: widget.privzeto,
          ),
        ),
      );
    },
  );
}

class _RisarFejderja extends CustomPainter {
  _RisarFejderja({
    required this.vrednost,
    required this.barva,
    required this.ozadje,
    required this.oznaka,
    required this.rob,
    required this.nic,
  });

  final double vrednost;
  final Color barva;
  final Color ozadje;
  final Color oznaka;
  final double rob;
  final double nic;

  @override
  void paint(Canvas c, Size s) {
    final x = s.width / 2;
    final h = s.height - 2 * rob;
    double y(double v) => rob + h * (1 - v);
    final tir = Paint()
      ..color = ozadje
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(x, y(0)), Offset(x, y(1)), tir);
    c.drawLine(
      Offset(x, y(0)),
      Offset(x, y(vrednost)),
      Paint()
        ..color = barva.withValues(alpha: 0.7)
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    // Oznaka 0 dB.
    c.drawLine(
      Offset(x - 16, y(nic)),
      Offset(x - 8, y(nic)),
      Paint()
        ..color = oznaka
        ..strokeWidth = 2,
    );
    final rocica = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(x, y(vrednost)), width: 40, height: 22),
      const Radius.circular(5),
    );
    c.drawRRect(rocica, Paint()..color = const Color(0xFF424242));
    c.drawLine(
      Offset(x - 14, y(vrednost)),
      Offset(x + 14, y(vrednost)),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_RisarFejderja o) => o.vrednost != vrednost || o.barva != barva || o.ozadje != ozadje;
}
