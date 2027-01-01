import 'package:flutter/material.dart';

import '../mikser/idca.dart';
import '../mikser/mikser.dart';
import '../mikser/osc.dart';
import '../mikser/pogled.dart';
import '../nastavitve.dart';
import 'fx_panel.dart';
import 'govori.dart';
import 'mikser_nastavitve.dart' show urediPogledMikserja;
import '../mikser/ikone.dart';
import 'nastavitve_gumbov.dart';

/// Ali je okno mešalke odprto (gumb v orodni vrstici).
abstract final class MikserPrikaz {
  static final odprt = ValueNotifier(false);

  /// Izbran zavihek (ID); null = prvi viden zavihek.
  static final pogled = ValueNotifier<String?>(null);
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
      return DolgPritisk(
        kaj: NastavitevGumba.mikser,
        child: IconButton(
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
            // Fejderji navpično; rdeča, ko je okno odprto (kot FX).
            child: RotatedBox(quarterTurns: 1, child: Icon(Icons.tune, color: odprt ? Colors.red : null)),
          ),
        ),
      );
    },
  );
}

/// Okno mešalke: zavihki (LR, AUX, svoji) s trakovi v izbranem vrstnem redu; vrstica se pomika levo-desno.
class MikserOkno extends StatelessWidget {
  const MikserOkno({super.key, this.zapri = true});

  /// Gumb za zapiranje (tonski tehnik ima okno čez cel zaslon, brez zapiranja).
  final bool zapri;

  /// Ali je član administrator (meni za dovoljenje tonskemu tehniku); nastavi main.
  static bool Function() jeAdmin = () => false;

  static String _ura(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${t.day}. ${t.month}. ${t.hour}:${t.minute.toString().padLeft(2, '0')}';
  }

  static Future<void> _uredi(BuildContext context, PogledMikserja? p) async {
    final id = await urediPogledMikserja(context, p);
    if (id != null) MikserPrikaz.pogled.value = id;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Mikser.aplikacija, Nastavitve.aplikacija, MikserPrikaz.pogled]),
    builder: (context, _) {
      final m = Mikser.aplikacija;
      final n = Nastavitve.aplikacija;
      final tema = Theme.of(context);
      final vidni = [
        for (final p in n.mikserPogledi)
          if (p.viden) p,
      ];
      final pogled =
          vidni.where((p) => p.id == MikserPrikaz.pogled.value).firstOrNull ??
          vidni.firstOrNull ??
          const PogledMikserja(id: 'lr');
      final skupine = m.skupine;
      final trakovi = <({String id, Widget Function(double sirina) gradnik})>[
        for (final id in pogled.trakovi)
          if (PogledMikserja.stIdca(id) case final st?)
            if (st >= 1 && st <= skupine.length)
              (id: id, gradnik: (s) => _TrakIdca(st: st, skupina: skupine[st - 1], sirina: s))
            else
              ...[]
          else if (Trak.zId(id) case final t?)
            (id: id, gradnik: (s) => _TrakMesalke(trak: t, aux: pogled.aux, glavni: !t.jeVir, sirina: s)),
      ];
      // Brez mešalke je okno sivo in zaklenjeno, da se nič ne pošlje na slepo.
      final sporocilo = m.povezan
          ? null
          : !m.vidno && n.mikserIp.isEmpty
          ? 'Ni povezano: na vodji vpiši naslov IP v Nastavitve → Naprave → Mešalka XR18'
          : 'Ni povezave z XR18${m.napaka != null ? ': ${m.napaka}' : ''}';
      return Material(
        key: const ValueKey('mikser-okno'),
        // Kot FX panel: izrazita obroba in senca, da se okno loči od besedila.
        elevation: 16,
        shadowColor: Colors.black,
        color: tema.colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
          side: BorderSide(color: tema.colorScheme.primary, width: 3),
        ),
        clipBehavior: Clip.antiAlias,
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
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final p in vidni)
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              // Dolg pritisk odpre urejanje zavihka (kanali, vrstni red, ime).
                              child: GestureDetector(
                                onLongPress: m.jeTehnik() ? null : () => _uredi(context, p),
                                child: ChoiceChip(
                                  key: ValueKey('mikser-pogled-${p.id}'),
                                  visualDensity: VisualDensity.compact,
                                  label: Text(imePogleda(p)),
                                  selected: p.id == pogled.id,
                                  onSelected: (_) => MikserPrikaz.pogled.value = p.id,
                                ),
                              ),
                            ),
                          if (!m.jeTehnik())
                            IconButton(
                              key: const ValueKey('mikser-nov-pogled'),
                              tooltip: 'Nov zavihek',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.add),
                              onPressed: () => _uredi(context, null),
                            ),
                        ],
                      ),
                    ),
                  ),
                  // Govori in Poslušaj (tehnik ju ima zgoraj v vrstici).
                  if (zapri) const GovoriGumb(),
                  if (jeAdmin())
                    PopupMenuButton<String>(
                      key: const ValueKey('mikser-meni'),
                      tooltip: 'Več',
                      onSelected: (v) {
                        if (v == 'tehnik') m.dovoliTehniku(!m.tehnikSme);
                      },
                      itemBuilder: (_) => [
                        CheckedPopupMenuItem(
                          key: const ValueKey('mikser-tehnik'),
                          value: 'tehnik',
                          checked: m.tehnikSme,
                          child: Text(
                            m.tehnikSme
                                ? 'Mizo ureja tudi tonski tehnik (do ${_ura(m.tehnikDo)})'
                                : 'Mizo ureja tudi tonski tehnik (24 ur)',
                          ),
                        ),
                      ],
                    ),
                  if (zapri)
                    IconButton(
                      tooltip: 'Zapri',
                      icon: const Icon(Icons.close),
                      onPressed: () => MikserPrikaz.odprt.value = false,
                    ),
                ],
              ),
            ),
            if (m.zaklenjenTehniku)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Text(
                  'Samo ogled: urejanje mize za ta špil dovoli administrator (meni ⋮ v oknu mešalke).',
                  key: const ValueKey('mikser-tehnik-zaklenjeno'),
                  style: tema.textTheme.bodySmall,
                ),
              ),
            if (m.povezan && m.berem)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(
                  children: [
                    Text(
                      m.beremVseh > 0 ? 'Berem mizo… ${m.beremPrebrano}/${m.beremVseh}' : 'Vodja bere mizo…',
                      style: tema.textTheme.bodySmall,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: LinearProgressIndicator(
                        key: const ValueKey('mikser-berem'),
                        value: m.beremVseh > 0 ? m.beremPrebrano / m.beremVseh : null,
                      ),
                    ),
                  ],
                ),
              ),
            if (m.povezan && !m.berem && m.neprebranih > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'Z mize ni prišlo ${m.neprebranih} vrednosti; ti trakovi se popravijo ob prvi spremembi.',
                  key: const ValueKey('mikser-neprebrano'),
                  style: tema.textTheme.bodySmall,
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
                opacity: m.pripravljen ? 1 : 0.4,
                child: trakovi.isEmpty
                    ? const Center(child: Text('Ta zavihek nima trakov (Nastavitve → Naprave → Mešalka XR18)'))
                    : LayoutBuilder(
                        builder: (context, meje) {
                          const rob = 8.0;
                          final na = n.mikserSirina;
                          final prostor = meje.maxWidth - 2 * rob;
                          final sirina = switch (na) {
                            -1 => prostor / trakovi.length,
                            > 0 => prostor / na,
                            _ => 74.0,
                          }.clamp(30.0, 200.0);
                          return ListView(
                            // Pomikanje deluje tudi brez povezave, fejderji in gumbi pa ne.
                            key: ValueKey('mikser-trakovi-${pogled.id}'),
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.fromLTRB(rob, 4, rob, 8),
                            children: [for (final t in trakovi) t.gradnik(sirina)],
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Ime zavihka: svoje ime ali LR / ime AUX-a z mešalke.
String imePogleda(PogledMikserja p) =>
    p.ime.isNotEmpty ? p.ime : (p.aux == 0 ? 'LR' : Mikser.aplikacija.ime(Trak.aux(p.aux)));

Color _barva(int i) => Color(barvaTraku(i));

/// En trak: ime v barvi z mešalke, zgoraj »mix on« (LR), fejder (glavni ali pošiljanje na AUX), spodaj mute.
/// Gumba sta narazen, da ne zgrešiš.
class _TrakMesalke extends StatelessWidget {
  const _TrakMesalke({required this.trak, required this.aux, required this.sirina, this.glavni = false});

  final Trak trak;
  final int aux;
  final double sirina;
  final bool glavni;

  @override
  Widget build(BuildContext context) {
    final m = Mikser.aplikacija;
    final aktivno = m.pripravljen;
    final naslov = trak.fejderZa(aux);
    final f = m.fejder(naslov);
    final vklop = m.vklopljen(trak.vklop);
    final barva = _barva(m.barva(trak));
    return _Okvir(
      kljuc: 'trak-${trak.id}',
      ime: m.ime(trak),
      ikona: ikonaTraka(m.ikona(trak)),
      barva: barva,
      glavni: glavni,
      sirina: sirina,
      zgoraj: aux == 0 && trak.jeVir
          ? _Gumb(
              kljuc: 'lr-${trak.id}',
              napis: 'LR',
              vklopljen: m.vklopljen(trak.lr),
              barva: Colors.green,
              sirina: sirina,
              onTap: aktivno ? () => m.preklopi(trak.lr) : null,
            )
          : null,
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
          Positioned(right: 4, top: 14, bottom: 14, width: 5, child: _Merilnik(trak: trak.id)),
        ],
      ),
      vrednost: aktivno ? dbBesedilo(dbIzFejderja(f)) : '—',
      spodaj: _Gumb(
        kljuc: 'mute-${trak.id}',
        napis: 'M',
        vklopljen: !vklop,
        barva: Colors.red,
        sirina: sirina,
        visok: true,
        onTap: aktivno ? () => m.preklopi(trak.vklop) : null,
      ),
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

/// Virtualni DCA: fejder premika vse trakove skupine za enako število dB (0 dB = brez dviga), M utiša vse.
class _TrakIdca extends StatelessWidget {
  const _TrakIdca({required this.st, required this.skupina, required this.sirina});

  final int st;
  final Idca skupina;
  final double sirina;

  @override
  Widget build(BuildContext context) {
    final m = Mikser.aplikacija;
    final db = m.idca[st] ?? 0;
    const barva = Colors.deepPurple;
    return _Okvir(
      kljuc: 'idca-$st',
      ime: skupina.ime.isEmpty ? 'iDCA $st' : skupina.ime,
      barva: barva,
      sirina: sirina,
      zgoraj: SizedBox(
        height: 29,
        child: Center(
          child: Text(
            skupina.aux == 0 ? 'iDCA LR' : 'iDCA AUX ${skupina.aux}',
            maxLines: 1,
            overflow: TextOverflow.fade,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ),
      fejder: _Fejder(
        kljuc: 'fejder-idca-$st',
        vrednost: fejderIzDb(db),
        barva: barva,
        onChanged: m.pripravljen
            ? (v) => m.nastaviIdca(st, v <= 0 ? -90 : (dbIzFejderja(v) * 2).roundToDouble() / 2)
            : null,
        privzeto: 0.75,
      ),
      vrednost: db == 0 ? '0 dB' : dbBesedilo(db),
      spodaj: _Gumb(
        kljuc: 'mute-idca-$st',
        napis: 'M',
        vklopljen: m.idcaUtisan(st),
        barva: Colors.red,
        sirina: sirina,
        visok: true,
        onTap: m.pripravljen ? () => m.preklopiMuteIdca(st) : null,
      ),
    );
  }
}

class _Okvir extends StatelessWidget {
  const _Okvir({
    required this.kljuc,
    required this.ime,
    this.ikona,
    required this.barva,
    required this.fejder,
    required this.vrednost,
    required this.sirina,
    this.zgoraj,
    this.spodaj,
    this.glavni = false,
  });

  final String kljuc;
  final String ime;

  /// Ikona traku z mize (null: brez).
  final IconData? ikona;
  final Color barva;
  final Widget fejder;
  final String vrednost;
  final double sirina;
  final Widget? zgoraj;
  final Widget? spodaj;
  final bool glavni;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ozek = sirina < 52;
    return Container(
      key: ValueKey(kljuc),
      width: sirina - 4,
      margin: const EdgeInsets.only(right: 4),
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
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (ikona != null && !ozek) ...[
                  Icon(ikona, size: 13, color: barva.computeLuminance() > 0.5 ? Colors.black : Colors.white),
                  const SizedBox(width: 2),
                ],
                Flexible(
                  child: Text(
                    ime,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: ozek ? 10 : 12,
                      fontWeight: FontWeight.bold,
                      color: barva.computeLuminance() > 0.5 ? Colors.black : Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Mix on zgoraj (ali prazen prostor iste višine), da so fejderji poravnani.
          zgoraj ?? const SizedBox(height: 32),
          Expanded(child: fejder),
          // Pri ozkih trakovih brez številke dB, da ostane prostor za ime.
          if (!ozek) Text(vrednost, style: tema.textTheme.labelSmall),
          const SizedBox(height: 2),
          ?spodaj,
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _Gumb extends StatelessWidget {
  const _Gumb({
    required this.kljuc,
    required this.napis,
    required this.vklopljen,
    required this.barva,
    required this.sirina,
    this.visok = false,
    this.onTap,
  });

  final String kljuc;
  final String napis;
  final bool vklopljen;
  final Color barva;
  final double sirina;
  final bool visok;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: SizedBox(
      width: (sirina - 14).clamp(22.0, 64.0),
      height: visok ? 38 : 29,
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
  });

  final String kljuc;
  final double vrednost;
  final Color barva;
  final ValueChanged<double>? onChanged;
  final double privzeto;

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
                final nov = ((_vlecem ?? widget.vrednost) - d.delta.dy / visina).clamp(0.0, 1.0);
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
