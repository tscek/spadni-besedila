import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../baza.dart';
import '../casovnica.dart';
import '../chordpro.dart' as cp;
import '../midi/midi.dart';
import '../midi/ukazi.dart';
import '../models.dart';
import '../uvodi.dart';
import 'midi_zaslon.dart' show IkonaKoraka, izberiMidi;
import 'besedilo_risanje.dart' show BesediloZRisanjem;
import 'pesem_zaslon.dart' show BesediloPogled;
import 'urejanje_uvoda.dart' show casUvoda;
import 'vnos_predlogi.dart';

/// Zavihek Časovnica v urejanju pesmi: zgoraj besedilo (vrstice označuješ v živo), v sredini ura in
/// časovnica z ukazi in makri (premikaš jih z vlečenjem), spodaj gumbi za dodajanje. Ura je playback
/// pesmi ali, brez playbacka, štoparica od štarta. Shrani se z gumbom Shrani pesmi.
class CasovnicaZavihek extends StatefulWidget {
  const CasovnicaZavihek({
    super.key,
    required this.baza,
    required this.api,
    required this.pesem,
    required this.vsebina,
    required this.casovnica,
    required this.casi,
    this.pisava = 22,
  });

  final Baza baza;
  final Api api;
  final Pesem pesem;

  /// Besedilo pesmi (ChordPro), kot je v zavihku Besedilo.
  final ValueListenable<TextEditingValue> vsebina;

  /// Stolpca »Časovnica« in »Playback časi« (JSON), ki se shranita s pesmijo.
  final TextEditingController casovnica;
  final TextEditingController casi;

  /// Pisava pesmi: vrstice se prelomijo natanko kot na zaslonu pesmi (stran širine 600), nato pomanjšajo.
  final double pisava;

  @override
  State<CasovnicaZavihek> createState() => _CasovnicaZavihekState();
}

/// Širina vrstice na zaslonu pesmi: stran 600 minus robova 16.
const _sirinaVrstice = BesediloZRisanjem.sirinaStrani - 32;

class _CasovnicaZavihekState extends State<CasovnicaZavihek> {
  late List<DogodekCasovnice> _dogodki = Casovnica.izBesedila(widget.casovnica.text).dogodki;
  late List<cp.Vrstica> _vrstice = cp.razcleni(widget.vsebina.value.text);
  late List<int?> _casi;
  late int _zamik;

  Uint8List? _bajti;
  bool _nalagam = false;
  final _stoparica = Stopwatch();
  Duration _odmik = Duration.zero;
  bool _tece = false;
  Timer? _tik;
  int _zadnji = -1;

  /// Delež višine za besedilo (vlečenje ročaja).
  double _delez = 0.5;
  double _pikslovNaSekundo = 30;
  bool _oznacujem = false;
  final _iskanje = TextEditingController();
  final _fokusIskanja = FocusNode();

  Predvajanje get _pl => Predvajanje.playback;
  bool get _imaPlayback => widget.pesem.zvok(VrstaZvoka.playback).isNotEmpty;

  @override
  void initState() {
    super.initState();
    IzvajanjeCasovnice.aplikacija.zaustavljeno++;
    final c = CasiVrstic.izBesedila(widget.casi.text);
    _casi = c.casi.length == _vrstice.length ? [...c.casi] : List<int?>.filled(_vrstice.length, null);
    _zamik = c.zamik;
    widget.vsebina.addListener(_novoBesedilo);
    _pl.pozicija.addListener(_obPoziciji);
    if (_imaPlayback) _nalozi();
  }

  @override
  void dispose() {
    IzvajanjeCasovnice.aplikacija.zaustavljeno--;
    widget.vsebina.removeListener(_novoBesedilo);
    _pl.pozicija.removeListener(_obPoziciji);
    _tik?.cancel();
    if (_pl.igra == widget.pesem.id) _pl.ustavi();
    _iskanje.dispose();
    _fokusIskanja.dispose();
    super.dispose();
  }

  void _novoBesedilo() {
    final nove = cp.razcleni(widget.vsebina.value.text);
    if (nove.length == _vrstice.length) return;
    setState(() {
      _vrstice = nove;
      _casi = List<int?>.filled(nove.length, null);
    });
  }

  Future<void> _nalozi() async {
    setState(() => _nalagam = true);
    try {
      _bajti = await widget.baza.zvok(widget.api, widget.pesem, VrstaZvoka.playback);
    } catch (_) {}
    if (mounted) setState(() => _nalagam = false);
  }

  // ---------- Ura ----------

  bool get _sPlaybackom => _bajti != null;

  Duration get _cas {
    if (_sPlaybackom) return _tece && _pl.igra == widget.pesem.id ? _pl.pozicija.value : _odmik;
    return _odmik + _stoparica.elapsed;
  }

  Duration get _trajanje {
    final t = _sPlaybackom && _pl.trajanjeZvoka > Duration.zero ? _pl.trajanjeZvoka : Duration.zero;
    final zadnji = _dogodki.isEmpty ? 0 : _dogodki.last.ms;
    return Duration(milliseconds: math.max(t.inMilliseconds, math.max(zadnji + 10000, _cas.inMilliseconds + 10000)));
  }

  void _obPoziciji() {
    if (_tece && _sPlaybackom) _napreduj();
  }

  /// Ob teku: izvede ukaze, ki jih je ura prešla.
  void _napreduj() {
    final ms = _cas.inMilliseconds;
    if (ms < _zadnji - 1500) _zadnji = ms - 1;
    final od = _zadnji;
    _zadnji = ms;
    if (ms > od) {
      for (final d in _dogodki.where((d) => d.ms > od && d.ms <= ms)) {
        _poslji(d.zapis);
      }
    }
    if (mounted) setState(() {});
  }

  void _poslji(String zapis) {
    final k = widget.baza.midi;
    Midi.aplikacija.poslji(k.razsiri(zapis), knjiznica: k, samodejno: true).ignore();
  }

  Future<void> _predvajaj() async {
    _zadnji = _cas.inMilliseconds - 1;
    setState(() => _tece = true);
    if (_sPlaybackom) {
      _pl.igra = widget.pesem.id;
      await _pl.predvajajBajte(
        _bajti!,
        widget.pesem.zvokVrsta(VrstaZvoka.playback),
        od: _odmik.inMilliseconds / 1000,
        transpozicija: widget.pesem.playbackTranspozicija,
      );
    } else {
      _stoparica
        ..reset()
        ..start();
    }
    _tik?.cancel();
    _tik = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!_sPlaybackom) _napreduj();
      if (_sPlaybackom && _pl.igra != widget.pesem.id && _tece) _pavza(); // playback se je končal
    });
  }

  Future<void> _pavza() async {
    final zdaj = _cas;
    _tik?.cancel();
    _stoparica.stop();
    setState(() {
      _tece = false;
      _odmik = zdaj;
    });
    if (_sPlaybackom && _pl.igra == widget.pesem.id) await _pl.ustavi();
  }

  Future<void> _skoci(Duration na) async {
    final cilj = na < Duration.zero ? Duration.zero : na;
    final tekel = _tece;
    if (tekel) await _pavza();
    setState(() {
      _odmik = cilj;
      _zadnji = cilj.inMilliseconds - 1;
    });
    if (tekel) await _predvajaj();
  }

  // ---------- Dogodki ----------

  void _zapisi() {
    _dogodki.sort((a, b) => a.ms.compareTo(b.ms));
    widget.casovnica.text = Casovnica(_dogodki).vBesedilo();
  }

  void _dodaj(String zapis) {
    final z = zapis.trim();
    if (z.isEmpty) return;
    final ms = _cas.inMilliseconds;
    setState(() {
      _dogodki = [..._dogodki, DogodekCasovnice(ms, z)];
      _zapisi();
    });
    // Med tekom se pošlje takoj (slišiš, vidiš luči); ura ga ne pošlje še enkrat.
    if (_tece) _poslji(z);
  }

  Future<void> _uredi(int i) async {
    final d = _dogodki[i];
    var ms = d.ms;
    var zapis = d.zapis;
    final rezultat = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, nastavi) => AlertDialog(
          title: Row(
            children: [
              IkonaKoraka(korak: zapis, knjiznica: widget.baza.midi),
              const SizedBox(width: 8),
              Expanded(child: Text(zapis, overflow: TextOverflow.ellipsis)),
            ],
          ),
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: '−0,5 s',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => nastavi(() => ms = math.max(0, ms - 500)),
              ),
              IconButton(
                tooltip: '−0,1 s',
                icon: const Icon(Icons.remove),
                onPressed: () => nastavi(() => ms = math.max(0, ms - 100)),
              ),
              Text(casUvoda(ms / 1000), style: Theme.of(c).textTheme.titleLarge),
              IconButton(tooltip: '+0,1 s', icon: const Icon(Icons.add), onPressed: () => nastavi(() => ms += 100)),
              IconButton(
                tooltip: '+0,5 s',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => nastavi(() => ms += 500),
              ),
            ],
          ),
          actions: [
            TextButton(
              key: const ValueKey('casovnica-izbrisi'),
              onPressed: () => Navigator.pop(c, 'izbrisi'),
              child: const Text('Izbriši'),
            ),
            TextButton(
              onPressed: () async {
                final z = await izberiMidi(c, widget.baza.midi);
                if (z != null) nastavi(() => zapis = z);
              },
              child: const Text('Zamenjaj'),
            ),
            FilledButton(onPressed: () => Navigator.pop(c, 'shrani'), child: const Text('V redu')),
          ],
        ),
      ),
    );
    if (rezultat == null || !mounted) return;
    setState(() {
      _dogodki = [..._dogodki];
      if (rezultat == 'izbrisi') {
        _dogodki.removeAt(i);
      } else {
        _dogodki[i] = DogodekCasovnice(ms, zapis);
      }
      _zapisi();
    });
  }

  // ---------- Vrstice ----------

  late final List<int> _zBesedilom = [
    for (var i = 0; i < _vrstice.length; i++)
      if (_vrstice[i].vrsta == cp.VrstaVrstice.besedilo) i,
  ];

  int? get _naslednja {
    final ms = _cas.inMilliseconds;
    // Prva vrstica z besedilom brez časa ali s časom za uro.
    for (final i in _zBesedilom) {
      final c = _casi[i];
      if (c == null || c > ms) return i;
    }
    return null;
  }

  void _oznaci() {
    final i = _naslednja;
    if (i == null) return;
    final ms = _cas.inMilliseconds - _zamik;
    setState(() {
      _casi[i] = ms;
      // Kasnejše vrstice s časom pred tem so stare: počisti jih.
      for (final j in _zBesedilom.where((j) => j > i)) {
        if ((_casi[j] ?? 1 << 30) <= ms) _casi[j] = null;
      }
      widget.casi.text = CasiVrstic(_casi, zamik: _zamik).vBesedilo();
    });
  }

  bool _dejanje(DejanjeMidi d) {
    if (_oznacujem && (d == DejanjeMidi.naslednja || d == DejanjeMidi.dol || d == DejanjeMidi.potrdi)) {
      _oznaci();
      return true;
    }
    return false;
  }

  // ---------- Videz ----------

  List<String> get _predlogi => widget.baza.midi.imena;

  /// Hitri gumbi: zadnji uporabljeni na časovnici in makri luči.
  List<String> get _hitri {
    final k = widget.baza.midi;
    return {
      for (final d in _dogodki.reversed) d.zapis,
      for (final m in k.makri)
        if (m.skupina.toLowerCase().contains('luč') || m.ime.toLowerCase().startsWith('luči')) m.ime,
    }.take(24).toList();
  }

  @override
  Widget build(BuildContext context) {
    final barve = Theme.of(context).colorScheme;
    final cas = _cas;
    final trenutna = CasiVrstic(_casi, zamik: _zamik).vrsticaOb(cas);
    final naslednja = _oznacujem ? _naslednja : null;
    final pogled = BesediloPogled.vrstice(context, widget.vsebina.value.text, widget.pisava);
    return NaMidi(
      dejanje: _dejanje,
      child: LayoutBuilder(
        builder: (context, meje) {
          final zgoraj = (meje.maxHeight * _delez).clamp(80.0, math.max(80.0, meje.maxHeight - 260));
          return Column(
            children: [
              SizedBox(
                height: zgoraj.toDouble(),
                child: GestureDetector(
                  key: const ValueKey('casovnica-besedilo'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _oznacujem ? _oznaci : null,
                  child: pogled.isEmpty
                      ? const Center(child: Text('Pesem še nima besedila.'))
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                          children: [
                            for (var i = 0; i < pogled.length && i < _casi.length; i++)
                              Container(
                                decoration: BoxDecoration(
                                  color: i == trenutna ? Colors.blue.withValues(alpha: 0.18) : null,
                                  border: i == naslednja
                                      ? Border(left: BorderSide(color: barve.tertiary, width: 4))
                                      : null,
                                ),
                                padding: const EdgeInsets.only(left: 4),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    SizedBox(
                                      width: 48,
                                      child: Text(
                                        _casi[i] == null ? '' : casUvoda(_casi[i]! / 1000),
                                        style: TextStyle(fontSize: 10, color: barve.outline),
                                      ),
                                    ),
                                    Expanded(
                                      // Enako kot zaslon pesmi: širina strani brez robov, nato pomanjšano na prostor.
                                      child: FittedBox(
                                        fit: BoxFit.fitWidth,
                                        alignment: Alignment.topLeft,
                                        child: SizedBox(width: _sirinaVrstice, child: pogled[i]),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
              ),
              // Ročaj: vleci gor ali dol, koliko prostora ima besedilo.
              GestureDetector(
                key: const ValueKey('casovnica-rocaj'),
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) =>
                    setState(() => _delez = ((zgoraj + d.delta.dy) / meje.maxHeight).clamp(0.15, 0.8)),
                child: SizedBox(
                  height: 14,
                  child: Center(
                    child: Container(
                      width: 48,
                      height: 4,
                      decoration: BoxDecoration(color: barve.outlineVariant, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ),
              ),
              _ura(cas),
              _trak(cas),
              const Divider(height: 1),
              Expanded(child: _gumbi()),
            ],
          );
        },
      ),
    );
  }

  Widget _ura(Duration cas) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.center,
      spacing: 2,
      children: [
        IconButton(
          key: const ValueKey('casovnica-zacetek'),
          tooltip: 'Na začetek',
          icon: const Icon(Icons.skip_previous),
          onPressed: () => _skoci(Duration.zero),
        ),
        IconButton(
          key: const ValueKey('casovnica-nazaj'),
          tooltip: '5 s nazaj',
          icon: const Icon(Icons.replay_5),
          onPressed: () => _skoci(cas - const Duration(seconds: 5)),
        ),
        IconButton.filled(
          key: const ValueKey('casovnica-igraj'),
          tooltip: _tece ? 'Pavza' : (_sPlaybackom ? 'Predvajaj playback' : 'Štart (štoparica)'),
          icon: _nalagam
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_tece ? Icons.pause : Icons.play_arrow),
          onPressed: _nalagam ? null : (_tece ? _pavza : _predvajaj),
        ),
        IconButton(
          key: const ValueKey('casovnica-naprej'),
          tooltip: '5 s naprej',
          icon: const Icon(Icons.forward_5),
          onPressed: () => _skoci(cas + const Duration(seconds: 5)),
        ),
        Text(
          '${casUvoda(cas.inMilliseconds / 1000)}${_sPlaybackom ? '' : ' ⏱'}',
          key: const ValueKey('casovnica-cas'),
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()], fontWeight: FontWeight.bold),
        ),
        const SizedBox(width: 8),
        FilterChip(
          key: const ValueKey('casovnica-oznacuj'),
          avatar: const Icon(Icons.format_underline, size: 18),
          label: const Text('Označuj vrstice'),
          selected: _oznacujem,
          onSelected: (v) => setState(() => _oznacujem = v),
        ),
        IconButton(
          tooltip: 'Pomanjšaj časovnico',
          icon: const Icon(Icons.zoom_out),
          onPressed: () => setState(() => _pikslovNaSekundo = math.max(8, _pikslovNaSekundo / 1.5)),
        ),
        IconButton(
          tooltip: 'Povečaj časovnico',
          icon: const Icon(Icons.zoom_in),
          onPressed: () => setState(() => _pikslovNaSekundo = math.min(160, _pikslovNaSekundo * 1.5)),
        ),
      ],
    ),
  );

  /// Časovnica: rdeča črta (zdaj) je na sredini, trak se premika pod njo. Vlečenje traku (na pavzi)
  /// pomakne uro, vlečenje oznake premakne ukaz, dotik oznake jo uredi.
  Widget _trak(Duration cas) {
    final barve = Theme.of(context).colorScheme;
    final px = _pikslovNaSekundo;
    return SizedBox(
      height: 76,
      child: LayoutBuilder(
        builder: (context, meje) {
          final sredina = meje.maxWidth / 2;
          double x(int ms) => sredina + (ms - cas.inMilliseconds) / 1000 * px;
          final vidno = (sredina / px * 1000).ceil() + 1000;
          final od = cas.inMilliseconds - vidno;
          final doo = cas.inMilliseconds + vidno;
          final korak = px >= 40 ? 1000 : (px >= 15 ? 5000 : 10000);
          return GestureDetector(
            key: const ValueKey('casovnica-trak'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: _tece
                ? null
                : (d) => setState(() {
                    final n = _odmik.inMilliseconds - d.delta.dx / px * 1000;
                    _odmik = Duration(milliseconds: n.clamp(0, _trajanje.inMilliseconds).round());
                    _zadnji = _odmik.inMilliseconds - 1;
                  }),
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: barve.surfaceContainerHigh)),
                  // Sekunde
                  for (var t = (math.max(0, od) ~/ korak) * korak; t <= doo; t += korak)
                    Positioned(
                      left: x(t),
                      top: 0,
                      bottom: 0,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(width: 1, height: 8, color: barve.outline),
                          Text(casUvoda(t / 1000).split(',').first, style: const TextStyle(fontSize: 9)),
                        ],
                      ),
                    ),
                  // Vrstice besedila
                  for (final c in _casi.whereType<int>())
                    if (c + _zamik >= od && c + _zamik <= doo)
                      Positioned(
                        left: x(c + _zamik),
                        bottom: 0,
                        child: Container(width: 2, height: 10, color: Colors.blue),
                      ),
                  // Ukazi in makri
                  for (var i = 0; i < _dogodki.length; i++)
                    if (_dogodki[i].ms >= od && _dogodki[i].ms <= doo)
                      Positioned(
                        left: x(_dogodki[i].ms) - 14,
                        top: 18,
                        child: GestureDetector(
                          key: ValueKey('casovnica-dogodek-$i'),
                          onTap: () => _uredi(i),
                          onHorizontalDragUpdate: (d) => setState(() {
                            final e = _dogodki[i];
                            _dogodki[i] = e.kopija(ms: math.max(0, e.ms + (d.delta.dx / px * 1000).round()));
                          }),
                          onHorizontalDragEnd: (_) => setState(_zapisi),
                          child: SizedBox(
                            width: 28,
                            child: Column(
                              children: [
                                IkonaKoraka(korak: _dogodki[i].zapis, knjiznica: widget.baza.midi, velikost: 22),
                                Text(
                                  _dogodki[i].zapis,
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  softWrap: false,
                                  style: const TextStyle(fontSize: 8),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  Positioned(
                    left: sredina - 1,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(child: Container(width: 2, color: Colors.red)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _gumbi() => ListView(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
    children: [
      Row(
        children: [
          Expanded(
            child: VnosPredlogi(
              kontroler: _iskanje,
              fokus: _fokusIskanja,
              predlogi: _predlogi,
              ikona: (x) => IkonaKoraka(korak: x, knjiznica: widget.baza.midi, velikost: 20),
              izbrano: (x) {
                _dodaj(x);
                _iskanje.clear();
              },
              polje: (context, k, f, vsi) => TextField(
                key: const ValueKey('casovnica-iskanje'),
                controller: k,
                focusNode: f,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Dodaj ukaz ali makro na trenutni čas …',
                  suffixIcon: vsi,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (t) {
                  _dodaj(t);
                  k.clear();
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            key: const ValueKey('casovnica-dodaj'),
            tooltip: 'Dodaj (mešalka, glasba, FX, sestavi ukaz …)',
            icon: const Icon(Icons.add),
            onPressed: () async {
              final z = await izberiMidi(context, widget.baza.midi);
              if (z != null) _dodaj(z);
            },
          ),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final h in _hitri)
            ActionChip(
              key: ValueKey('casovnica-hitri-$h'),
              avatar: IkonaKoraka(korak: h, knjiznica: widget.baza.midi, velikost: 18),
              label: Text(h),
              onPressed: () => _dodaj(h),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        _dogodki.isEmpty
            ? 'Pritisni ▶ in dodajaj ukaze ob pravem času (ali na pavzi premakni uro in dodaj). '
                  'Ukazi se med igranjem pesmi pošljejo sami: ob playbacku ali ob štartu z nožnim stikalom '
                  '»Časovnica ▶/■«.'
            : '${_dogodki.length} ukazov na časovnici. Oznako premakneš z vlečenjem, dotik jo uredi ali izbriše.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}
