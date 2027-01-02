import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../baza.dart';
import '../config.dart';
import '../filtri.dart';
import '../midi/ukazi.dart';
import '../models.dart';
import '../nastavitve.dart';
import '../prijava.dart';
import '../snemanje.dart';
import '../uvodi.dart';
import 'clani_vloge.dart';
import 'efekti_zaslon.dart';
import 'deli_aplikacijo.dart';
import 'pdf_risanje.dart';
import 'midi_zaslon.dart';
import 'govori.dart' show NastavitveGovora;
import 'glasba_nastavitve.dart';
import 'mikser_nastavitve.dart';
import 'tipkovnica_zaslon.dart';
import 'nadzorna_plosca.dart' show NadzornaNastavitveZaslon;
import '../luci/obraz_gobo.dart' show ObrazGobo;
import 'obraz_gobo_zaslon.dart';
import 'vrstica_nastavitve.dart';
import 'stikalo_zaslon.dart' show NastavitveStikalZaslon, barvaStikala;

/// Ena nastavitev: besedilo za iskanje in gradnja vrstice (ali več vrstic).
typedef _Postavka = ({String iskanje, List<Widget> Function(BuildContext context) vrstice});

/// Skupina nastavitev (svoja stran).
typedef _Skupina = ({String ime, IconData ikona, String opis, List<_Postavka> postavke});

/// Nastavitve: prva stran je seznam skupin (vsaka odpre svojo stran) in iskanje po vseh nastavitvah.
class NastavitveZaslon extends StatefulWidget {
  const NastavitveZaslon({super.key, required this.baza, this.prijava});

  final Baza baza;

  /// Za deljenje aplikacije in urejanje članov (samo administrator).
  final Prijava? prijava;

  @override
  State<NastavitveZaslon> createState() => _NastavitveZaslonState();
}

class _NastavitveZaslonState extends State<NastavitveZaslon> {
  final _iskanje = TextEditingController();

  Baza get baza => widget.baza;

  @override
  void dispose() {
    _iskanje.dispose();
    super.dispose();
  }

  static _Postavka _p(String iskanje, List<Widget> Function(BuildContext context) vrstice) =>
      (iskanje: iskanje, vrstice: vrstice);

  /// Nastavitve po sklopih: postavke iz [_vsePostavke], razvrščene po vsebini.
  List<_Skupina> _skupine() {
    final vse = [for (final s in _vsePostavke()) ...s.postavke];
    final uporabljene = <_Postavka>{};
    List<_Postavka> izberi(List<String> zacetki) => [
      for (final z in zacetki)
        for (final p in vse)
          if (p.iskanje.startsWith(z) && uporabljene.add(p)) p,
    ];
    final admin = widget.prijava != null && baza.jeAdministrator;
    final skupine = <_Skupina>[
      (
        ime: 'Videz',
        ikona: Icons.palette_outlined,
        opis: 'Tema in barva, velikost gumbov, usmeritev, zaslon, utrip tempa',
        postavke: izberi(['Tema', 'Velikost gumbov', 'Vrstni red gumbov', 'Usmeritev', 'Zaslon ostane', 'Utrip tempa']),
      ),
      (
        ime: 'Pesem',
        ikona: Icons.article_outlined,
        opis: 'Akordi, PDF, oblački, vrstice in orodja v orodni vrstici',
        postavke: izberi([
          'Akordi',
          'Najprej PDF',
          'PDF čez',
          'Povečave',
          'Orodni vrstici',
          'Vrstica pod orodno',
          'Oblački',
          'Spodnja vrstica',
        ]),
      ),
      (
        ime: 'Seznami in iskalnik',
        ikona: Icons.list_alt,
        opis: 'Vrstica na seznamu, iskalnik, čakalna vrsta, odigrane pesmi',
        postavke: izberi([
          'Vrstica na seznamu',
          'Ikoni',
          'Iskalnik',
          'V iskalniku',
          'Napis v čakalni',
          'Pesem je odigrana',
        ]),
      ),
      (
        ime: 'Geste, tipke in nožno stikalo',
        ikona: Icons.touch_app_outlined,
        opis: 'Geste na pesmi, bližnjice tipkovnice in nožno stikalo',
        postavke: izberi(['Geste', 'Nožno stikalo', 'Tipkovnica']),
      ),
      (
        ime: 'Špil',
        ikona: Icons.groups_outlined,
        opis: 'Vloga, sledenje, obračanje, rezervni vodja, runda in pavza',
        postavke: izberi(['Vloga', 'Sledi', 'Pošiljam', 'Sprejemam', 'Rezervni', 'Vsak lahko', 'Runda']),
      ),
      (
        ime: 'Zvok',
        ikona: Icons.volume_up_outlined,
        opis: 'Uvodi, playback, zvočni efekti (FX), snemanje, izhodi in vhod',
        postavke: izberi(['Zvok']),
      ),
      (
        ime: 'Glasba med pavzami',
        ikona: Icons.queue_music,
        opis: 'Playliste iz map, crossfade, izhod, mono',
        postavke: izberi(['Glasba']),
      ),
      (
        ime: 'Naprave',
        ikona: Icons.settings_input_component_outlined,
        opis: 'MIDI naprave in kanali, Tyros, mešalka XR18',
        postavke: izberi(['Nastavitve MIDI', 'Tyros', 'Mešalka']),
      ),
      if (admin)
        (
          ime: 'Administrator',
          ikona: Icons.admin_panel_settings_outlined,
          opis: 'Člani in vloge, deljenje aplikacije, nastavitve pogleda za vse',
          postavke: izberi(['Člani', 'Deli', 'Pošlji moje']),
        ),
    ];
    // Kar ni razvrščeno (nova nastavitev), ostane vidno v sklopu Pesem.
    final ostale = [
      for (final p in vse)
        if (!uporabljene.contains(p)) p,
    ];
    if (ostale.isNotEmpty) skupine[1].postavke.addAll(ostale);
    return skupine;
  }

  List<_Skupina> _vsePostavke() {
    final n = Nastavitve.aplikacija;
    final prijava = widget.prijava;
    final admin = prijava != null && baza.jeAdministrator;
    return [
      (
        ime: 'Prikaz',
        ikona: Icons.visibility_outlined,
        opis: 'Tema, akordi, PDF, zaslon, utrip tempa',
        postavke: [
          _p(
            'Tema svetla temna črna barva poudarka',
            (c) => [
              VrsticaNastavitve(
                title: const Text('Tema'),
                trailing: DropdownButton<TemaAplikacije>(
                  key: const ValueKey('tema'),
                  value: n.tema,
                  items: [for (final t in TemaAplikacije.values) DropdownMenuItem(value: t, child: Text(t.ime))],
                  onChanged: (t) => n.nastaviTemo(t ?? TemaAplikacije.temna),
                ),
              ),
              ListTile(
                title: const Text('Barva poudarka'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (i, (ime, barva)) in barveTeme.indexed)
                        Tooltip(
                          message: ime,
                          child: InkWell(
                            key: ValueKey('barva-teme-$i'),
                            customBorder: const CircleBorder(),
                            onTap: () => n.nastaviBarvoTeme(i),
                            child: CircleAvatar(
                              radius: 18,
                              backgroundColor: Color(barva),
                              child: n.barvaTeme == i ? const Icon(Icons.check, color: Colors.white) : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          _p(
            'Akordi nad besedilom pevci',
            (c) => [
              SwitchListTile(
                title: const Text('Akordi nad besedilom'),
                subtitle: const Text(
                  'Izklopi, če akordov ne potrebuješ (npr. pevci). Risbe na besedilu se lahko zamaknejo.',
                ),
                value: n.akordi,
                onChanged: n.nastaviAkorde,
              ),
            ],
          ),
          _p(
            'Najprej PDF',
            (c) => [
              SwitchListTile(
                title: const Text('Najprej PDF'),
                subtitle: const Text('Pri pesmi z besedilom in PDF-jem se najprej pokaže PDF'),
                value: n.pdfNajprej,
                onChanged: n.nastaviPdfNajprej,
              ),
            ],
          ),
          _p(
            'PDF čez cel zaslon',
            (c) => [
              SwitchListTile(
                key: const ValueKey('pdf-cel-zaslon'),
                title: const Text('PDF čez cel zaslon'),
                subtitle: const Text(
                  'Vrstici se skrijeta; dotik zgornjega roba ju za nekaj sekund pokaže, spodaj je naslednja pesem',
                ),
                value: n.pdfCelZaslon,
                onChanged: n.nastaviPdfCelZaslon,
              ),
            ],
          ),
          _p(
            'Povečave PDF-jev ščip ponastavi',
            (c) => [
              ListTile(
                title: const Text('Povečave PDF-jev'),
                subtitle: const Text(
                  'Ščip na PDF-ju se zapomni za tisto pesem. Pisavo besedila nastavi urednik pri pesmi in je enaka za vse.',
                ),
                trailing: TextButton(onPressed: n.ponastaviPovecavePesmi, child: const Text('Ponastavi')),
              ),
            ],
          ),
          _p(
            'Vrstni red gumbov zgoraj desno špil runda tonski tehnik setliste osveži',
            (c) => [
              ListTile(
                key: const ValueKey('vrstni-red-vrha'),
                leading: const Icon(Icons.swap_horiz),
                title: const Text('Vrstni red gumbov zgoraj'),
                subtitle: Text(
                  '${n.vrhRed.map((g) => g.ime.split(' ').first).join(' · ')}'
                  '${baza.jeAdministrator ? ' (za vse: Pošlji moje nastavitve pogleda vsem)' : ''}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const VrstniRedVrhaZaslon())),
              ),
            ],
          ),
          _p(
            'Velikost gumbov orodna vrstica večji',
            (c) => [
              VrsticaNastavitve(
                title: const Text('Velikost gumbov'),
                subtitle: const Text('Gumbi v orodni vrstici (iskanje, Špil …), za lažje tapkanje na tej napravi'),
                trailing: DropdownButton<double>(
                  key: const ValueKey('velikost-gumbov'),
                  value: n.velikostGumbov,
                  onChanged: (v) => v == null ? null : n.nastaviVelikostGumbov(v),
                  items: [
                    for (final e in Nastavitve.velikostiGumbov.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                ),
              ),
            ],
          ),
          _p(
            'Geste tap dva prsta trije prsti rob pridržanje',
            (c) => [
              for (final g in Gesta.values)
                VrsticaNastavitve(
                  title: Text(g.ime),
                  subtitle: g == Gesta.triPrsti
                      ? const Text('Na nekaterih napravah ima sistem svojo gesto s tremi prsti')
                      : null,
                  trailing: DropdownButton<DejanjeMidi?>(
                    key: ValueKey('gesta-${g.name}'),
                    value: n.geste[g],
                    onChanged: (d) => n.nastaviGesto(g, d),
                    items: [
                      const DropdownMenuItem<DejanjeMidi?>(value: null, child: Text('Nič')),
                      for (final d in DejanjeMidi.values) DropdownMenuItem(value: d, child: Text(d.oznaka)),
                    ],
                  ),
                ),
            ],
          ),
          _p(
            'Usmeritev zaslona pokončno ležeče',
            (c) => [
              VrsticaNastavitve(
                title: const Text('Usmeritev zaslona'),
                subtitle: const Text('Zaklep na tej napravi (Android; na iPadu v nadzornem centru)'),
                trailing: DropdownButton<Usmeritev>(
                  key: const ValueKey('usmeritev'),
                  value: n.usmeritev,
                  onChanged: (u) => u == null ? null : n.nastaviUsmeritev(u),
                  items: [for (final u in Usmeritev.values) DropdownMenuItem(value: u, child: Text(u.ime))],
                ),
              ),
            ],
          ),
          _p(
            'Zaslon ostane prižgan ugasne',
            (c) => [
              SwitchListTile(
                title: const Text('Zaslon ostane prižgan'),
                subtitle: const Text('Med uporabo aplikacije se zaslon ne ugasne'),
                value: n.zaslonPrizgan,
                onChanged: n.nastaviZaslonPrizgan,
              ),
            ],
          ),
          _p(
            'Utrip tempa BPM',
            (c) => [
              SwitchListTile(
                title: const Text('Utrip tempa'),
                subtitle: const Text('Pri podatku Tempo (BPM) v vrstici pesmi utripa pika v tempu'),
                value: n.utripTempa,
                onChanged: n.nastaviUtripTempa,
              ),
            ],
          ),
        ],
      ),
      (
        ime: 'Pesem na zaslonu',
        ikona: Icons.article_outlined,
        opis: 'Orodni vrstici, vrstica z naslovom, oblački, spodnja vrstica',
        postavke: [
          _p(
            'Orodni vrstici pri pesmi orodja zgoraj spodaj skrito skupina več',
            (c) => [
              const ListTile(
                title: Text('Orodni vrstici pri pesmi', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  'Kaj je zgoraj, kaj v vrstici spodaj, kaj v skupini ⌄ (skrajno desno zgoraj) in kaj skrito',
                ),
              ),
              // Runda in Špil sta vedno desno zgoraj (pred ⌄ pri pesmi in pred ⋮ na seznamu).
              for (final o in Orodje.values)
                if (o != Orodje.spil && o != Orodje.runda)
                  VrsticaNastavitve(
                    title: Text(o.opis),
                    trailing: DropdownButton<Mesto>(
                      value: n.mesto(o),
                      onChanged: (m) => m == null ? null : n.nastaviOrodje(o, m),
                      items: [for (final m in Mesto.values) DropdownMenuItem(value: m, child: Text(m.ime))],
                    ),
                  ),
            ],
          ),
          _p(
            'Vrstica pod orodno vrstico naslov barva vrstice',
            (c) => [
              const ListTile(
                title: Text('Vrstica pod orodno vrstico pri pesmi', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  'Trije deli; prazni se umaknejo, kratki (npr. tonaliteta) vzamejo le svojo širino, '
                  'daljši (npr. naslov) preostanek. Vse »Nič« skrije vrstico.',
                ),
              ),
              for (final (i, ime) in [(0, 'Levo'), (1, 'Sredina'), (2, 'Desno')])
                VrsticaNastavitve(
                  title: Text(ime),
                  trailing: DropdownButton<InfoVrstice>(
                    value: n.zgoraj[i],
                    onChanged: (v) => v == null ? null : n.nastaviZgoraj(i, v),
                    items: [for (final v in InfoVrstice.values) DropdownMenuItem(value: v, child: Text(v.ime))],
                  ),
                ),
              IzbiraBarve(
                naslov: 'Barva vrstice z naslovom',
                barva: n.barvaZgoraj,
                izberi: (b) => n.nastaviBarvoVrstice(zgoraj: true, barva: b),
              ),
            ],
          ),
          _p(
            'Oblački na besedilu tonaliteta',
            (c) => [
              ListTile(
                title: const Text('Oblački na besedilu', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('V zgornjem levem ali desnem kotu pesmi, zloženi navzdol'),
                trailing: TextButton.icon(
                  key: const ValueKey('dodaj-oblacek'),
                  icon: const Icon(Icons.add),
                  label: const Text('Dodaj'),
                  onPressed: () async {
                    final o = await _urediOblacek(c, const Oblacek(vsebina: InfoVrstice.tonaliteta));
                    if (o != null) await n.nastaviOblacke([...n.oblacki, o]);
                  },
                ),
              ),
              for (final (i, o) in n.oblacki.indexed)
                ListTile(
                  leading: CircleAvatar(
                    radius: 12,
                    backgroundColor: o.barva == null ? Theme.of(c).colorScheme.primaryContainer : Color(o.barva!),
                  ),
                  title: Text(o.vsebina.ime),
                  subtitle: Text('${Oblacek.velikosti[o.velikost]} · ${o.levo ? 'levo' : 'desno'}'),
                  onTap: () async {
                    final nov = await _urediOblacek(c, o);
                    if (nov != null) await n.nastaviOblacke([...n.oblacki]..[i] = nov);
                  },
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Višje',
                        icon: const Icon(Icons.arrow_upward),
                        onPressed: i == 0
                            ? null
                            : () => n.nastaviOblacke(
                                [...n.oblacki]
                                  ..removeAt(i)
                                  ..insert(i - 1, o),
                              ),
                      ),
                      IconButton(
                        tooltip: 'Odstrani',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => n.nastaviOblacke([...n.oblacki]..removeAt(i)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          _p(
            'Spodnja vrstica pri pesmi barva spodnje vrstice',
            (c) => [
              const ListTile(
                title: Text('Spodnja vrstica pri pesmi', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Trije deli; prazni se umaknejo. Iskanje je vedno desno'),
              ),
              for (final (i, ime) in [(0, 'Levo'), (1, 'Sredina'), (2, 'Desno')])
                VrsticaNastavitve(
                  title: Text(ime),
                  trailing: DropdownButton<InfoVrstice>(
                    value: n.spodaj[i],
                    onChanged: (v) => v == null ? null : n.nastaviSpodaj(i, v),
                    items: [for (final v in InfoVrstice.values) DropdownMenuItem(value: v, child: Text(v.ime))],
                  ),
                ),
              IzbiraBarve(
                naslov: 'Barva spodnje vrstice',
                barva: n.barvaSpodaj,
                izberi: (b) => n.nastaviBarvoVrstice(zgoraj: false, barva: b),
              ),
            ],
          ),
        ],
      ),
      (
        ime: 'Seznami in iskalnik',
        ikona: Icons.list_alt,
        opis: 'Vrstica na seznamu, iskalnik, čakalna vrsta, odigrane pesmi',
        postavke: [
          _p(
            'Vrstica na seznamu pesmi podatki playliste',
            (c) => [
              ListTile(
                title: const Text('Vrstica na seznamu pesmi in v playlistah'),
                subtitle: _cipi(n.poljaSeznama, n.nastaviPoljaSeznama, {PoljePesmi.naslov, PoljePesmi.spremenjeno}),
              ),
            ],
          ),
          _p(
            'Ikoni besedila in PDF-ja na seznamu',
            (c) => [
              SwitchListTile(
                title: const Text('Ikoni besedila in PDF-ja na seznamu'),
                value: n.ikoneSeznama,
                onChanged: n.nastaviIkoneSeznama,
              ),
            ],
          ),
          _p(
            'Iskalnik pesmi podatki pod naslovom',
            (c) => [
              ListTile(
                title: const Text('Iskalnik pesmi: podatki pod naslovom'),
                subtitle: _cipi(n.poljaIskalnika, n.nastaviPoljaIskalnika, {
                  PoljePesmi.naslov,
                  PoljePesmi.spremenjeno,
                  PoljePesmi.koda,
                }),
              ),
            ],
          ),
          _p(
            'V iskalniku skrij igrane pesmi',
            (c) => [
              SwitchListTile(
                key: const ValueKey('skrij-igrane'),
                title: const Text('V iskalniku skrij igrane pesmi'),
                subtitle: const Text('Ob listanju jih ni; ko vpišeš besedo, jih iskalnik najde.'),
                value: n.skrijIgrane,
                onChanged: n.nastaviSkrijIgrane,
              ),
            ],
          ),
          _p(
            'Napis v čakalni vrsti harmonika utripa',
            (c) => [
              ListTile(
                title: const Text('Napis v čakalni vrsti'),
                subtitle: _cipi(n.poljaVrste, n.nastaviPoljaVrste, {PoljePesmi.spremenjeno}),
              ),
              const ListTile(
                dense: true,
                subtitle: Text('Če je izbrana harmonika, napis utripa v barvi harmonike, ko jo je treba zamenjati.'),
              ),
            ],
          ),
          _p(
            'Pesem je odigrana ko je odprta dnevnik igranja minute',
            (c) => [
              VrsticaNastavitve(
                title: const Text('Pesem je odigrana, ko je odprta'),
                subtitle: const Text(
                  'Siva ikona predvajanja na vseh seznamih (velja 12 ur); takrat gre pesem tudi v dnevnik igranja',
                ),
                trailing: DropdownButton<int>(
                  value: n.minuteOdigrane,
                  onChanged: (v) => v == null ? null : n.nastaviMinuteOdigrane(v),
                  items: [
                    for (final m in const [0, 1, 2, 3, 4, 5, 10])
                      DropdownMenuItem(value: m, child: Text(m == 0 ? 'nikoli' : '$m min')),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      (
        ime: 'Špil',
        ikona: Icons.cast_connected,
        opis: 'Sledenje, obračanje, rezervni vodja, runda in pavza',
        postavke: [
          _p(
            'Vloga na špilu vodja sledilec',
            (c) => [
              const ListTile(title: Text('Vloga na špilu'), subtitle: Text('Vodja, sledilec ali sama: gumb Špil')),
            ],
          ),
          _p(
            'Sledi pesmim vodje samodejno sledenje',
            (c) => [
              SwitchListTile(
                title: const Text('Sledi pesmim vodje'),
                subtitle: const Text('Ko slediš, se pesem, ki jo izbere vodja, odpre sama'),
                value: n.samodejnoSledenje,
                onChanged: n.nastaviSamodejnoSledenje,
              ),
            ],
          ),
          _p(
            'Nadzorna plošča ob odprtju pesmi',
            (c) => [
              ListTile(
                key: const ValueKey('nastavitve-nadzorna'),
                leading: const Icon(Icons.dashboard_outlined),
                title: const Text('Nadzorna plošča'),
                subtitle: Text(
                  n.nadzornaObPesmi ? 'Odpre se ob vsaki pesmi (namesto besedila)' : 'Ob odprtju pesmi: besedilo',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const NadzornaNastavitveZaslon())),
              ),
            ],
          ),
          _p(
            'Pošiljam obračanje',
            (c) => [
              SwitchListTile(
                title: const Text('Pošiljam obračanje'),
                subtitle: const Text('Pesem, ki jo odprem na špilu, se odpre vsem (če administrator dovoli)'),
                value: n.posiljamObracanje,
                onChanged: n.nastaviPosiljamObracanje,
              ),
            ],
          ),
          _p(
            'Sprejemam obračanje drugih',
            (c) => [
              SwitchListTile(
                title: const Text('Sprejemam obračanje drugih'),
                subtitle: const Text('Pesmi, ki jih za vse odprejo drugi sledilci; izklopljeno = sledim samo vodji'),
                value: n.sprejemamObracanje,
                onChanged: n.nastaviSprejemamObracanje,
              ),
            ],
          ),
          if (baza.smeVoditi && !Config.prekoVodje)
            _p(
              'Rezervni vodja',
              (c) => [
                SwitchListTile(
                  title: const Text('Rezervni vodja'),
                  subtitle: const Text(
                    'Ko vodja na špilu izpade za 10 s, ta naprava sama prevzame vodenje z isto čakalno vrsto. '
                    'Ko se prvi vodja vrne, mu spet sledi.',
                  ),
                  value: n.rezervniVodja,
                  onChanged: n.nastaviRezervnegaVodjo,
                ),
              ],
            ),
          if (admin)
            _p(
              'Vsak lahko obrne pesem za vse neprijavljene iPadi',
              (c) => [_ObracanjeZaVse(baza: baza, api: Api(prijava.zeton))],
            ),
          _p(
            'Runda in pavza gumba v oknu ure',
            (c) => [
              ListTile(
                title: const Text('Runda in pavza'),
                subtitle: Text(
                  admin
                      ? 'Gumba v oknu ure zgoraj; enaka sta za vse v zasedbi'
                      : 'Gumba v oknu ure zgoraj; enaka za vse v zasedbi, nastavi ju administrator',
                ),
              ),
              _GumbRundeNastavitev(baza: baza, pavza: true, api: admin ? Api(prijava.zeton) : null),
              _GumbRundeNastavitev(baza: baza, pavza: false, api: admin ? Api(prijava.zeton) : null),
            ],
          ),
        ],
      ),
      (
        ime: 'Zvok',
        ikona: Icons.volume_up_outlined,
        opis: 'Uvodi, playback, zvočni efekti (FX), izhodi in vhod',
        postavke: [
          _p(
            'Zvok uvodi playback zvočni efekti FX izhod vhod snemanje hrani lokalno',
            (c) => [_ZvokNastavitve(baza: baza, prijava: prijava)],
          ),
        ],
      ),
      (
        ime: 'MIDI in tipkovnica',
        ikona: Icons.piano,
        opis: 'Nastavitve MIDI, Tyros, tipkovnica in nožno stikalo',
        postavke: [
          _p(
            'Nastavitve MIDI naprave kanali',
            (c) => [
              ListTile(
                leading: const Icon(Icons.piano),
                title: const Text('MIDI naprave in kanali'),
                subtitle: const Text('Vklop MIDI, vhodi in izhodi, takt, XY pad'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => MidiNastavitveZaslon(baza: baza))),
              ),
            ],
          ),
          _p(
            'Nožna stikala profil meniji gumbi pedal Chocolate',
            (c) => [
              ListTile(
                key: const ValueKey('nastavitve-stikala'),
                leading: const Icon(Icons.gamepad_outlined, color: barvaStikala),
                title: const Text('Nožna stikala'),
                subtitle: const Text('Profili, meniji, dolg in dvojni pritisk, pari gumbov, pogled spodaj'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => NastavitveStikalZaslon(baza: baza))),
              ),
            ],
          ),
          _p(
            'Glasba med pavzami playlista crossfade predvajalnik mono izhod',
            (c) => [
              ListTile(
                key: const ValueKey('nastavitve-glasba'),
                leading: const Icon(Icons.queue_music),
                title: const Text('Glasba med pavzami'),
                subtitle: const Text('Playliste iz map, crossfade, izhod, mono (predvaja računalnik)'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const GlasbaNastavitveZaslon())),
              ),
            ],
          ),
          _p(
            'Mešalka XR18 OSC mixer fejderji AUX in-ear iDCA DCA mute mix on intercom merilniki govori poslušaj tonski tehnik',
            (c) => [
              ListTile(
                key: const ValueKey('nastavitve-mikser'),
                leading: const Icon(Icons.tune),
                title: const Text('Mešalka XR18'),
                subtitle: const Text('Naslov IP (na vodji), moj AUX, trakovi v oknu, virtualni DCA-ji'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  c,
                  MaterialPageRoute<void>(
                    builder: (_) => MikserNastavitveZaslon(
                      baza: baza,
                      api: widget.prijava?.prijavljen == true ? Api(widget.prijava!.zeton) : null,
                    ),
                  ),
                ),
              ),
              const NastavitveGovora(),
            ],
          ),
          if (ObrazGobo.mogoce) _p('Gobo z obrazom kamera luči glava', (c) => [const NastavitveObrazGobo()]),
          if (admin) _p('Tyros MIDI kanal banka', (c) => [_Tyros(baza: baza, api: Api(prijava.zeton))]),
          _p(
            'Nožno stikalo MIDI pedal učenje signal dejanje nazadnje prejeto poslano intercom špilej pavza',
            (c) => [
              ListTile(
                key: const ValueKey('nastavitve-nozno-stikalo'),
                leading: const Icon(Icons.touch_app),
                title: const Text('Nožno stikalo (MIDI)'),
                subtitle: const Text('Nauči stikalo, izberi dejanje; nazadnje prejeto in poslano'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => NoznoStikaloZaslon(baza: baza))),
              ),
            ],
          ),
          _p(
            'Tipkovnica bližnjice nožno stikalo BT',
            (c) => [
              ListTile(
                key: const ValueKey('nastavitve-tipkovnica'),
                leading: const Icon(Icons.keyboard_outlined),
                title: const Text('Tipkovnica'),
                subtitle: const Text('Bližnjice za tipkovnico in nožno stikalo BT (npr. i = iskalnik)'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const TipkovnicaZaslon())),
              ),
            ],
          ),
        ],
      ),
      if (admin)
        (
          ime: 'Administrator',
          ikona: Icons.admin_panel_settings_outlined,
          opis: 'Člani in vloge, deli aplikacijo, nastavitve pogleda za vse',
          postavke: [
            _p(
              'Člani in vloge dostop urejevalec gledalec sme voditi',
              (c) => [
                ListTile(
                  key: const ValueKey('nastavitve-clani'),
                  leading: const Icon(Icons.people_outline),
                  title: const Text('Člani in vloge'),
                  subtitle: const Text('Dostop do aplikacije in vloge po zasedbah'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    c,
                    MaterialPageRoute<void>(
                      builder: (_) => ClaniVlogeZaslon(baza: baza, prijava: prijava),
                    ),
                  ),
                ),
              ],
            ),
            _p(
              'Deli aplikacijo povezave Android Windows splet',
              (c) => [
                ListTile(
                  leading: const Icon(Icons.share),
                  title: const Text('Deli aplikacijo'),
                  subtitle: const Text('Povezave za Android, Windows in splet'),
                  onTap: () => deliAplikacijo(c, Api(prijava.zeton)),
                ),
              ],
            ),
            _p(
              'Pošlji moje nastavitve pogleda vsem',
              (c) => [
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Pošlji moje nastavitve pogleda vsem'),
                  subtitle: const Text(
                    'Vrstice, barve, pisava, seznam, iskalnik, orodja. Ostali jih ob osvežitvi lahko prevzamejo.',
                  ),
                  onTap: () => _posljiPogled(c, Api(prijava.zeton), baza),
                ),
              ],
            ),
          ],
        ),
    ];
  }

  /// Čipi za izbiro podatkov pesmi (vrstni red kot v PoljePesmi).
  static Widget _cipi(
    List<PoljePesmi> izbrana,
    Future<void> Function(List<PoljePesmi>) nastavi,
    Set<PoljePesmi> brez,
  ) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final polje in PoljePesmi.values)
        if (!brez.contains(polje))
          FilterChip(
            label: Text(polje.ime),
            selected: izbrana.contains(polje),
            onSelected: (da) => nastavi([
              for (final x in PoljePesmi.values)
                if (x == polje ? da : izbrana.contains(x)) x,
            ]),
          ),
    ],
  );

  static List<Widget> _vrstice(BuildContext context, List<_Postavka> postavke) => [
    for (final (i, p) in postavke.indexed) ...[if (i > 0) const Divider(height: 1), ...p.vrstice(context)],
  ];

  void _odpriSkupino(_Skupina s) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(s.ime)),
        body: ListenableBuilder(
          listenable: Nastavitve.aplikacija,
          // Skupino zgradi znova, da vrstice pokažejo novo stanje.
          builder: (context, _) {
            final zdaj = _skupine().where((x) => x.ime == s.ime).firstOrNull ?? s;
            return ListView(children: _vrstice(context, zdaj.postavke));
          },
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Nastavitve')),
    body: ListenableBuilder(
      listenable: Listenable.merge([Nastavitve.aplikacija, _iskanje]),
      builder: (context, _) {
        final skupine = _skupine();
        final q = poenostavi(_iskanje.text.trim());
        return ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: TextField(
                key: const ValueKey('nastavitve-isci'),
                controller: _iskanje,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Išči nastavitev (npr. tema, MIDI, sledi)',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: _iskanje.text.isEmpty
                      ? null
                      : IconButton(icon: const Icon(Icons.clear), onPressed: _iskanje.clear),
                ),
              ),
            ),
            if (q.isEmpty) ...[
              const ListTile(dense: true, subtitle: Text('Velja samo za to napravo (razen pri administratorju).')),
              for (final s in skupine)
                ListTile(
                  key: ValueKey('skupina-${s.ime}'),
                  leading: Icon(s.ikona),
                  title: Text(s.ime),
                  subtitle: Text(s.opis),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _odpriSkupino(s),
                ),
            ] else
              for (final s in skupine)
                if (s.postavke.where((p) => poenostavi('${p.iskanje} ${s.ime}').contains(q)).toList() case final zadetki
                    when zadetki.isNotEmpty) ...[
                  ListTile(
                    dense: true,
                    title: Text(s.ime, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                  ),
                  ..._vrstice(context, zadetki),
                ],
          ],
        );
      },
    ),
  );
}

/// Napis, barva in MIDI ukaz enega gumba v oknu runde.
class _GumbRundeNastavitev extends StatefulWidget {
  const _GumbRundeNastavitev({required this.baza, required this.pavza, this.api});

  final Baza baza;
  final bool pavza;

  /// Samo administrator: shrani v bazo za vso zasedbo (drugi gumba le vidijo).
  final Api? api;

  @override
  State<_GumbRundeNastavitev> createState() => _GumbRundeNastavitevState();
}

class _GumbRundeNastavitevState extends State<_GumbRundeNastavitev> {
  GumbRunde get _g => widget.pavza ? Nastavitve.aplikacija.pavza : Nastavitve.aplikacija.igranje;
  late final _napis = TextEditingController(text: _g.napis);
  late final _midi = TextEditingController(text: _g.midi)..addListener(_shrani);

  Timer? _vBazo;

  bool get _smem => widget.api != null;

  @override
  void initState() {
    super.initState();
    // Administrator prvič: dotedanja gumba s te naprave postaneta skupna.
    final api = widget.api;
    if (api != null && widget.pavza && widget.baza.gumbRunde(true) == null) {
      final n = Nastavitve.aplikacija;
      widget.baza.shraniGumbeRunde(api, pavza: n.pavza, igranje: n.igranje).catchError((Object _) {});
    }
  }

  void _shrani({int? barva}) {
    if (!_smem) return;
    Nastavitve.aplikacija.nastaviGumbRunde(
      widget.pavza,
      _g.kopija(napis: _napis.text.trim().isEmpty ? null : _napis.text.trim(), midi: _midi.text.trim(), barva: barva),
    );
    setState(() {});
    // V bazo šele, ko neha tipkati.
    _vBazo?.cancel();
    _vBazo = Timer(const Duration(milliseconds: 1200), () {
      final n = Nastavitve.aplikacija;
      widget.baza.shraniGumbeRunde(widget.api!, pavza: n.pavza, igranje: n.igranje).catchError((Object _) {});
    });
  }

  @override
  void dispose() {
    _vBazo?.cancel();
    _napis.dispose();
    _midi.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _napis,
                  enabled: _smem,
                  decoration: InputDecoration(
                    labelText: widget.pavza ? 'Gumb za pavzo' : 'Gumb za igranje',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => _shrani(),
                ),
              ),
              const SizedBox(width: 8),
              for (final b in barveGumbov)
                GestureDetector(
                  onTap: _smem ? () => _shrani(barva: b.toARGB32()) : null,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: b,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _g.barva == b.toARGB32() ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_smem)
            PoljeMidi(oznaka: 'MIDI ob kliku (neobvezno)', vnos: _midi, knjiznica: widget.baza.midi)
          else if (_g.midi.isNotEmpty)
            Text('MIDI ob kliku: ${_g.midi}', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Administrator pošlje svoje nastavitve pogleda; drugi jih ob osvežitvi lahko prevzamejo.
Future<void> _posljiPogled(BuildContext context, Api api, Baza baza) async {
  final messenger = ScaffoldMessenger.of(context);
  final da = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Pošlji nastavitve pogleda?'),
      content: const Text(
        'Vsi člani bodo ob naslednji osvežitvi vprašani, ali prevzamejo tvoje nastavitve pogleda. '
        'Zraven so tvoji hitri filtri po mapah. Povečave posameznih pesmi, zasedba in MIDI ostanejo njihovi.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Prekliči')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Pošlji')),
      ],
    ),
  );
  if (da != true) return;
  try {
    final n = Nastavitve.aplikacija;
    // Zraven gredo tudi moji hitri filtri po mapah (prejemnik jih ob prevzemu shrani k sebi).
    final filtri = baza.mojeNastavitve[FiltriClana.kljuc];
    final vsebina = filtri == null
        ? await n.izvoziPogled()
        : jsonEncode({...(jsonDecode(await n.izvoziPogled()) as Map), 'filtri': filtri});
    await api.posljiPogled(vsebina);
    await n.oznaciPogled(vsebina);
    messenger.showSnackBar(const SnackBar(content: Text('Nastavitve pogleda so poslane.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Pošiljanje ni uspelo: $e')));
  }
}

/// Barva ozadja vrstice: privzeta (tema) ali ena od ponujenih.
class IzbiraBarve extends StatelessWidget {
  const IzbiraBarve({super.key, required this.naslov, required this.barva, required this.izberi});

  final String naslov;
  final int? barva;
  final void Function(int?) izberi;

  static const barve = [
    0xFF1565C0,
    0xFF00838F,
    0xFF2E7D32,
    0xFF9E9D24,
    0xFFF9A825,
    0xFFEF6C00,
    0xFFC62828,
    0xFFAD1457,
    0xFF6A1B9A,
    0xFF37474F,
    0xFF000000,
    0xFFFFFFFF,
  ];

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    Widget krog(int? b) => InkWell(
      customBorder: const CircleBorder(),
      onTap: () => izberi(b),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: b == null ? tema.colorScheme.surfaceContainer : Color(b),
          border: Border.all(
            color: b == barva ? tema.colorScheme.primary : tema.dividerColor,
            width: b == barva ? 3 : 1,
          ),
        ),
        child: b == null ? const Icon(Icons.format_color_reset, size: 16) : null,
      ),
    );
    return ListTile(
      title: Text(naslov),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(spacing: 8, runSpacing: 8, children: [krog(null), for (final b in barve) krog(b)]),
      ),
    );
  }
}

/// Okno za urejanje oblačka: podatek, velikost, kot in barva.
Future<Oblacek?> _urediOblacek(BuildContext context, Oblacek zacetni) => showDialog<Oblacek>(
  context: context,
  builder: (context) {
    var o = zacetni;
    return StatefulBuilder(
      builder: (context, nastavi) => AlertDialog(
        title: const Text('Oblaček'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<InfoVrstice>(
                  initialValue: o.vsebina,
                  decoration: const InputDecoration(labelText: 'Podatek'),
                  items: [
                    for (final v in InfoVrstice.values)
                      if (v != InfoVrstice.nic) DropdownMenuItem(value: v, child: Text(v.ime)),
                  ],
                  onChanged: (v) => v == null ? null : nastavi(() => o = o.kopija(vsebina: v)),
                ),
                const SizedBox(height: 16),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    for (final (i, ime) in Oblacek.velikosti.indexed) ButtonSegment(value: i, label: Text(ime)),
                  ],
                  selected: {o.velikost},
                  onSelectionChanged: (v) => nastavi(() => o = o.kopija(velikost: v.first)),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: true, icon: Icon(Icons.north_west), label: Text('Levo')),
                    ButtonSegment(value: false, icon: Icon(Icons.north_east), label: Text('Desno')),
                  ],
                  selected: {o.levo},
                  onSelectionChanged: (v) => nastavi(() => o = o.kopija(levo: v.first)),
                ),
                IzbiraBarve(
                  naslov: 'Barva oblačka',
                  barva: o.barva,
                  izberi: (b) => nastavi(() => o = o.kopija(barva: () => b)),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
          FilledButton(
            key: const ValueKey('shrani-oblacek'),
            onPressed: () => Navigator.pop(context, o),
            child: const Text('Shrani'),
          ),
        ],
      ),
    );
  },
);

/// Zvočni uvodi, playback ter zvočni vhod in izhoda naprave.
class _ZvokNastavitve extends StatefulWidget {
  const _ZvokNastavitve({required this.baza, this.prijava});

  final Baza baza;
  final Prijava? prijava;

  @override
  State<_ZvokNastavitve> createState() => _ZvokNastavitveState();
}

class _ZvokNastavitveState extends State<_ZvokNastavitve> {
  List<IzhodZvoka>? _izhodi;
  List<VhodZvoka>? _vhodi;
  String? _vhod;
  final _prenasam = <VrstaZvoka>{};

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) _naprave();
  }

  Future<void> _naprave() async {
    List<IzhodZvoka> izhodi = const [];
    List<VhodZvoka> vhodi = const [];
    try {
      izhodi = await Predvajanje.uvodi.izhodi();
    } catch (_) {}
    try {
      vhodi = await SnemanjeSpila.aplikacija.vhodi();
    } catch (_) {}
    final vhod = await SnemanjeSpila.aplikacija.shranjenVhod();
    if (!mounted) return;
    setState(() {
      _izhodi = izhodi;
      _vhodi = vhodi;
      _vhod = vhod;
    });
  }

  Future<void> _hrani(VrstaZvoka v, bool da) async {
    final messenger = ScaffoldMessenger.of(context);
    await Nastavitve.aplikacija.nastaviHrani(v, da);
    if (!da) {
      await widget.baza.izbrisiLokalneZvoke(v);
      return;
    }
    final prijava = widget.prijava;
    if (prijava == null || !prijava.prijavljen) return;
    setState(() => _prenasam.add(v));
    try {
      final neuspeli = await widget.baza.prenesiZvoke(Api(prijava.zeton), v);
      messenger.showSnackBar(
        SnackBar(
          content: Text(neuspeli == 0 ? '${v.ime}: vse preneseno.' : '${v.ime}: neuspešnih prenosov: $neuspeli.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _prenasam.remove(v));
    }
  }

  Widget _izbiraIzhoda(VrstaZvoka v) {
    final n = Nastavitve.aplikacija;
    final izhodi = _izhodi;
    return ListTile(
      title: Text(v == VrstaZvoka.uvod ? 'Izhod za uvode' : 'Izhod za playback'),
      subtitle: Text(v == VrstaZvoka.uvod ? 'Npr. slušalke' : 'Npr. ozvočenje (USB zvočna kartica)'),
      trailing: izhodi == null
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : DropdownButton<String>(
              key: ValueKey('izhod-${v.kaj}'),
              value: izhodi.any((i) => i.id == n.izhod(v)) ? n.izhod(v) : '',
              onChanged: (id) => setState(() => n.nastaviIzhod(v, id ?? '')),
              items: [
                const DropdownMenuItem(value: '', child: Text('Privzeti izhod sistema')),
                for (final i in izhodi)
                  DropdownMenuItem(
                    value: i.id,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(i.ime, overflow: TextOverflow.ellipsis),
                    ),
                  ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = Nastavitve.aplikacija;
    final izhodi = _izhodi;
    final vhodi = _vhodi;
    return Column(
      children: [
        const ListTile(title: Text('Zvok, uvodi in playback'), subtitle: Text('Velja samo za to napravo.')),
        for (final v in VrstaZvoka.values) ...[
          SwitchListTile(
            key: ValueKey('predvajaj-${v.kaj}'),
            title: Text(v == VrstaZvoka.uvod ? 'Predvajaj uvode na tej napravi' : 'Predvajaj playback na tej napravi'),
            subtitle: Text(
              v == VrstaZvoka.uvod
                  ? 'Zvočni uvod pesmi ob odprtju, ko je uho v orodni vrstici vklopljeno'
                  : 'Gumb ▶/■ v orodni vrstici pri pesmih s playbackom (tudi nožno stikalo)',
            ),
            value: n.predvajaj(v),
            onChanged: (da) => setState(() => n.nastaviPredvajaj(v, da)),
          ),
          SwitchListTile(
            key: ValueKey('hrani-${v.kaj}'),
            title: Text(v == VrstaZvoka.uvod ? 'Hrani uvode lokalno' : 'Hrani playback lokalno'),
            subtitle: Text(
              _prenasam.contains(v)
                  ? 'Prenašam …'
                  : 'Ob osvežitvi prenese vse na napravo (deluje brez interneta); sicer se predvaja s spleta',
            ),
            value: n.hrani(v),
            onChanged: _prenasam.contains(v) ? null : (da) => setState(() => _hrani(v, da)),
          ),
          if (!kIsWeb && (izhodi == null || izhodi.isNotEmpty)) _izbiraIzhoda(v),
        ],
        ListTile(
          key: const ValueKey('nastavitve-efekti'),
          leading: const Icon(Icons.graphic_eq),
          title: const Text('Zvočni efekti (FX)'),
          subtitle: const Text('Knjižnica efektov, predvajanje na tej napravi, hrani lokalno, izhod'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => EfektiZaslon(
                baza: widget.baza,
                api: () => widget.prijava?.prijavljen ?? false ? Api(widget.prijava!.zeton) : null,
              ),
            ),
          ),
        ),
        if (!kIsWeb)
          ListTile(
            title: const Text('Zvočni vhod'),
            subtitle: const Text('Za snemanje uvodov, playbacka in špila'),
            trailing: vhodi == null
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : DropdownButton<String>(
                    key: const ValueKey('vhod-zvoka'),
                    value: vhodi.any((v) => v.id == _vhod) ? _vhod : '',
                    onChanged: (v) async {
                      await SnemanjeSpila.aplikacija.nastaviVhod(v == null || v.isEmpty ? null : v);
                      setState(() => _vhod = v);
                    },
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Privzeti vhod sistema')),
                      for (final v in vhodi)
                        DropdownMenuItem(
                          value: v.id,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220),
                            child: Text(v.ime, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}

/// Administrator: ali sledilci obračajo pesmi za vse (naslednja, prejšnja), tudi neprijavljeni iPadi.
class _ObracanjeZaVse extends StatefulWidget {
  const _ObracanjeZaVse({required this.baza, required this.api});

  final Baza baza;
  final Api api;

  @override
  State<_ObracanjeZaVse> createState() => _ObracanjeZaVseState();
}

class _ObracanjeZaVseState extends State<_ObracanjeZaVse> {
  bool _shranjujem = false;

  Future<void> _shrani({required bool vsi, required bool neprijavljeni}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _shranjujem = true);
    try {
      await widget.baza.shraniObracanje(widget.api, vsi: vsi, neprijavljeni: neprijavljeni);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Shranjevanje ni uspelo: $e')));
    } finally {
      if (mounted) setState(() => _shranjujem = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.baza.obracanje;
    return Column(
      children: [
        SwitchListTile(
          key: const ValueKey('obracajo-vsi'),
          secondary: const Icon(Icons.swap_horiz),
          title: const Text('Vsak lahko obrne pesem za vse'),
          subtitle: const Text(
            'Na špilu naslednja in prejšnja (podrsaj, nožno stikalo, čakalna vrsta) na kateri koli napravi '
            'zamenjata pesem vsem. Izklopljeno: obrača le vodja. Velja za vse naprave.',
          ),
          value: o.vsi,
          onChanged: _shranjujem ? null : (v) => _shrani(vsi: v, neprijavljeni: v && o.neprijavljeni),
        ),
        if (o.vsi)
          SwitchListTile(
            key: const ValueKey('obracajo-neprijavljeni'),
            secondary: const SizedBox(width: 24),
            title: const Text('Tudi neprijavljene naprave (iPadi prek Safarija)'),
            subtitle: const Text('iPadi dobijo nastavitev, ko se znova povežejo z vodjo.'),
            value: o.neprijavljeni,
            onChanged: _shranjujem ? null : (v) => _shrani(vsi: true, neprijavljeni: v),
          ),
      ],
    );
  }
}

/// Klaviatura Tyros (administrator, skupno vsem): kanal in ali gre pred Program Change banka (CC 0).
class _Tyros extends StatefulWidget {
  const _Tyros({required this.baza, required this.api});

  final Baza baza;
  final Api api;

  @override
  State<_Tyros> createState() => _TyrosState();
}

class _TyrosState extends State<_Tyros> {
  bool _shranjujem = false;

  Future<void> _shrani({required int kanal, required bool banka}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _shranjujem = true);
    try {
      await widget.baza.shraniTyros(widget.api, kanal: kanal, banka: banka);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Shranjevanje ni uspelo: $e')));
    } finally {
      if (mounted) setState(() => _shranjujem = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.baza.tyros;
    return Column(
      children: [
        VrsticaNastavitve(
          leading: const Icon(Icons.piano_outlined),
          title: const Text('Tyros: MIDI kanal'),
          subtitle: const Text(
            'Za preset ob odprtju pesmi (polje Povezava Tyros). Pošilja le naprava, ki ima to vklopljeno '
            'v Nastavitvah MIDI.',
          ),
          trailing: DropdownButton<int>(
            key: const ValueKey('tyros-kanal'),
            value: t.kanal,
            onChanged: _shranjujem ? null : (v) => _shrani(kanal: v ?? 1, banka: t.banka),
            items: [for (var k = 1; k <= 16; k++) DropdownMenuItem(value: k, child: Text('$k'))],
          ),
        ),
        SwitchListTile(
          key: const ValueKey('tyros-banka'),
          secondary: const SizedBox(width: 24),
          title: const Text('Tyros: pred programom pošlji banko (CC 0 in CC 32)'),
          subtitle: const Text('Izklopi, če klaviatura izbere napačen preset.'),
          value: t.banka,
          onChanged: _shranjujem ? null : (v) => _shrani(kanal: t.kanal, banka: v),
        ),
      ],
    );
  }
}

/// Vrstni red gumbov desno zgoraj (seznam pesmi in pesem); ⋮ in ⌄ ostaneta skrajno desno.
class VrstniRedVrhaZaslon extends StatelessWidget {
  const VrstniRedVrhaZaslon({super.key});

  @override
  Widget build(BuildContext context) {
    final n = Nastavitve.aplikacija;
    return Scaffold(
      appBar: AppBar(title: const Text('Vrstni red gumbov zgoraj')),
      body: ListenableBuilder(
        listenable: n,
        builder: (context, _) => Column(
          children: [
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Povleci za ročaj. Zgoraj je levo, spodaj desno (tik pred ⋮ oziroma ⌄).'),
              subtitle: Text(
                'Administrator nastavi in pošlje vsem v Nastavitve → Administrator → Pošlji moje nastavitve pogleda vsem.',
              ),
            ),
            Expanded(
              child: ReorderableListView(
                key: const ValueKey('vrh-red-seznam'),
                onReorderItem: (staro, novo) {
                  final red = [...n.vrhRed];
                  red.insert(novo, red.removeAt(staro));
                  n.nastaviVrhRed(red);
                },
                children: [for (final g in n.vrhRed) ListTile(key: ValueKey('vrh-${g.name}'), title: Text(g.ime))],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
