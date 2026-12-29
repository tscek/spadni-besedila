import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../baza.dart';
import '../config.dart';
import '../filtri.dart' show sekundeTrajanja;
import '../midi/midi.dart';
import '../midi/ukazi.dart';
import '../models.dart';
import '../nastavitve.dart';
import '../odigrane.dart';
import '../prijava.dart';
import '../spil/spil.dart';
import 'oznake.dart';
import 'setliste_zaslon.dart' show novaPlaylistaIz;
import 'spil_zaslon.dart';
import 'urejanje_pesmi.dart';

/// Ime člana na tej napravi (na iPadu prek vodje tisti, ki ga je izbral).
Future<String> kdoSem(Baza baza) async {
  if (baza.imeClana.isNotEmpty) return baza.imeClana;
  final id = await clanNaSpilu();
  return baza.clani.where((c) => c.id == id).firstOrNull?.ime ?? '';
}

/// Ali sme ta naprava menjati pesem vsem (vodja, brez špila ali član, ki sme voditi).
bool smeMenjati(Spil spil, Baza baza) => spil.vloga != VlogaSpila.sledilec || baza.smeVoditi;

/// Meni ob pridržanju pesmi na seznamu: čakalna vrsta (vsi), playlista, mapa in arhiv (urejevalci).
Future<void> meniPesmi(BuildContext context, Spil spil, Baza baza, Prijava prijava, Pesem p) async {
  final sme = smeMenjati(spil, baza);
  final ureja = baza.smeUrejatiPesem(p);
  final izbira = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(p.naslov, style: Theme.of(context).textTheme.titleMedium)),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('Dodaj kot naslednjo'),
              subtitle: const Text('Na prvo mesto v čakalni vrsti'),
              onTap: () => Navigator.pop(context, 'prvo'),
            ),
            ListTile(
              leading: const Icon(Icons.queue_music),
              title: const Text('Dodaj v čakalno vrsto'),
              subtitle: const Text('Na zadnje mesto v čakalni vrsti'),
              onTap: () => Navigator.pop(context, 'vrsta'),
            ),
            if (sme && spil.vloga == VlogaSpila.sledilec)
              ListTile(
                leading: const Icon(Icons.cast),
                title: const Text('Pokaži vsem zdaj'),
                onTap: () => Navigator.pop(context, 'vsem'),
              ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('Kopiraj povezavo'),
              subtitle: const Text('Odpre pesem v spletni različici'),
              onTap: () => Navigator.pop(context, 'povezava'),
            ),
            if (p.zaVajo)
              ListTile(
                leading: const Klicaj(velikost: 22),
                title: Text(p.klicaji > 1 ? 'Odstrani klicaje (${p.klicaji})' : 'Odstrani klicaj'),
                onTap: () => Navigator.pop(context, 'klicaji'),
              ),
            if (ureja) ...[
              const Divider(),
              ListTile(
                leading: const Icon(Icons.library_add),
                title: const Text('Dodaj na playlisto'),
                onTap: () => Navigator.pop(context, 'playlista'),
              ),
              ListTile(
                leading: const Icon(Icons.drive_file_move_outline),
                title: const Text('Premakni v drugo mapo'),
                subtitle: Text(baza.mapa(p.mapa)?.ime ?? 'Brez mape'),
                onTap: () => Navigator.pop(context, 'mapa'),
              ),
              ListTile(
                leading: const Icon(Icons.file_copy_outlined),
                title: const Text('Kopiraj v mapo'),
                subtitle: const Text('Samostojna kopija z besedili, PDF-ji in skupnimi risbami'),
                onTap: () => Navigator.pop(context, 'kopija'),
              ),
              ListTile(
                leading: Icon(p.vArhivu ? Icons.unarchive_outlined : Icons.archive_outlined),
                title: Text(p.vArhivu ? 'Vrni iz arhiva' : 'Arhiviraj'),
                subtitle: Text(
                  p.vArhivu ? 'Pesem bo spet vidna v svoji mapi' : 'Pesem ni več vidna v mapah, ostane v arhivu',
                ),
                onTap: () => Navigator.pop(context, 'arhiv'),
              ),
              if (baza.mapa(p.mapa) case final m? when m.pavza != p.id)
                ListTile(
                  leading: const Icon(Icons.pause_circle_outline),
                  title: const Text('Nastavi kot pavzo mape'),
                  subtitle: Text('Izbira »Pavza« v iskalniku (${m.ime}) odpre to pesem'),
                  onTap: () => Navigator.pop(context, 'pavza'),
                ),
            ],
          ],
        ),
      ),
    ),
  );
  if (izbira == null || !context.mounted) return;
  switch (izbira) {
    case 'klicaji':
      final api = apiZaKlicaje(baza, prijava);
      for (final k in List.of(baza.klicaji[p.id] ?? const <KlicajPesmi>[])) {
        await baza.izbrisiKlicaj(api, k.id);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Klicaji odstranjeni: ${p.naslov}')));
      }
    case 'pavza':
      final m = baza.mapa(p.mapa)!;
      final messenger = ScaffoldMessenger.of(context);
      final api = apiZaUrejanje(context, prijava, baza: baza);
      if (api == null) return;
      try {
        await baza.shraniMidi(api, 'Mape', {'ID': m.id, 'Ime': m.ime, 'Vrstni red': m.vrstniRed, 'Pavza': p.id});
        messenger.showSnackBar(SnackBar(content: Text('Pavza v mapi ${m.ime}: ${p.naslov}')));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('Shranjevanje ni uspelo: $e')));
      }
    case 'vsem':
      spil.zamenjajVsem(StanjeSpila(pesem: p.id));
    case 'povezava':
      await Clipboard.setData(ClipboardData(text: Config.povezavaDoPesmi(p.id)));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Povezava kopirana: ${p.naslov}')));
      }
    case 'prvo' || 'vrsta':
      await vCakalnoVrsto(context, spil, baza, p, naPrvo: izbira == 'prvo');
    case 'playlista':
      await _naPlaylisto(context, baza, prijava, p);
    case 'mapa' || 'kopija':
      final kopija = izbira == 'kopija';
      final mapa = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(kopija ? 'Kopiraj v mapo' : 'Premakni v mapo'),
          children: [
            for (final m in baza.mape)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, m.id),
                child: Text(m.ime, style: TextStyle(fontWeight: m.id == p.mapa ? FontWeight.bold : null)),
              ),
          ],
        ),
      );
      if (mapa == null || (!kopija && mapa == p.mapa) || !context.mounted) return;
      final ime = baza.mapa(mapa)?.ime ?? mapa;
      if (!kopija) {
        await _shrani(context, baza, prijava, p, {'Mapa': mapa}, 'Premaknjeno v $ime');
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      final api = apiZaUrejanje(context, prijava, baza: baza);
      if (api == null) return;
      messenger.showSnackBar(SnackBar(content: Text('Kopiram ${p.naslov} v $ime …')));
      try {
        await baza.kopirajPesem(api, p.id, mapa);
        messenger.showSnackBar(SnackBar(content: Text('Kopija je v mapi $ime: ${p.naslov}')));
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              e.toString().contains('Neznana akcija')
                  ? 'Za kopiranje je potrebna nova različica skripte.'
                  : 'Kopiranje ni uspelo (potreben je internet): $e',
            ),
          ),
        );
      }
    case 'arhiv':
      final status = p.vArhivu ? StatusPesmi.narejen : StatusPesmi.arhiv;
      await _shrani(context, baza, prijava, p, {
        'Status': status.ime,
      }, p.vArhivu ? 'Vrnjeno iz arhiva: ${p.naslov}' : 'Arhivirano: ${p.naslov}');
  }
}

/// Povezava za klicaje in dnevnik: na iPadu prek vodje, sicer s prijavo; brez nje se počaka (null).
Api? apiZaKlicaje(Baza baza, Prijava prijava) => Config.prekoVodje
    ? baza.risbe.api
    : prijava.prijavljen
    ? Api(prijava.zeton)
    : null;

/// Shrani nekaj podatkov pesmi (naslov gre zraven, ker ga skripta zahteva).
Future<void> _shrani(BuildContext context, Baza baza, Prijava prijava, Pesem p, Zapis podatki, String sporocilo) async {
  final messenger = ScaffoldMessenger.of(context);
  final api = apiZaUrejanje(context, prijava, baza: baza);
  if (api == null) return;
  try {
    await baza.shraniPesem(api, {'ID': p.id, 'Naslov': p.naslovVBazi, ...podatki});
    messenger.showSnackBar(SnackBar(content: Text(sporocilo)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Shranjevanje ni uspelo: $e')));
  }
}

/// Doda pesem na konec izbrane playliste (playliste iz mape pesmi).
Future<void> _naPlaylisto(BuildContext context, Baza baza, Prijava prijava, Pesem p) async {
  final messenger = ScaffoldMessenger.of(context);
  final playliste = [
    for (final s in baza.setliste)
      if (baza.smeUrejatiSetlisto(s) && (s.mapa.isEmpty || s.mapa == p.mapa)) s,
  ];
  if (playliste.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('V tej mapi ni playliste, ki bi jo lahko urejal.')));
    return;
  }
  final s = await showDialog<Setlista>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Dodaj na playlisto'),
      children: [
        for (final s in playliste)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, s),
            child: Text([s.ime, if (s.datum != null) datumBesedilo(s.datum!)].join(' · ')),
          ),
      ],
    ),
  );
  if (s == null || !context.mounted) return;
  final api = apiZaUrejanje(context, prijava);
  if (api == null) return;
  final vrsta = baza.pesmiSetlist[s.id] ?? const <SetlistaPesem>[];
  try {
    await baza.shraniSetlisto(
      api,
      {'ID': s.id, 'Ime': s.ime},
      [for (final v in vrsta) (pesem: v.pesem, opomba: v.opomba), (pesem: p.id, opomba: '')],
    );
    messenger.showSnackBar(SnackBar(content: Text('${p.naslov} je na playlisti ${s.ime}')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Shranjevanje ni uspelo: $e')));
  }
}

/// Iskalnik v pesmi: pesem gre v čakalno vrsto (dotik na konec, pridržanje na prvo mesto).
Future<void> vCakalnoVrsto(BuildContext context, Spil spil, Baza baza, Pesem p, {bool naPrvo = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  // Sledilec brez povezave: vrsta je pri vodji, zato pesmi ne more dodati (ne izgubi se tiho).
  if (spil.vloga == VlogaSpila.sledilec && !spil.povezan) {
    messenger.showSnackBar(const SnackBar(content: Text('Ni povezave z vodjo, pesem ni dodana.')));
    return;
  }
  // Pesem, ki je že v vrsti, se z dotikom ne doda še enkrat (s pridržanjem pa gre na prvo mesto).
  final i = spil.naslednje.indexWhere((n) => n.pesem == p.id);
  if (i >= 0 && !naPrvo) {
    messenger.showSnackBar(SnackBar(content: Text('${p.naslov} je že v čakalni vrsti (${i + 1}. mesto).')));
    return;
  }
  spil.dodajNaslednjo(
    Naslednja(pesem: p.id, kdo: await kdoSem(baza)),
    naPrvo: naPrvo,
  );
  messenger.showSnackBar(SnackBar(content: Text('${naPrvo ? 'Naslednja' : 'V čakalni vrsti'}: ${p.naslov}')));
}

String _opis(Naslednja n) => [if (n.naKonec) 'na konec setliste', if (n.kdo.isNotEmpty) n.kdo].join(' · ');

/// Napis pesmi v čakalni vrsti s podatki, izbranimi v nastavitvah.
String napisVrste(Pesem p) => [
  for (final polje in Nastavitve.aplikacija.poljaVrste)
    if (polje.vrednost(p) case final v when v.isNotEmpty) v,
].join(' · ');

/// Harmonikaš mora za [naslednja] zamenjati harmoniko (obe pesmi imata harmoniko vpisano).
bool menjaHarmoniko(Pesem? trenutna, Pesem? naslednja) =>
    trenutna != null &&
    naslednja != null &&
    trenutna.harmonika.isNotEmpty &&
    naslednja.harmonika.isNotEmpty &&
    trenutna.harmonika != naslednja.harmonika;

/// Vrstica nad spodnjim robom: kaj je naslednje na seznamčku; dotik odpre celoten seznamček.
/// Če je v napisu harmonika in jo je treba za naslednjo pesem zamenjati, napis utripa v barvi harmonike.
Widget? vrsticaNaslednjih(
  BuildContext context,
  Spil? spil,
  Baza baza,
  void Function(Pesem) odpri, {
  Pesem? trenutna,
  Prijava? prijava,
}) {
  if (spil == null || spil.naslednje.isEmpty) return null;
  final prva = spil.prvaNaslednja() ?? spil.naslednje.first;
  final p = baza.pesem(prva.pesem);
  final tema = Theme.of(context);
  final ostalih = spil.naslednje.length - 1;
  final zdaj = trenutna ?? baza.pesem(spil.prikazano?.pesem ?? spil.stanje?.pesem ?? '');
  final utripa = Nastavitve.aplikacija.poljaVrste.contains(PoljePesmi.harmonika) && menjaHarmoniko(zdaj, p);
  final napis = Text(
    '${p == null ? prva.pesem : napisVrste(p)}${ostalih > 0 ? '  (+$ostalih)' : ''}',
    overflow: TextOverflow.ellipsis,
  );
  final vsebina = InkWell(
    onTap: () => pokaziNaslednje(context, spil, baza, odpri, prijava: prijava),
    child: SizedBox(
      height: 40,
      child: Row(
        children: [
          const SizedBox(width: 12),
          if (p != null) OznakePesmi(pesem: p),
          Icon(utripa ? Icons.swap_horiz : Icons.queue_music, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: utripa
                ? DefaultTextStyle.merge(
                    style: const TextStyle(fontWeight: FontWeight.bold),
                    child: napis,
                  )
                : napis,
          ),
          const Icon(Icons.expand_less),
          const SizedBox(width: 8),
        ],
      ),
    ),
  );
  // Menjava harmonike: utripa celo ozadje vrstice v barvi harmonike, da se opazi tudi od daleč.
  if (utripa) {
    return UtripajocaVrstica(
      key: const ValueKey('utripa-menjava'),
      osnovna: tema.colorScheme.secondaryContainer,
      barva: barvaHarmonike(baza, p!.harmonika) ?? Colors.orange,
      child: vsebina,
    );
  }
  return Material(color: tema.colorScheme.secondaryContainer, child: vsebina);
}

/// Vrstica, katere ozadje utripa med [osnovna] in [barva]; besedilo in ikone ostanejo berljivi.
class UtripajocaVrstica extends StatefulWidget {
  const UtripajocaVrstica({super.key, required this.osnovna, required this.barva, required this.child});

  final Color osnovna;
  final Color barva;
  final Widget child;

  @override
  State<UtripajocaVrstica> createState() => _UtripajocaVrsticaState();
}

class _UtripajocaVrsticaState extends State<UtripajocaVrstica> with SingleTickerProviderStateMixin {
  late final _animacija = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _animacija.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animacija,
    builder: (context, child) {
      final ozadje = Color.lerp(widget.osnovna, widget.barva, Curves.easeInOut.transform(_animacija.value))!;
      final crke = ThemeData.estimateBrightnessForColor(ozadje) == Brightness.dark ? Colors.white : Colors.black;
      return Material(
        color: ozadje,
        child: IconTheme.merge(
          data: IconThemeData(color: crke),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: crke),
            child: child!,
          ),
        ),
      );
    },
    child: widget.child,
  );
}

/// Skupno trajanje pesmi (iz stolpca Trajanje) in predvidena ura konca, npr. »5 pesmi · 18 min · konec ok. 22:40«.
String napisTrajanja(Baza baza, List<String> pesmi, {DateTime? zdaj}) {
  var sekund = 0;
  var brez = 0;
  for (final id in pesmi) {
    final t = sekundeTrajanja(besedilo(baza.pesem(id)?.vrstica['Trajanje']));
    if (t == null || t <= 0) {
      brez++;
    } else {
      sekund += t;
    }
  }
  final minut = (sekund / 60).round();
  final konec = (zdaj ?? DateTime.now()).add(Duration(seconds: sekund));
  return [
    '${pesmi.length} pesmi',
    if (sekund > 0) minut >= 60 ? '${minut ~/ 60} h ${minut % 60} min' : '$minut min',
    if (sekund > 0) 'konec ok. ${konec.hour}:${konec.minute.toString().padLeft(2, '0')}',
    if (brez > 0 && sekund > 0) 'brez trajanja: $brez',
  ].join(' · ');
}

/// Seznamček naslednjih pesmi (skupen vsem): dotik odpre pesem, X jo odstrani, vlečenje za ročico premakne,
/// pridržan koš izprazni vrsto (z Razveljavi).
Future<void> pokaziNaslednje(
  BuildContext context,
  Spil spil,
  Baza baza,
  void Function(Pesem) odpri, {
  Prijava? prijava,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final glavni = context;
  // Nožno stikalo, MIDI ali tipkovnica: gor in dol izbirata pesem v vrsti, potrdi jo odpre.
  int? izbrana;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, nastavi) => NaMidi(
        dejanje: (d) {
          final vrsta = spil.naslednje;
          switch (d) {
            case DejanjeMidi.gor || DejanjeMidi.prejsnja:
              if (vrsta.isNotEmpty) nastavi(() => izbrana = ((izbrana ?? 0) - 1).clamp(0, vrsta.length - 1));
            case DejanjeMidi.dol || DejanjeMidi.naslednja:
              if (vrsta.isNotEmpty) {
                nastavi(() => izbrana = izbrana == null ? 0 : (izbrana! + 1).clamp(0, vrsta.length - 1));
              }
            case DejanjeMidi.potrdi || DejanjeMidi.izbrana:
              final i = izbrana ?? 0;
              final p = i < vrsta.length ? baza.pesem(vrsta[i].pesem) : null;
              Navigator.pop(context);
              if (p != null) {
                spil.preskociDo(p.id);
                odpri(p);
              }
            case DejanjeMidi.cakalnaVrsta || DejanjeMidi.iskalnik:
              Navigator.pop(context);
            default:
              return false;
          }
          return true;
        },
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
            child: ListenableBuilder(
              listenable: Listenable.merge([spil, baza, Nastavitve.aplikacija, Odigrane.aplikacija]),
              builder: (context, _) {
                final vrsta = spil.naslednje;
                final ureja = !Config.samoKlicaji;
                void pocisti() {
                  final stara = spil.naslednje;
                  spil.pocistiNaslednje();
                  // Seznamček se zapre, da je Razveljavi vidno (snackbar je pod oknom).
                  Navigator.pop(context);
                  messenger.showSnackBar(
                    SnackBar(
                      persist: false,
                      duration: const Duration(seconds: 10),
                      content: const Text('Čakalna vrsta je počiščena.'),
                      action: SnackBarAction(label: 'Razveljavi', onPressed: () => spil.obnoviVrsto(stara)),
                    ),
                  );
                }

                return ReorderableListView(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  onReorderItem: (od, na) {
                    if (od != na) spil.premakniNaslednjo(od, na);
                  },
                  header: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        title: const Text('Čakalna vrsta'),
                        subtitle: vrsta.isEmpty
                            ? null
                            : Text(
                                napisTrajanja(baza, [for (final n in vrsta) n.pesem]),
                                key: const ValueKey('trajanje-vrste'),
                              ),
                        trailing: vrsta.isEmpty || !ureja
                            ? null
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (prijava != null && baza.smeUrejati)
                                    IconButton(
                                      key: const ValueKey('vrsta-v-playlisto'),
                                      tooltip: 'Shrani kot playlisto',
                                      icon: const Icon(Icons.save_outlined),
                                      onPressed: () {
                                        final d = DateTime.now();
                                        Navigator.pop(context);
                                        novaPlaylistaIz(
                                          glavni,
                                          baza: baza,
                                          prijava: prijava,
                                          spil: spil,
                                          pesmi: [for (final n in vrsta) n.pesem],
                                          ime: 'Čakalna vrsta ${d.day}. ${d.month}. ${d.year}',
                                        );
                                      },
                                    ),
                                  const SizedBox(width: 8),
                                  PridrziGumb(
                                    key: const ValueKey('pocisti-vrsto'),
                                    tooltip: 'Počisti čakalno vrsto',
                                    onPotrjeno: pocisti,
                                  ),
                                ],
                              ),
                      ),
                      if (vrsta.isEmpty) const ListTile(title: Text('Čakalna vrsta je prazna.')),
                    ],
                  ),
                  children: [
                    for (var i = 0; i < vrsta.length; i++)
                      Builder(
                        key: ValueKey('vrsta-${vrsta[i].pesem}'),
                        builder: (context) {
                          final p = baza.pesem(vrsta[i].pesem);
                          final odigrana = Odigrane.aplikacija.je(vrsta[i].pesem);
                          // Isti podatki kot na seznamu pesmi; nad njimi, kdo jo je dodal.
                          final d = p == null ? null : podatkiVrsticePesmi(context, baza, p, pred: _opis(vrsta[i]));
                          return ListTile(
                            selected: i == izbrana,
                            leading: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (ureja)
                                  ReorderableDragStartListener(
                                    index: i,
                                    child: const Padding(
                                      padding: EdgeInsets.only(right: 4),
                                      child: Icon(Icons.drag_indicator),
                                    ),
                                  ),
                                SizedBox(width: 28, child: Text('${i + 1}.', textAlign: TextAlign.right)),
                              ],
                            ),
                            title: Row(
                              children: [
                                if (odigrana)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Tooltip(
                                      message: 'Na tem špilu že odigrana',
                                      child: Icon(
                                        Icons.check_circle,
                                        key: ValueKey('odigrana-${vrsta[i].pesem}'),
                                        size: 18,
                                        color: Theme.of(context).colorScheme.tertiary,
                                      ),
                                    ),
                                  ),
                                Flexible(child: p == null ? Text(vrsta[i].pesem) : NaslovZOznakami(pesem: p)),
                              ],
                            ),
                            subtitle: d?.podnaslov,
                            onTap: p == null
                                ? null
                                : () {
                                    Navigator.pop(context);
                                    spil.preskociDo(p.id);
                                    odpri(p);
                                  },
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ?d?.zadaj,
                                if (ureja)
                                  IconButton(
                                    tooltip: 'Odstrani',
                                    icon: const Icon(Icons.close),
                                    onPressed: () => spil.odstraniNaslednjo(i),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

/// Gumb, ki ga je treba pridržati ([trajanje]); med držanjem se od leve napolni z rdečo.
/// Ob prezgodnjem spustu se praznjenje vrne nazaj in nič se ne zgodi.
class PridrziGumb extends StatefulWidget {
  const PridrziGumb({
    super.key,
    required this.onPotrjeno,
    this.tooltip,
    this.ikona = Icons.delete_sweep_outlined,
    this.trajanje = const Duration(milliseconds: 1500),
  });

  final VoidCallback onPotrjeno;
  final String? tooltip;
  final IconData ikona;
  final Duration trajanje;

  @override
  State<PridrziGumb> createState() => _PridrziGumbState();
}

class _PridrziGumbState extends State<PridrziGumb> with SingleTickerProviderStateMixin {
  late final AnimationController _polnjenje = AnimationController(vsync: this, duration: widget.trajanje)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        HapticFeedback.mediumImpact();
        widget.onPotrjeno();
        _polnjenje.value = 0;
      }
    });

  @override
  void dispose() {
    _polnjenje.dispose();
    super.dispose();
  }

  void _spusti() {
    if (_polnjenje.isAnimating) _polnjenje.animateBack(0, duration: const Duration(milliseconds: 200));
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context).colorScheme;
    final gumb = Listener(
      onPointerDown: (_) => _polnjenje.forward(),
      onPointerUp: (_) => _spusti(),
      onPointerCancel: (_) => _spusti(),
      child: AnimatedBuilder(
        animation: _polnjenje,
        builder: (context, _) => ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: CustomPaint(
            painter: _Polnilo(delez: _polnjenje.value, barva: tema.error.withValues(alpha: 0.85)),
            child: Container(
              width: 56,
              height: 40,
              decoration: BoxDecoration(
                border: Border.all(color: tema.error),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(widget.ikona, color: _polnjenje.value > 0.5 ? tema.onError : tema.error),
            ),
          ),
        ),
      ),
    );
    return widget.tooltip == null ? gumb : Tooltip(message: widget.tooltip!, child: gumb);
  }
}

class _Polnilo extends CustomPainter {
  _Polnilo({required this.delez, required this.barva});

  final double delez;
  final Color barva;

  @override
  void paint(Canvas canvas, Size size) {
    if (delez <= 0) return;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width * delez, size.height), Paint()..color = barva);
  }

  @override
  bool shouldRepaint(_Polnilo old) => old.delez != delez || old.barva != barva;
}
