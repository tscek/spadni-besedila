import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../baza.dart';
import '../config.dart';
import '../models.dart';
import '../runda.dart' show casBesedilo;
import '../snemanje.dart';
import '../uvodi.dart' show PredvajalnikZvoka;
import 'youtube.dart';

/// Ali sme ta naprava voditi snemanje: administrator v aplikaciji (ne iPad prek vodje).
/// Snema vodja; brez špila snema naprava sama (ne v brskalniku).
bool smeSnemati(Baza baza) =>
    baza.jeAdministrator && !Config.prekoVodje && (SnemanjeSpila.aplikacija.vodji != null || !kIsWeb);

/// Stanje snemanja v oknu Runda in pavza: kje se snema in koliko je posneto; administrator ga začne in konča.
class PloscaSnemanja extends StatefulWidget {
  const PloscaSnemanja({super.key, required this.baza});

  final Baza baza;

  @override
  State<PloscaSnemanja> createState() => _PloscaSnemanjaState();
}

class _PloscaSnemanjaState extends State<PloscaSnemanja> {
  late final Timer _ura = Timer.periodic(const Duration(seconds: 1), (_) {
    if (mounted && SnemanjeSpila.aplikacija.aktivno) setState(() {});
  });

  @override
  void dispose() {
    _ura.cancel();
    super.dispose();
  }

  Future<void> _zakljuci() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Zaključim snemanje špila?'),
        content: const Text('Posnetek se pošlje na Drive in iz njega nastane video na YouTubu.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Prekliči')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Zaključi')),
        ],
      ),
    );
    if (ok == true) await SnemanjeSpila.aplikacija.zakljuci();
  }

  @override
  Widget build(BuildContext context) {
    final s = SnemanjeSpila.aplikacija;
    final tema = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s, widget.baza]),
      builder: (context, _) {
        final sme = smeSnemati(widget.baza);
        final vrstice = <Widget>[
          if (s.aktivno)
            Row(
              children: [
                Icon(Icons.fiber_manual_record, color: s.pavza ? Colors.grey : Colors.red, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Snema: ${s.naprava.isEmpty ? 'vodja' : s.naprava} · ${casBesedilo(s.posneto())}'
                    '${s.pavza ? ' · pavza' : ''}',
                    key: const ValueKey('stanje-snemanja'),
                    style: tema.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (sme)
                  TextButton(
                    key: const ValueKey('zakljuci-snemanje'),
                    onPressed: _zakljuci,
                    child: const Text('Zaključi'),
                  ),
              ],
            ),
          if (s.aktivno && s.naslov.isNotEmpty) Text(s.naslov, style: tema.textTheme.bodySmall),
          if (!s.aktivno && sme)
            OutlinedButton.icon(
              key: const ValueKey('zacni-snemanje'),
              onPressed: () => zacniSnemanje(context, widget.baza),
              icon: const Icon(Icons.fiber_manual_record, color: Colors.red),
              label: const Text('Začni snemanje špila'),
            ),
          if (!s.aktivno)
            if (widget.baza.snemanja.firstOrNull case final z?) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Zadnji posneti špil: ${z.naslov}${z.youtube.isEmpty ? ' (${z.opisVidea().toLowerCase()})' : ''}',
                      style: tema.textTheme.bodySmall,
                    ),
                  ),
                  if (z.povezava() case final url?)
                    IconButton(
                      tooltip: 'Celoten posnetek na YouTubu',
                      icon: const ZnakYt(izbran: false),
                      onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  if (widget.baza.smeZahtevatiVideo && z.lahkoNarediVideo())
                    GumbNarediVideo(baza: widget.baza, snemanje: z),
                  TextButton.icon(
                    key: const ValueKey('vsa-snemanja'),
                    onPressed: () => pokaziSnemanja(context, widget.baza),
                    icon: const Icon(Icons.video_library_outlined),
                    label: Text('Vsa snemanja (${widget.baza.snemanja.length})'),
                  ),
                ],
              ),
            ],
          if (s.cakajo > 0) Text('Na Drive čaka kosov: ${s.cakajo}', style: tema.textTheme.bodySmall),
          if (s.napaka case final n?) Text(n, style: tema.textTheme.bodySmall?.copyWith(color: tema.colorScheme.error)),
        ];
        if (vrstice.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: vrstice),
        );
      },
    );
  }
}

/// Gumb »Naredi video zdaj«: skripta sproži GitHub, ki iz kosov naredi video in ga naloži na YouTube.
class GumbNarediVideo extends StatefulWidget {
  const GumbNarediVideo({super.key, required this.baza, required this.snemanje});

  final Baza baza;
  final Snemanje snemanje;

  @override
  State<GumbNarediVideo> createState() => _GumbNarediVideoState();
}

class _GumbNarediVideoState extends State<GumbNarediVideo> {
  var _posiljam = false;

  Future<void> _naredi() async {
    final messenger = ScaffoldMessenger.of(context);
    final api = SnemanjeSpila.aplikacija.api?.call();
    if (api == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Za video je potreben internet in prijava.')));
      return;
    }
    setState(() => _posiljam = true);
    try {
      await widget.baza.narediVideo(api, widget.snemanje.id);
      messenger.showSnackBar(
        const SnackBar(content: Text('Video je zahtevan. Na YouTubu bo v 10 do 30 minutah (nato Osveži).')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Videa ni bilo mogoče zahtevati: $e')));
    } finally {
      if (mounted) setState(() => _posiljam = false);
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    key: ValueKey('naredi-video-${widget.snemanje.id}'),
    onPressed: _posiljam ? null : _naredi,
    icon: _posiljam
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : const Icon(Icons.movie_creation_outlined),
    label: const Text('Naredi video zdaj'),
  );
}

/// Seznam vseh snemanj špilov s stanjem videa.
Future<void> pokaziSnemanja(BuildContext context, Baza baza) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => ListenableBuilder(
    listenable: baza,
    builder: (context, _) {
      final tema = Theme.of(context);
      String datum(DateTime? d) {
        if (d == null) return '';
        final l = d.toLocal();
        return '${l.day}. ${l.month}. ${l.year}';
      }

      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Snemanja špilov', style: tema.textTheme.titleLarge),
              ),
              if (baza.snemanja.isEmpty)
                const Padding(padding: EdgeInsets.all(16), child: Text('Ni še posnetih špilov.')),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    // Najprej tista, ki še niso na YouTubu (zadržana, čakajo, napaka).
                    for (final sn in [
                      ...baza.snemanja.where((x) => x.youtube.isEmpty),
                      ...baza.snemanja.where((x) => x.youtube.isNotEmpty),
                    ])
                      ListTile(
                        key: ValueKey('snemanje-${sn.id}'),
                        leading: Icon(
                          sn.youtube.isNotEmpty
                              ? Icons.check_circle_outline
                              : sn.zadrzano
                              ? Icons.pause_circle_outline
                              : sn.video.startsWith('napaka')
                              ? Icons.error_outline
                              : Icons.schedule,
                          color: sn.youtube.isNotEmpty
                              ? Colors.green
                              : sn.video.startsWith('napaka')
                              ? tema.colorScheme.error
                              : null,
                        ),
                        title: Text(sn.naslov),
                        subtitle: Text(
                          [
                            datum(sn.zacetek),
                            if (sn.kosi.isNotEmpty) casBesedilo(sn.trajanje),
                            sn.opisVidea(),
                          ].where((x) => x.isNotEmpty).join(' · '),
                        ),
                        trailing: sn.povezava() != null
                            ? IconButton(
                                tooltip: 'Odpri na YouTubu',
                                icon: const ZnakYt(izbran: false),
                                onPressed: () =>
                                    launchUrl(Uri.parse(sn.povezava()!), mode: LaunchMode.externalApplication),
                              )
                            : baza.smeZahtevatiVideo && sn.stanje == 'posneto'
                            ? MeniSnemanja(baza: baza, snemanje: sn)
                            : null,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  ),
);

/// Nastop iz Nastopov (predlog za naslov snemanja).
typedef PredlogNastopa = ({String id, String naslov, String zasedba});

/// Naslov snemanja iz nastopa: »Poroka, Ajdovščina (2. 11. 2026)«.
PredlogNastopa predlogIzNastopa(Map<String, dynamic> n) {
  final d = DateTime.tryParse(n['Datum']?.toString() ?? '');
  final opis = [n['Dogodek'], n['Kraj']].map((x) => x?.toString().trim() ?? '').where((x) => x.isNotEmpty).join(', ');
  final datum = d == null ? '' : '${d.day}. ${d.month}. ${d.year}';
  final zasedba = n['ZasedbaIme']?.toString() ?? '';
  return (
    id: n['ID']?.toString() ?? '',
    naslov: [
      if (opis.isNotEmpty) opis else 'Nastop',
      if (datum.isNotEmpty) '($datum)',
      if (zasedba.isNotEmpty) '· $zasedba',
    ].join(' '),
    zasedba: n['Zasedba']?.toString() ?? '',
  );
}

/// Okno za začetek snemanja: predlagan današnji nastop iz Nastopov ali »Brez nastopa« (naslov je datum in ura),
/// na napravi, ki snema, še zvočni vhod.
Future<void> zacniSnemanje(BuildContext context, Baza baza) async {
  final s = SnemanjeSpila.aplikacija;
  final api = s.api?.call();
  // Sledilec v aplikaciji lahko snema sam ali naroči vodji; brez špila snema ta naprava.
  final lahkoTu = !kIsWeb;
  var tuSnema = s.vodji == null;
  // Nastopi so v lokalni bazi (tudi brez interneta); če jih tam ni, vpraša skripto.
  final lokalni = [for (final n in baza.nastopiOkrog(DateTime.now())) predlogIzNastopa(n)];
  final nastopi = lokalni.isNotEmpty || api == null
      ? Future.value(lokalni)
      : api
            .nastopi(DateTime.now())
            .then(
              (o) => [for (final n in (o['nastopi'] as List? ?? const []).whereType<Map>()) predlogIzNastopa(n.cast())],
            )
            .timeout(const Duration(seconds: 10))
            .catchError((Object _) => const <PredlogNastopa>[]);
  final vhodi = lahkoTu ? s.vhodi() : Future.value(const <VhodZvoka>[]);
  var vhod = lahkoTu ? await s.shranjenVhod() : null;
  if (!context.mounted) return;
  final brez = SnemanjeSpila.privzetNaslov(DateTime.now());
  final naslov = TextEditingController(text: brez);
  PredlogNastopa? izbran;
  var prvic = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, nastavi) => AlertDialog(
        title: const Text('Snemanje špila'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FutureBuilder(
                  future: nastopi,
                  builder: (context, p) {
                    if (p.connectionState != ConnectionState.done) {
                      return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
                    }
                    final seznam = p.data ?? const <PredlogNastopa>[];
                    // Prvi današnji nastop je predlagan.
                    if (prvic && seznam.isNotEmpty) {
                      prvic = false;
                      izbran = seznam.first;
                      naslov.text = izbran!.naslov;
                    }
                    void izberi(PredlogNastopa? n) => nastavi(() {
                      izbran = n;
                      naslov.text = n?.naslov ?? brez;
                    });
                    return RadioGroup<String>(
                      groupValue: izbran?.id ?? '',
                      onChanged: (v) => izberi(seznam.where((n) => n.id == v).firstOrNull),
                      child: Column(
                        children: [
                          for (final n in seznam)
                            RadioListTile<String>(contentPadding: EdgeInsets.zero, value: n.id, title: Text(n.naslov)),
                          RadioListTile<String>(
                            key: const ValueKey('brez-nastopa'),
                            contentPadding: EdgeInsets.zero,
                            value: '',
                            title: const Text('Brez nastopa'),
                            subtitle: Text(seznam.isEmpty ? 'Nastopa za danes ni bilo mogoče najti.' : brez),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('naslov-snemanja'),
                  controller: naslov,
                  decoration: const InputDecoration(labelText: 'Naslov na videu', border: OutlineInputBorder()),
                ),
                if (s.vodji != null && lahkoTu) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    key: const ValueKey('kdo-snema'),
                    segments: const [
                      ButtonSegment(value: false, icon: Icon(Icons.cast), label: Text('Snema vodja')),
                      ButtonSegment(value: true, icon: Icon(Icons.phone_android), label: Text('Snema ta naprava')),
                    ],
                    selected: {tuSnema},
                    onSelectionChanged: (v) => nastavi(() => tuSnema = v.first),
                  ),
                ],
                if (tuSnema) ...[
                  const SizedBox(height: 12),
                  FutureBuilder(
                    future: vhodi,
                    builder: (context, p) {
                      final seznam = p.data ?? const <VhodZvoka>[];
                      if (seznam.isEmpty) return const SizedBox.shrink();
                      return DropdownButtonFormField<String>(
                        initialValue: seznam.any((v) => v.id == vhod) ? vhod : '',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Zvočni vhod', border: OutlineInputBorder()),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('Privzeti')),
                          for (final v in seznam)
                            DropdownMenuItem(
                              value: v.id,
                              child: Text(v.ime, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => vhod = v == null || v.isEmpty ? null : v,
                      );
                    },
                  ),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('Snemala bo naprava, ki vodi špil (z njenim izbranim vhodom).'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Prekliči')),
          FilledButton.icon(
            key: const ValueKey('potrdi-snemanje'),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.fiber_manual_record),
            label: const Text('Snemaj'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  if (tuSnema) await s.nastaviVhod(vhod);
  await s.zacni(naslov: naslov.text, nastop: izbran?.id ?? '', zasedba: izbran?.zasedba ?? baza.zasedba, tu: tuSnema);
}

/// Meni posnetega špila, ki še ni na YouTubu: poslušaj, naloži zdaj, zadrži / spusti samodejno, izbriši.
class MeniSnemanja extends StatefulWidget {
  const MeniSnemanja({super.key, required this.baza, required this.snemanje});

  final Baza baza;
  final Snemanje snemanje;

  @override
  State<MeniSnemanja> createState() => _MeniSnemanjaState();
}

class _MeniSnemanjaState extends State<MeniSnemanja> {
  var _delam = false;

  Future<void> _izvedi(String v) async {
    final messenger = ScaffoldMessenger.of(context);
    final api = SnemanjeSpila.aplikacija.api?.call();
    if (api == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Za to je potreben internet in prijava.')));
      return;
    }
    final sn = widget.snemanje;
    if (v == 'poslusaj') {
      await showDialog<void>(
        context: context,
        builder: (_) => PoslusajSnemanje(api: api, snemanje: sn),
      );
      return;
    }
    if (v == 'izbrisi') {
      final da = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Izbrišem posnetek?'),
          content: Text(
            '»${sn.naslov}« (${casBesedilo(sn.trajanje)}) se izbriše z Drive. Tega ni mogoče razveljaviti.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Prekliči')),
            FilledButton(
              key: const ValueKey('izbrisi-snemanje-potrdi'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Izbriši'),
            ),
          ],
        ),
      );
      if (da != true) return;
    }
    setState(() => _delam = true);
    try {
      if (v == 'nalozi') {
        await widget.baza.narediVideo(api, sn.id);
        messenger.showSnackBar(
          const SnackBar(content: Text('Video je zahtevan. Na YouTubu bo v 10 do 30 minutah (nato Osveži).')),
        );
      } else {
        await widget.baza.snemanjeUkaz(api, sn.id, v);
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Ni uspelo: $e')));
    } finally {
      if (mounted) setState(() => _delam = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sn = widget.snemanje;
    if (_delam) {
      return const SizedBox(
        width: 40,
        height: 40,
        child: Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return PopupMenuButton<String>(
      key: ValueKey('meni-snemanja-${sn.id}'),
      tooltip: 'Možnosti posnetka',
      onSelected: _izvedi,
      itemBuilder: (_) => [
        if (sn.kosi.isNotEmpty)
          const PopupMenuItem(
            value: 'poslusaj',
            child: ListTile(leading: Icon(Icons.play_arrow), title: Text('Poslušaj')),
          ),
        if (sn.lahkoNarediVideo())
          const PopupMenuItem(
            value: 'nalozi',
            child: ListTile(leading: Icon(Icons.movie_creation_outlined), title: Text('Naloži na YouTube zdaj')),
          ),
        if (sn.zadrzano)
          const PopupMenuItem(
            value: 'spusti',
            child: ListTile(leading: Icon(Icons.schedule), title: Text('Naloži samodejno (ob 13.30 ali 23.00)')),
          )
        else if (sn.video.isEmpty || sn.video.startsWith('napaka'))
          const PopupMenuItem(
            value: 'zadrzi',
            child: ListTile(leading: Icon(Icons.pause_circle_outline), title: Text('Zadrži (ne nalagaj samodejno)')),
          ),
        const PopupMenuItem(
          value: 'izbrisi',
          child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Izbriši posnetek')),
        ),
      ],
    );
  }
}

/// Poslušanje posnetka: kosi se prenašajo z Drive enega za drugim.
class PoslusajSnemanje extends StatefulWidget {
  const PoslusajSnemanje({super.key, required this.api, required this.snemanje});

  final Api api;
  final Snemanje snemanje;

  @override
  State<PoslusajSnemanje> createState() => _PoslusajSnemanjeState();
}

class _PoslusajSnemanjeState extends State<PoslusajSnemanje> {
  final _p = PredvajalnikZvoka.tovarna();
  final List<StreamSubscription<Object?>> _narocnine = [];
  int _kos = 0;
  bool _nalagam = true;
  bool _igra = false;
  String? _napaka;
  Duration _poz = Duration.zero;
  Duration _dolzina = Duration.zero;

  List<KosSnemanja> get _kosi => [
    for (final k in widget.snemanje.kosi)
      if (k.d.isNotEmpty) k,
  ];

  @override
  void initState() {
    super.initState();
    _narocnine
      ..add(_p.pozicija.listen((d) => mounted ? setState(() => _poz = d) : null))
      ..add(
        _p.konec.listen((_) {
          if (_kos + 1 < _kosi.length) _odpri(_kos + 1);
        }),
      );
    _odpri(0);
  }

  Future<void> _odpri(int i, {Duration od = Duration.zero}) async {
    setState(() {
      _kos = i;
      _nalagam = true;
      _napaka = null;
      _poz = od;
    });
    try {
      await _p.ustavi();
      final odg = await widget.api.kosZaPoslusanje(widget.snemanje.id, _kosi[i].d);
      final bajti = base64Decode(odg['base64'] as String);
      final d = await _p.odpri(bajti, 'audio/mp4');
      if (!mounted) return;
      _dolzina = d ?? Duration(seconds: _kosi[i].sekund);
      await _p.predvajaj(od);
      setState(() {
        _nalagam = false;
        _igra = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _nalagam = false;
          _napaka = '$e';
        });
      }
    }
  }

  @override
  void dispose() {
    for (final n in _narocnine) {
      n.cancel();
    }
    _p.ustavi();
    _p.zapri();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kosi = _kosi;
    final max = _dolzina.inMilliseconds <= 0 ? 1.0 : _dolzina.inMilliseconds.toDouble();
    return AlertDialog(
      title: Text(widget.snemanje.naslov),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(kosi.isEmpty ? 'Posnetek nima kosov na Drivu.' : 'Del ${_kos + 1} od ${kosi.length}'),
            if (_napaka != null) Text(_napaka!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            Slider(
              value: _poz.inMilliseconds.clamp(0, max).toDouble(),
              max: max,
              onChanged: _nalagam || kosi.isEmpty ? null : (v) => _p.predvajaj(Duration(milliseconds: v.round())),
            ),
            Text('${casBesedilo(_poz)} / ${casBesedilo(_dolzina)}'),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Prejšnji del',
                  icon: const Icon(Icons.skip_previous),
                  onPressed: _kos > 0 && !_nalagam ? () => _odpri(_kos - 1) : null,
                ),
                _nalagam
                    ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())
                    : IconButton.filled(
                        key: const ValueKey('poslusaj-predvajaj'),
                        iconSize: 32,
                        icon: Icon(_igra ? Icons.pause : Icons.play_arrow),
                        onPressed: kosi.isEmpty
                            ? null
                            : () async {
                                if (_igra) {
                                  await _p.ustavi();
                                } else {
                                  await _p.predvajaj(_poz);
                                }
                                setState(() => _igra = !_igra);
                              },
                      ),
                IconButton(
                  tooltip: 'Naslednji del',
                  icon: const Icon(Icons.skip_next),
                  onPressed: _kos + 1 < kosi.length && !_nalagam ? () => _odpri(_kos + 1) : null,
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Zapri'))],
    );
  }
}
