import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../baza.dart';
import '../config.dart';
import '../midi/midi.dart';
import '../nastavitve.dart';
import '../prijava.dart';
import '../runda.dart';
import '../snemanje.dart';
import '../spil/spil.dart';
import '../zvok_spila.dart';
import 'fx_panel.dart';
import 'nadzorna_plosca.dart' show NadzornaGumb;
import 'glasba_vrstica.dart';
import 'midi_zaslon.dart';
import 'mikser_okno.dart';
import 'snemanje_zaslon.dart';
import 'nastavitve_gumbov.dart';
import 'stikalo_zaslon.dart' show StikaloGumb;

/// Majhna ikona Bluetooth: modra, ko je povezana vsaj ena naprava Bluetooth MIDI. Dotik odpre nastavitve MIDI.
class BluetoothIkona extends StatelessWidget {
  const BluetoothIkona({super.key, required this.baza});

  final Baza baza;

  @override
  Widget build(BuildContext context) {
    final midi = Midi.aplikacija;
    // Brskalnik (iPad) nima Bluetooth MIDI.
    if (kIsWeb) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: midi,
      builder: (context, _) {
        final povezane = midi.vklopljen
            ? midi.naprave.where((n) => n.povezana && n.vrsta == 'Bluetooth').map((n) => n.ime).toList()
            : const <String>[];
        final opis = !midi.vklopljen
            ? 'MIDI je izklopljen'
            : povezane.isEmpty
            ? 'Ni povezane naprave Bluetooth'
            : 'Povezano: ${povezane.join(', ')}';
        return IconButton(
          tooltip: opis,
          iconSize: 20,
          visualDensity: VisualDensity.compact,
          onPressed: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MidiNastavitveZaslon(baza: baza))),
          icon: Icon(
            midi.vklopljen
                ? (povezane.isEmpty ? Icons.bluetooth : Icons.bluetooth_connected)
                : Icons.bluetooth_disabled,
            color: povezane.isEmpty ? Theme.of(context).colorScheme.onSurfaceVariant : Colors.blue,
          ),
        );
      },
    );
  }
}

/// Pikici MIDI IN in OUT: zasvetita, ko ukaz pride ali gre ven. Dotik odpre MIDI monitor.
class MidiLucki extends StatelessWidget {
  const MidiLucki({super.key});

  @override
  Widget build(BuildContext context) {
    final midi = Midi.aplikacija;
    return ListenableBuilder(
      listenable: midi,
      builder: (context, _) {
        if (!midi.vklopljen) return const SizedBox.shrink();
        return InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MidiMonitorZaslon())),
          onLongPress: NastavitveGumbov.odpri == null
              ? null
              : () => NastavitveGumbov.odpri!(context, NastavitevGumba.midi),
          child: Tooltip(
            message: 'MIDI monitor (levo IN, desno OUT; dolg pritisk: nastavitve MIDI)',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (midi.prekoVodje == null) ...[
                    _Lucka(aktivnost: midi.aktivnostVhoda, barva: Colors.green),
                    const SizedBox(width: 5),
                  ],
                  _Lucka(aktivnost: midi.aktivnostIzhoda, barva: Colors.orange),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Lucka extends StatefulWidget {
  const _Lucka({required this.aktivnost, required this.barva});

  final ValueListenable<int> aktivnost;
  final Color barva;

  @override
  State<_Lucka> createState() => _LuckaState();
}

class _LuckaState extends State<_Lucka> {
  bool _sveti = false;
  Timer? _ugasni;

  @override
  void initState() {
    super.initState();
    widget.aktivnost.addListener(_prizgi);
  }

  @override
  void dispose() {
    widget.aktivnost.removeListener(_prizgi);
    _ugasni?.cancel();
    super.dispose();
  }

  void _prizgi() {
    setState(() => _sveti = true);
    _ugasni?.cancel();
    _ugasni = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _sveti = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 80),
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _sveti ? widget.barva : Colors.transparent,
        border: Border.all(color: _sveti ? widget.barva : tema.outline, width: 1.5),
      ),
    );
  }
}

/// Zgodovina prejetih in poslanih MIDI ukazov.
class MidiMonitorZaslon extends StatelessWidget {
  const MidiMonitorZaslon({super.key});

  @override
  Widget build(BuildContext context) {
    final midi = Midi.aplikacija;
    String cas(DateTime t) {
      String dv(int x, [int n = 2]) => x.toString().padLeft(n, '0');
      return '${dv(t.hour)}:${dv(t.minute)}:${dv(t.second)}.${dv(t.millisecond, 3)}';
    }

    return ListenableBuilder(
      listenable: midi,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('MIDI monitor'),
          actions: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: const MidiLucki()),
            IconButton(tooltip: 'Počisti', icon: const Icon(Icons.delete_sweep), onPressed: midi.pocistiMonitor),
          ],
        ),
        body: midi.monitor.isEmpty
            ? const Center(child: Text('Še ni bilo MIDI ukazov.'))
            : ListView.builder(
                itemCount: midi.monitor.length,
                itemBuilder: (context, i) {
                  final z = midi.monitor[i];
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      z.vhod ? Icons.call_received : Icons.call_made,
                      color: z.vhod ? Colors.green : Colors.orange,
                    ),
                    title: Text(z.opis, style: const TextStyle(fontFamily: 'monospace')),
                    subtitle: Text(
                      [
                        cas(z.cas),
                        if (z.vhod) 'IN',
                        if (!z.vhod) z.naprave.isEmpty ? 'OUT · ni naprave' : 'OUT · ${z.naprave.join(', ')}',
                      ].join(' · '),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// Gumb za runde in pavze: obarva se v barvi teka in kaže čas. Dotik odpre okno z gumboma.
class RundaGumb extends StatelessWidget {
  const RundaGumb({super.key, required this.baza});

  final Baza baza;

  @override
  Widget build(BuildContext context) {
    final runda = Runda.aplikacija;
    return ListenableBuilder(
      listenable: Listenable.merge([runda, Nastavitve.aplikacija, SnemanjeSpila.aplikacija]),
      builder: (context, _) {
        final n = Nastavitve.aplikacija;
        final pavza = runda.pavza;
        final snema = SnemanjeSpila.aplikacija.aktivno;
        // Rdeča pika: špil se snema (na kateri napravi, piše v oknu runde).
        Widget sPiko(Widget w) => !snema
            ? w
            : Badge(
                key: const ValueKey('snemanje-pika'),
                backgroundColor: SnemanjeSpila.aplikacija.pavza ? Colors.grey : Colors.red,
                smallSize: 10,
                child: w,
              );
        // Neprijavljen sledilec časovnik samo vidi.
        final odpri = Config.samoKlicaji ? null : () => oknoRunde(context, baza);
        if (pavza == null) {
          if (Config.samoKlicaji && !snema) return const SizedBox.shrink();
          return sPiko(
            IconButton(
              tooltip: snema ? 'Runda / pavza (snema: ${SnemanjeSpila.aplikacija.naprava})' : 'Runda / pavza',
              icon: const Icon(Icons.timer_outlined),
              onPressed: odpri,
            ),
          );
        }
        final barva = Color(pavza ? n.pavza.barva : n.igranje.barva);
        return sPiko(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: barva,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: odpri,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(pavza ? Icons.pause : Icons.music_note, size: 18, color: Colors.white),
                      const SizedBox(width: 4),
                      const CasRunde(barva: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Čas trenutne runde ali pavze (osveži se vsako sekundo), v barvi teka.
class CasRunde extends StatefulWidget {
  const CasRunde({super.key, this.barva});

  /// Privzeto barva gumba, ki teče.
  final Color? barva;

  @override
  State<CasRunde> createState() => _CasRundeState();
}

class _CasRundeState extends State<CasRunde> {
  late final Timer _casovnik;

  @override
  void initState() {
    super.initState();
    _casovnik = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _casovnik.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = Runda.aplikacija;
    final n = Nastavitve.aplikacija;
    if (r.pavza == null) return const SizedBox.shrink();
    return Text(
      casBesedilo(r.trenutno()),
      style: TextStyle(
        fontWeight: FontWeight.bold,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: widget.barva ?? Color(r.pavza! ? n.pavza.barva : n.igranje.barva),
      ),
    );
  }
}

/// ŠPILEJ!! ali PAVZA (gumb v oknu runde, nadzorna plošča, nožno stikalo): začne odsek in pošlje makro gumba.
void sproziRundo(Baza baza, bool pavzo) {
  final g = pavzo ? Nastavitve.aplikacija.pavza : Nastavitve.aplikacija.igranje;
  Runda.aplikacija.zacni(pavzo);
  if (g.midi.isNotEmpty) Midi.aplikacija.poslji(baza.midi.razsiri(g.midi), knjiznica: baza.midi);
}

/// Okno z gumboma PAVZA in ŠPILEJ!!, pretekli odseki in ponastavitev.
Future<void> oknoRunde(BuildContext context, Baza baza) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: Runda.aplikacija,
    builder: (context, _) {
      final r = Runda.aplikacija;
      final n = Nastavitve.aplikacija;
      void zacni(bool pavzo) {
        sproziRundo(baza, pavzo);
        // Ob PAVZI okno ostane odprto (pod ohranjevalnikom): ko ga na tej napravi skriješ, je spet tu.
        if (!pavzo) Navigator.pop(context);
      }

      // Kar že teče, je osivljeno in manjše; drugi gumb je velik.
      Widget gumb(bool pavzo) {
        final g = pavzo ? n.pavza : n.igranje;
        final tece = r.pavza == pavzo;
        return Expanded(
          flex: tece ? 2 : 3,
          child: SizedBox(
            height: tece ? 52 : 72,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: tece ? Colors.grey : Color(g.barva),
                foregroundColor: Colors.white,
                textStyle: TextStyle(fontSize: tece ? 15 : 20, fontWeight: FontWeight.w900),
              ),
              onPressed: () => zacni(pavzo),
              child: Text(g.napis),
            ),
          ),
        );
      }

      return AlertDialog(
        title: Row(
          children: [
            const Expanded(child: Text('Runda in pavza')),
            if (r.pavza != null) const CasRunde(),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [gumb(true), const SizedBox(width: 12), gumb(false)],
              ),
              // Glasba med pavzami (predvaja računalnik, upravlja vsak).
              const GlasbaVrstica(odmik: EdgeInsets.only(top: 12)),
              // Snemanje špila: kje se snema; administrator ga začne in konča (tudi z druge naprave).
              PloscaSnemanja(baza: baza),
              const SizedBox(height: 12),
              if (r.zgodovina.isEmpty)
                const Text('Pretekle runde in pavze se pokažejo tukaj.')
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final o in r.zgodovina)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            o.pavza ? Icons.pause : Icons.music_note,
                            color: Color(o.pavza ? n.pavza.barva : n.igranje.barva),
                          ),
                          title: Text('${o.pavza ? n.pavza.napis : n.igranje.napis}  ${casBesedilo(o.trajanje)}'),
                          subtitle: Text('od ${o.zacetek.hour}:${o.zacetek.minute.toString().padLeft(2, '0')}'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: r.zgodovina.isEmpty && r.pavza == null ? null : r.ponastavi,
            child: const Text('Ponastavi vse'),
          ),
          if (r.pavza != null) TextButton(onPressed: r.ustavi, child: const Text('Ustavi')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Zapri')),
        ],
      );
    },
  ),
);

/// Trenutna ura (ure:minute).
class Ura extends StatefulWidget {
  const Ura({super.key});

  @override
  State<Ura> createState() => _UraState();
}

class _UraState extends State<Ura> {
  late final Timer _casovnik;

  @override
  void initState() {
    super.initState();
    _casovnik = Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _casovnik.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = DateTime.now();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text('${t.hour}:${t.minute.toString().padLeft(2, '0')}', style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

/// Uho: uvodi ob odprtju pesmi (MIDI in zvok) vklopljeni za vse pesmi; skupno vsem na špilu.
/// Modro, dokler kakšna naprava predvaja uvod pesmi [pesem].
class UhoGumb extends StatelessWidget {
  const UhoGumb({super.key, this.pesem});

  final String? pesem;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([ZvokSpila.aplikacija, Nastavitve.aplikacija]),
    builder: (context, _) {
      final igra = pesem != null && ZvokSpila.aplikacija.uvod == pesem;
      return IconButton(
        key: const ValueKey('uvodi'),
        tooltip: igra
            ? 'Uvod se predvaja'
            : Nastavitve.aplikacija.uvodi
            ? 'Uvodi vklopljeni: MIDI in zvočni uvod ob odprtju pesmi'
            : 'Uvodi izklopljeni',
        isSelected: Nastavitve.aplikacija.uvodi,
        icon: const Icon(Icons.hearing_disabled),
        selectedIcon: Icon(Icons.hearing, color: igra ? Colors.blue : null),
        onPressed: () => ZvokSpila.aplikacija.nastaviUho(!Nastavitve.aplikacija.uvodi),
      );
    },
  );
}

/// Ali je gumb uvodov smiseln na tej napravi.
bool get uvodiSmiselni =>
    Midi.aplikacija.vklopljen || Nastavitve.aplikacija.predvajajUvode || ZvokSpila.aplikacija.lahkoPlayback;

/// Ali je gumb FX smiseln (so gumbi ali XY pad, ali je administrator).
bool fxSmiseln(Baza baza) => baza.fx.gumbi.isNotEmpty || (baza.fx.xy?.nastavljen ?? false) || baza.jeAdministrator;

/// Orodja zgoraj na seznamu: ista in v istem vrstnem redu kot pri pesmi (nastavitev orodne vrstice),
/// brez tistih, ki veljajo samo za pesem (Besedilo / PDF, pisava, uredi, playback, YouTube).
class OrodjaSeznama extends StatelessWidget {
  const OrodjaSeznama({super.key, required this.baza, required this.spil, required this.prijava});

  final Baza baza;
  final Spil spil;
  final Prijava prijava;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Nastavitve.aplikacija, Midi.aplikacija, ZvokSpila.aplikacija]),
    builder: (context, _) {
      final gumbi = [
        if (NadzornaGumb.smiseln) NadzornaGumb(spil: spil, baza: baza),
        for (final o in Nastavitve.aplikacija.orodjaNa(Mesto.zgoraj))
          ...switch (o) {
            Orodje.bluetooth => [BluetoothIkona(baza: baza)],
            Orodje.midi => [const MidiLucki()],
            Orodje.ura => [const Ura()],
            Orodje.xyPad when fxSmiseln(baza) => [const FxGumb()],
            Orodje.mikser => [const MikserGumb()],
            Orodje.stikalo when StikaloGumb.smiseln => [const StikaloGumb()],
            Orodje.uvodi when uvodiSmiselni => [const UhoGumb()],
            _ => const <Widget>[],
          },
      ];
      // Runda in Špil nista tu: na seznamu sta vedno skrajno desno, pred menijem ⋮.
      return Row(mainAxisSize: MainAxisSize.min, children: gumbi);
    },
  );
}

/// Vsi gumbi zgornje vrstice v eni vodoravno pomični vrstici. Desni konec (meni) je vedno viden; kjer je
/// gumbov še več, je zatemnitev s puščico (dotik pomakne vrstico).
class VrsticaOrodij extends StatefulWidget {
  const VrsticaOrodij({super.key, required this.kljuc, required this.gumbi, this.rezerva = 136});

  /// Ključ pomičnega dela (za teste).
  final String kljuc;
  final List<Widget> gumbi;

  /// Širina, ki ostane levo za puščico nazaj in naslov.
  final double rezerva;

  @override
  State<VrsticaOrodij> createState() => _VrsticaOrodijState();
}

class _VrsticaOrodijState extends State<VrsticaOrodij> {
  final _c = ScrollController();
  bool _levo = false;
  bool _desno = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(_preveri);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _preveri() {
    if (!mounted || !_c.hasClients) return;
    final p = _c.position;
    if (!p.hasContentDimensions) return;
    // Vrstica je obrnjena: 0 = viden desni konec.
    final levo = p.pixels < p.maxScrollExtent - 1;
    final desno = p.pixels > 1;
    if (levo != _levo || desno != _desno) {
      setState(() {
        _levo = levo;
        _desno = desno;
      });
    }
  }

  void _pomakni(double za) {
    if (!_c.hasClients) return;
    final p = _c.position;
    _c.animateTo(
      (p.pixels + za).clamp(0.0, p.maxScrollExtent),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Widget _namig(bool levo) {
    final tema = Theme.of(context);
    final ozadje = tema.appBarTheme.backgroundColor ?? tema.colorScheme.surface;
    return GestureDetector(
      key: ValueKey('${widget.kljuc}-${levo ? 'levo' : 'desno'}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _pomakni(levo ? 160 : -160),
      child: Container(
        width: 30,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: levo ? Alignment.centerLeft : Alignment.centerRight,
            end: levo ? Alignment.centerRight : Alignment.centerLeft,
            colors: [ozadje, ozadje, ozadje.withValues(alpha: 0)],
            stops: const [0, 0.45, 1],
          ),
        ),
        alignment: levo ? Alignment.centerLeft : Alignment.centerRight,
        child: Icon(levo ? Icons.chevron_left : Icons.chevron_right, size: 20),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sirina = MediaQuery.sizeOf(context).width;
    WidgetsBinding.instance.addPostFrameCallback((_) => _preveri());
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: (sirina - widget.rezerva).clamp(96.0, double.infinity)),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _preveri());
          return false;
        },
        child: Stack(
          children: [
            SingleChildScrollView(
              key: ValueKey(widget.kljuc),
              controller: _c,
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(mainAxisSize: MainAxisSize.min, children: widget.gumbi),
            ),
            if (_levo) Positioned(left: 0, top: 0, bottom: 0, child: _namig(true)),
            if (_desno) Positioned(right: 0, top: 0, bottom: 0, child: _namig(false)),
          ],
        ),
      ),
    );
  }
}
