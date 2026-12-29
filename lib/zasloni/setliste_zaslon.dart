import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../baza.dart';
import '../config.dart';
import '../midi/midi.dart';
import '../midi/ukazi.dart';
import '../models.dart';
import '../odigrane.dart';
import '../prijava.dart';
import '../spil/spil.dart';
import 'naslednje.dart';
import 'orodja.dart';
import 'oznake.dart';
import 'pesem_zaslon.dart';
import 'prehod.dart';
import 'spil_zaslon.dart';
import 'urejanje_pesmi.dart';
import 'urejanje_setliste.dart';

/// Seznam playlist (setlist) v mapi, najnovejše najprej.
class SetlisteZaslon extends StatelessWidget {
  const SetlisteZaslon({super.key, required this.baza, required this.prijava, this.spil, this.mapa});

  final Baza baza;
  final Prijava prijava;
  final Spil? spil;

  /// Mapa, katere playliste so na seznamu; null so vse.
  final String? mapa;

  /// Nova playlista iz pesmi, odigranih na tem špilu (po vrsti, kot so bile odigrane), npr. za SAZAS.
  Future<void> _izOdigranih(BuildContext context) {
    final casi = Odigrane.aplikacija.casi.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    final d = DateTime.now();
    return novaPlaylistaIz(
      context,
      baza: baza,
      prijava: prijava,
      spil: spil,
      mapa: mapa,
      pesmi: [for (final e in casi) e.key],
      ime: 'Špil ${d.day}. ${d.month}. ${d.year}',
    );
  }

  Future<void> _nova(BuildContext context) async {
    final api = apiZaUrejanje(context, prijava);
    if (api == null) return;
    final navigator = Navigator.of(context);
    final nova = await navigator.push(
      MaterialPageRoute<Setlista>(
        builder: (_) => UrejanjeSetlisteZaslon(baza: baza, api: api, mapa: mapa),
      ),
    );
    if (nova != null) {
      navigator.push(
        MaterialPageRoute(
          builder: (_) => SetlistaZaslon(setlista: nova, baza: baza, prijava: prijava, spil: spil),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([baza, Odigrane.aplikacija]),
      builder: (context, _) {
        final playliste = [
          for (final s in baza.setliste)
            if (mapa == null || s.mapa == mapa) s,
        ];
        return Scaffold(
          appBar: AppBar(
            title: Text(mapa == null ? 'Playliste' : 'Playliste: ${baza.mapa(mapa!)?.ime ?? mapa}'),
            actions: [
              RundaGumb(baza: baza),
              if (spil case final spil?) SpilGumb(spil: spil, baza: baza, prijava: prijava),
              if (baza.smeUrejati && Odigrane.aplikacija.stevilo > 0)
                IconButton(
                  key: const ValueKey('playlista-iz-odigranih'),
                  tooltip: 'Nova playlista iz odigranih (${Odigrane.aplikacija.stevilo})',
                  icon: const Icon(Icons.playlist_add_check),
                  onPressed: () => _izOdigranih(context),
                ),
            ],
          ),
          floatingActionButton: baza.smeUrejati
              ? FloatingActionButton.extended(
                  onPressed: () => _nova(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Nova playlista'),
                )
              : null,
          body: playliste.isEmpty
              ? const Center(child: Text('Ni še nobene playliste.'))
              : ListView(
                  children: [
                    for (final s in playliste)
                      ListTile(
                        leading: const Icon(Icons.queue_music),
                        title: Text(s.ime),
                        subtitle: Text(
                          [
                            if (s.datum != null) datumBesedilo(s.datum!),
                            '${baza.pesmiSetlist[s.id]?.length ?? 0} pesmi',
                            if (mapa == null && s.mapa.isNotEmpty) baza.mapa(s.mapa)?.ime ?? '',
                            if (baza.skupine.length > 1)
                              ...baza.skupine.where((k) => k.id == s.skupina).map((k) => k.ime),
                          ].join(' · '),
                        ),
                        // Odpiranje playliste čakalne vrste ne spremeni (za to je gumb »Daj v čakalno vrsto«).
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SetlistaZaslon(setlista: s, baza: baza, prijava: prijava, spil: spil),
                            ),
                          );
                        },
                      ),
                  ],
                ),
        );
      },
    );
  }
}

/// Gumb »Daj v čakalno vrsto« (in pridržanje pesmi playliste, [od] te pesmi naprej):
/// pesmi gredo na konec vrste ali zamenjajo vrsto pri vseh (po potrditvi, z Razveljavi).
Future<void> playlistaVCakalnoVrsto(BuildContext context, Spil spil, Baza baza, Setlista s, {int od = 0}) async {
  final pesmi = _pesmiPlayliste(baza, s, od: od);
  if (pesmi.isEmpty) return;
  final messenger = ScaffoldMessenger.of(context);
  if (spil.vloga == VlogaSpila.sledilec && !spil.povezan) {
    messenger.showSnackBar(const SnackBar(content: Text('Ni povezave z vodjo, čakalna vrsta ni spremenjena.')));
    return;
  }
  final opis = od > 0
      ? '${pesmi.length} pesmi playliste ${s.ime} od ${od + 1}. naprej'
      : '${pesmi.length} pesmi playliste ${s.ime}';
  final izbira = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('V čakalno vrsto'),
      content: Text(
        spil.naslednje.isEmpty
            ? '$opis. Čakalna vrsta je prazna.'
            : '$opis. V čakalni vrsti je ${spil.naslednje.length} pesmi.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
        if (spil.naslednje.isNotEmpty)
          TextButton(
            key: const ValueKey('playlista-zamenjaj'),
            onPressed: () => Navigator.pop(context, 'zamenjaj'),
            child: const Text('Zamenjaj vrsto'),
          ),
        FilledButton(
          key: const ValueKey('playlista-dodaj'),
          onPressed: () => Navigator.pop(context, 'dodaj'),
          child: const Text('Dodaj na konec'),
        ),
      ],
    ),
  );
  if (izbira == null || !context.mounted) return;
  if (izbira == 'dodaj') {
    final ze = {for (final n in spil.naslednje) n.pesem};
    final novih = pesmi.where((p) => !ze.contains(p)).length;
    spil.dodajVse(pesmi, kdo: await kdoSem(baza));
    messenger.showSnackBar(
      SnackBar(
        content: Text('Na konec čakalne vrste: $novih pesmi${novih < pesmi.length ? ' (druge so že v vrsti)' : ''}'),
      ),
    );
    return;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Zamenjam čakalno vrsto?'),
      content: Text('Čakalna vrsta (${spil.naslednje.length} pesmi) se pri vseh zamenja s ${pesmi.length} pesmimi.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Prekliči')),
        FilledButton(
          key: const ValueKey('playlista-v-vrsto-potrdi'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Zamenjaj'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final stara = spil.naslednje;
  spil.nastaviVrsto(pesmi);
  messenger.showSnackBar(
    SnackBar(
      persist: false,
      duration: const Duration(seconds: 10),
      content: Text('Čakalna vrsta zamenjana: ${s.ime} (${pesmi.length} pesmi)'),
      action: SnackBarAction(label: 'Razveljavi', onPressed: () => spil.obnoviVrsto(stara)),
    ),
  );
}

/// Odpre urejanje nove playliste z že izbranimi [pesmimi] (čakalna vrsta, odigrane); ime se lahko spremeni.
Future<void> novaPlaylistaIz(
  BuildContext context, {
  required Baza baza,
  required Prijava prijava,
  required Spil? spil,
  required List<String> pesmi,
  required String ime,
  String? mapa,
}) async {
  final api = apiZaUrejanje(context, prijava);
  if (api == null) return;
  final navigator = Navigator.of(context);
  final nova = await navigator.push(
    MaterialPageRoute<Setlista>(
      builder: (_) => UrejanjeSetlisteZaslon(baza: baza, api: api, mapa: mapa, zacetnePesmi: pesmi, zacetnoIme: ime),
    ),
  );
  if (nova != null) {
    navigator.push(
      MaterialPageRoute(
        builder: (_) => SetlistaZaslon(setlista: nova, baza: baza, prijava: prijava, spil: spil),
      ),
    );
  }
}

/// ID-ji pesmi playliste od [od] naprej (brez pesmi, ki jih ni več v repertoarju).
List<String> _pesmiPlayliste(Baza baza, Setlista s, {int od = 0}) => [
  for (final v in (baza.pesmiSetlist[s.id] ?? const <SetlistaPesem>[]).skip(od))
    if (baza.pesem(v.pesem) != null) v.pesem,
];

/// Pesmi ene setliste po vrsti; tap začne igranje od te pesmi.
class SetlistaZaslon extends StatelessWidget {
  const SetlistaZaslon({super.key, required this.setlista, required this.baza, required this.prijava, this.spil});

  final Setlista setlista;
  final Baza baza;
  final Prijava prijava;
  final Spil? spil;

  Future<void> _uredi(BuildContext context, Setlista s) async {
    final api = apiZaUrejanje(context, prijava);
    if (api == null) return;
    final navigator = Navigator.of(context);
    final rezultat = await navigator.push(
      MaterialPageRoute<Setlista>(
        builder: (_) => UrejanjeSetlisteZaslon(baza: baza, api: api, setlista: s),
      ),
    );
    // Izbrisana setlista: nazaj na seznam.
    if (rezultat == null && !baza.setliste.any((x) => x.id == s.id)) navigator.pop();
  }

  /// Nova playlista kot kopija te (original ostane, kot je); po shranjevanju se odpre kopija.
  Future<void> _kopiraj(BuildContext context, Setlista s) async {
    final api = apiZaUrejanje(context, prijava);
    if (api == null) return;
    final navigator = Navigator.of(context);
    final nova = await navigator.push(
      MaterialPageRoute<Setlista>(
        builder: (_) => UrejanjeSetlisteZaslon(baza: baza, api: api, kopija: s),
      ),
    );
    if (nova != null) {
      navigator.pushReplacement(
        MaterialPageRoute(
          builder: (_) => SetlistaZaslon(setlista: nova, baza: baza, prijava: prijava, spil: spil),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: baza,
      builder: (context, _) {
        final s = baza.setliste.where((x) => x.id == setlista.id).firstOrNull ?? setlista;
        final vrsta = baza.pesmiSetlist[s.id] ?? const [];
        return Scaffold(
          appBar: AppBar(
            title: Text(s.ime),
            actions: [
              RundaGumb(baza: baza),
              if (spil case final spil?) SpilGumb(spil: spil, baza: baza, prijava: prijava),
              if (baza.smeUrejati)
                IconButton(
                  key: const ValueKey('kopiraj-playlisto'),
                  tooltip: 'Kopiraj playlisto',
                  icon: const Icon(Icons.copy_all_outlined),
                  onPressed: () => _kopiraj(context, s),
                ),
              if (baza.smeUrejatiSetlisto(s))
                IconButton(
                  tooltip: 'Uredi playlisto',
                  icon: const Icon(Icons.edit),
                  onPressed: () => _uredi(context, s),
                ),
              IconButton(
                tooltip: 'Izvoz za SAZAS',
                icon: const Icon(Icons.ios_share),
                onPressed: () => izvozSazas(context, baza, s),
              ),
            ],
          ),
          floatingActionButton: vrsta.isEmpty
              ? null
              : FloatingActionButton.extended(
                  key: const ValueKey('playlista-zacni'),
                  onPressed: () => _igraj(context, s, 0),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Začni'),
                ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              if (s.datum != null || s.opombe.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    [if (s.datum != null) datumBesedilo(s.datum!), s.opombe].where((x) => x.isNotEmpty).join(' · '),
                  ),
                ),
              if (vrsta.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    napisTrajanja(baza, [for (final v in vrsta) v.pesem]),
                    key: const ValueKey('trajanje-playliste'),
                  ),
                ),
              if (spil case final spil? when vrsta.isNotEmpty && !Config.samoKlicaji)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('playlista-v-vrsto'),
                      onPressed: () => playlistaVCakalnoVrsto(context, spil, baza, s),
                      icon: const Icon(Icons.queue_music),
                      label: const Text('Daj v čakalno vrsto'),
                    ),
                  ),
                ),
              for (final (i, v) in vrsta.indexed)
                if (baza.pesem(v.pesem) case final p?)
                  Builder(
                    builder: (context) {
                      // Isti podatki kot na seznamu pesmi; opomba playliste nad njimi.
                      final d = podatkiVrsticePesmi(context, baza, p, pred: v.opomba);
                      return ListTile(
                        leading: SizedBox(width: 28, child: Text('${i + 1}.', textAlign: TextAlign.right)),
                        title: NaslovZOznakami(pesem: p),
                        subtitle: d.podnaslov,
                        trailing: d.zadaj,
                        onTap: () => _igraj(context, s, i),
                        // Pridržanje: pesmi playliste od te naprej v čakalno vrsto.
                        onLongPress: spil == null || Config.samoKlicaji
                            ? null
                            : () => playlistaVCakalnoVrsto(context, spil!, baza, s, od: i),
                      );
                    },
                  )
                else
                  ListTile(
                    leading: SizedBox(width: 28, child: Text('${i + 1}.', textAlign: TextAlign.right)),
                    title: const Text('(pesmi ni več v repertoarju)'),
                    subtitle: v.opomba.isEmpty ? null : Text(v.opomba),
                    onTap: () => _igraj(context, s, i),
                  ),
            ],
          ),
        );
      },
    );
  }

  /// Igranje od pesmi [zacetek]: čakalna vrsta postane cela playlista, pesmi pred [zacetek] so preskočene
  /// (nazaj gre po playlisti). Če so v vrsti druge pesmi, najprej vpraša. Brez špila ostane igranje po setlisti.
  Future<void> _igraj(BuildContext context, Setlista s, int zacetek) async {
    final spil = this.spil;
    final vrsta = baza.pesmiSetlist[s.id] ?? const <SetlistaPesem>[];
    final pesem = zacetek < vrsta.length ? baza.pesem(vrsta[zacetek].pesem) : null;
    if (spil == null || pesem == null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IgranjeZaslon(setlista: s, baza: baza, prijava: prijava, zacetek: zacetek, spil: spil),
        ),
      );
      return;
    }
    if (!Config.samoKlicaji && !await _vCakalnoVrsto(context, spil, baza, s, pesem)) return;
    if (!context.mounted) return;
    if (pokaziVsemKotSledilec(context, spil: spil, baza: baza, prijava: prijava, pesem: pesem)) return;
    final pesmi = [for (final v in vrsta) ?baza.pesem(v.pesem)];
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PesemZaslon(
          pesem: pesem,
          baza: baza,
          prijava: prijava,
          spil: spil,
          mapa: s.mapa.isEmpty ? PesemZaslon.vse : s.mapa,
          prednostne: pesmi,
          playlista: {for (final (j, v) in vrsta.indexed) v.pesem: (st: j + 1, opomba: v.opomba)},
        ),
      ),
    );
  }
}

/// Klik v playlisti: čakalna vrsta se zamenja s playlisto, [pesem] je naslednja (prejšnje so preskočene).
/// Če so v vrsti pesmi, ki jih ni v playlisti, vpraša: zamenjaj, samo odpri pesem ali prekliči (false).
Future<bool> _vCakalnoVrsto(BuildContext context, Spil spil, Baza baza, Setlista s, Pesem pesem) async {
  final pesmi = _pesmiPlayliste(baza, s);
  final v = pesmi.toSet();
  final drugih = spil.naslednje.where((n) => !v.contains(n.pesem)).length;
  final messenger = ScaffoldMessenger.of(context);
  if (drugih > 0) {
    final izbira = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Zamenjam čakalno vrsto?'),
        content: Text(
          'V čakalni vrsti je ${spil.naslednje.length} pesmi, $drugih od teh ni v tej playlisti. '
          'Čakalna vrsta se pri vseh zamenja s playlisto.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('playlista-samo-odpri'),
            onPressed: () => Navigator.pop(context, 'odpri'),
            child: const Text('Samo odpri pesem'),
          ),
          FilledButton(
            key: const ValueKey('playlista-zamenjaj-vrsto'),
            onPressed: () => Navigator.pop(context, 'zamenjaj'),
            child: const Text('Zamenjaj'),
          ),
        ],
      ),
    );
    if (izbira == null) return false;
    if (izbira == 'odpri') return true;
  }
  final stara = spil.naslednje;
  spil.nastaviVrsto(pesmi);
  spil.preskociDo(pesem.id);
  if (drugih > 0) {
    messenger.showSnackBar(
      SnackBar(
        persist: false,
        duration: const Duration(seconds: 10),
        content: Text('Čakalna vrsta zamenjana: ${s.ime} (${pesmi.length} pesmi)'),
        action: SnackBarAction(label: 'Razveljavi', onPressed: () => spil.obnoviVrsto(stara)),
      ),
    );
  }
  return true;
}

/// Igranje po setlisti: pesem čez cel zaslon; pesmi playliste so v iskalniku označene, naprej in nazaj z nožnim stikalom ali podrsajem.
class IgranjeZaslon extends StatefulWidget {
  const IgranjeZaslon({
    super.key,
    required this.setlista,
    required this.baza,
    required this.prijava,
    this.zacetek = 0,
    this.spil,
  });

  final Setlista setlista;
  final Baza baza;
  final Prijava prijava;
  final int zacetek;

  /// Če je podan in naprava vodi, se vsaka zamenjava pesmi (z mestom v setlisti) pošlje sledilcem.
  final Spil? spil;

  @override
  State<IgranjeZaslon> createState() => _IgranjeZaslonState();
}

class _IgranjeZaslonState extends State<IgranjeZaslon> {
  late int _i = widget.zacetek;

  /// Pesem izven setliste, vrinjena za [_i] (s seznamčka ali iz iskalnika); naslednja je spet [_i] + 1.
  Pesem? _vmes;

  /// Smer zadnje zamenjave pesmi za animacijo: 1 naprej (od desne), -1 nazaj (od leve).
  int _smer = 0;

  void _pojdi(int i, {int smer = 0}) => setState(() {
    _i = i;
    _vmes = null;
    _smer = smer;
  });

  void _vrini(Pesem p, {int smer = 0}) => setState(() {
    _vmes = p;
    _smer = smer;
  });

  List<(SetlistaPesem, Pesem)> get _vrsta => [
    for (final v in widget.baza.pesmiSetlist[widget.setlista.id] ?? const <SetlistaPesem>[])
      if (widget.baza.pesem(v.pesem) case final p?) (v, p),
  ];

  /// Kaj pride naslednje: izbrana pesem s seznamčka (tiste »na konec« šele po zadnji pesmi setliste) ali naslednja v setlisti.
  Pesem? _izbrana(int i, int dolzina) {
    final n = widget.spil?.prvaNaslednja(naKonec: i + 1 >= dolzina);
    return n == null ? null : widget.baza.pesem(n.pesem);
  }

  void _naprej(int i, int dolzina) {
    final izbrana = _izbrana(i, dolzina);
    if (izbrana != null) {
      _vrini(izbrana, smer: 1);
    } else if (i + 1 < dolzina) {
      _pojdi(i + 1, smer: 1);
    }
  }

  void _nazaj(int i) {
    if (_vmes != null) {
      _pojdi(i, smer: -1);
    } else if (i > 0) {
      _pojdi(i - 1, smer: -1);
    }
  }

  /// Nožno stikalo: naslednja in prejšnja pesem v setlisti, izbrana pesem s seznamčka.
  bool _dejanje(DejanjeMidi d, int i, int dolzina) {
    switch (d) {
      case DejanjeMidi.naslednja:
        _naprej(i, dolzina);
      case DejanjeMidi.prejsnja:
        _nazaj(i);
      case DejanjeMidi.izbrana:
        if (widget.spil?.prvaNaslednja() case final n?) {
          if (widget.baza.pesem(n.pesem) case final p?) _vrini(p, smer: 1);
        }
      default:
        return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: widget.spil ?? widget.baza, builder: (context, _) => _zaslon(context));
  }

  Widget _zaslon(BuildContext context) {
    final vrsta = _vrsta;
    if (vrsta.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Setlista je prazna.')),
      );
    }
    final i = _i.clamp(0, vrsta.length - 1);
    return NaMidi(
      dejanje: (d) => _dejanje(d, i, vrsta.length),
      child: PrehodPesmi(smer: _smer, child: _pesem(context, vrsta, i)),
    );
  }

  Widget _pesem(BuildContext context, List<(SetlistaPesem, Pesem)> vrsta, int i) {
    final (v, pesemSetliste) = vrsta[i];
    final vmes = _vmes;
    final p = vmes ?? pesemSetliste;
    final izbrana = _izbrana(i, vrsta.length);
    final naslednja = izbrana ?? (i + 1 < vrsta.length ? vrsta[i + 1].$2 : null);
    return PesemZaslon(
      key: ValueKey('${p.id}-$i-${vmes != null}'),
      // Pesem s seznamčka: če je v setlisti, skoči nanjo, sicer se vrine za trenutno.
      odpri: (izbrana) {
        final j = vrsta.indexWhere((e) => e.$2.id == izbrana.id);
        j >= 0 ? _pojdi(j) : _vrini(izbrana);
      },
      // Iskalnik: pesmi playliste na vrhu; pesem playliste se odpre, druga postane naslednja (playlista ostane ista).
      prednostne: [for (final e in vrsta) e.$2],
      playlista: {for (final (j, e) in vrsta.indexed) e.$2.id: (st: j + 1, opomba: e.$1.opomba)},
      naslednja: naslednja,
      mapa: widget.setlista.mapa.isEmpty ? PesemZaslon.vse : widget.setlista.mapa,
      izIskalnika: (izbrana) {
        final j = vrsta.indexWhere((e) => e.$2.id == izbrana.id);
        if (j >= 0) return _pojdi(j);
        final spil = widget.spil;
        if (spil == null) return _vrini(izbrana);
        vCakalnoVrsto(context, spil, widget.baza, izbrana);
      },
      pesem: p,
      baza: widget.baza,
      prijava: widget.prijava,
      spil: widget.spil,
      // Indeks v celotni setlisti (tudi pesmi, ki jih ni več v repertoarju), da se ujema pri sledilcih.
      stanje: vmes != null
          ? StanjeSpila(pesem: vmes.id)
          : StanjeSpila(
              pesem: p.id,
              setlista: widget.setlista.id,
              indeks: (widget.baza.pesmiSetlist[widget.setlista.id] ?? const <SetlistaPesem>[]).indexOf(v),
            ),
    );
  }
}

/// Seznam pesmi playliste z avtorji in trajanjem (za SAZAS); kopira se kot tabela (prilepi v Excel ali e-pošto).
Future<void> izvozSazas(BuildContext context, Baza baza, Setlista s) async {
  final pesmi = [for (final v in baza.pesmiSetlist[s.id] ?? const <SetlistaPesem>[]) ?baza.pesem(v.pesem)];
  final glava = ['Zap. št.', 'Naslov', 'Izvajalec', 'Avtor glasbe', 'Avtor besedila', 'Trajanje'];
  final vrstice = [
    for (final (i, p) in pesmi.indexed)
      ['${i + 1}', p.naslov, p.izvajalec, p.avtorGlasbe, p.avtorBesedila, PoljePesmi.trajanje.vrednost(p)],
  ];
  final tabela = [glava, ...vrstice].map((r) => r.join('\t')).join('\n');
  final manjka = pesmi.where((p) => p.avtorGlasbe.isEmpty || PoljePesmi.trajanje.vrednost(p).isEmpty).length;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('SAZAS: ${s.ime}'),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (s.datum != null) datumBesedilo(s.datum!),
                if (s.nastop.isNotEmpty) s.nastop,
                '${pesmi.length} pesmi',
              ].join(' · '),
            ),
            if (manjka > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Pri $manjka pesmih manjka avtor glasbe ali trajanje (dopolniš ju v podatkih pesmi).',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SingleChildScrollView(
                  child: DataTable(
                    columnSpacing: 16,
                    headingRowHeight: 36,
                    dataRowMinHeight: 28,
                    dataRowMaxHeight: 40,
                    columns: [for (final g in glava) DataColumn(label: Text(g))],
                    rows: [
                      for (final r in vrstice) DataRow(cells: [for (final c in r) DataCell(Text(c))]),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Zapri')),
        TextButton.icon(
          icon: const Icon(Icons.download),
          label: const Text('Shrani CSV'),
          onPressed: () async {
            // Podpičje in BOM, da Excel s slovenskimi nastavitvami pravilno razdeli stolpce in šumnike.
            String celica(String c) => c.contains(RegExp('[;"\n]')) ? '"${c.replaceAll('"', '""')}"' : c;
            final csv = '\uFEFF${[glava, ...vrstice].map((r) => r.map(celica).join(';')).join('\r\n')}';
            try {
              await FilePicker.saveFile(
                fileName: 'SAZAS ${s.ime}.csv',
                bytes: Uint8List.fromList(utf8.encode(csv)),
                mimeType: 'text/csv',
              );
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Shranjevanje ni uspelo: $e')));
              }
            }
          },
        ),
        FilledButton.icon(
          icon: const Icon(Icons.copy),
          label: const Text('Kopiraj tabelo'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: tabela));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Tabela je kopirana. Prilepi jo v Excel ali e-pošto za SAZAS.')),
              );
            }
          },
        ),
      ],
    ),
  );
}
