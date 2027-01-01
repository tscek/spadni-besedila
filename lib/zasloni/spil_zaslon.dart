import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../baza.dart';
import '../config.dart';
import '../models.dart';
import '../nastavitve.dart';
import '../prijava.dart';
import '../spil/spil.dart';
import 'nadzorna_plosca.dart';
import 'naslednje.dart';
import 'pesem_zaslon.dart';
import 'preizkus_zaslon.dart';
import 'urejanje_pesmi.dart';
import 'tehnik_zaslon.dart';
import 'pika_spila.dart';

/// Kaj naprava naredi ob zagonu aplikacije.
enum PrivzetaVloga { auto, sama, vodja, sledilec }

const _kljucVloge = 'vloga_naprave';
const _kljucVodje = 'zadnji_vodja';
const _kljucVodij = 'zadnji_vodje';

Future<PrivzetaVloga> privzetaVloga() async {
  final v = (await SharedPreferences.getInstance()).getString(_kljucVloge);
  return PrivzetaVloga.values.where((x) => x.name == v).firstOrNull ?? PrivzetaVloga.auto;
}

/// Ob zagonu: vodja začne voditi, sledilec poišče vodjo in se poveže.
/// Spletna različica (npr. iPad v Safariju) vodje na WiFi-ju ne more iskati, prek interneta pa ga najde.
Future<void> zacniPrivzetoVlogo(Spil spil, Baza baza) async {
  // Glavno stikalo izklopljeno: naprava ostane sama.
  try {
    spil.izklopljen = (await SharedPreferences.getInstance()).getBool(Spil.kljucIzklopa) ?? false;
  } catch (_) {}
  if (spil.izklopljen) {
    spil.ponujaj = false;
    return;
  }
  if (kIsWeb) {
    if (!Config.prekoVodje) spil.isciVodjoVOzadju();
    return;
  }
  final prefs = await SharedPreferences.getInstance();
  switch (await privzetaVloga()) {
    case PrivzetaVloga.vodja when baza.smeVoditi && spil.lahkoVodi:
      await spil.zacniVoditi(baza);
    case PrivzetaVloga.sledilec:
      spil.samodejnoSledi(zadnji: naslovWebSocket(prefs.getString(_kljucVodje) ?? ''));
    case PrivzetaVloga.auto when !Config.prekoVodje:
      spil.isciVodjoVOzadju();
    default:
  }
}

/// Tap na gumb Špil: izklopi špil (naprava je sama) ali ga vklopi v izbrani vlogi.
Future<void> preklopiSpil(Spil spil, Baza baza, {Api? api}) async {
  if (!spil.izklopljen) {
    final vodja = spil.vloga == VlogaSpila.vodja;
    if (vodja) PesemZaslon.zabeleziOdprte();
    await spil.nastaviIzklopljen(true);
    // Konec špila: odigrane pesmi gredo v AppSheet (Nastopi → Playlist).
    if (vodja && api != null) unawaited(baza.koncajSpil(api));
    return;
  }
  await spil.nastaviIzklopljen(false);
  // iPad prek vodje: spet sledi vodji, s katerega je stran.
  if (Config.prekoVodje) return spil.sledi(Uri.parse('ws://${Uri.base.host}:${Uri.base.port}/ws'));
  await zacniPrivzetoVlogo(spil, baza);
}

/// Ob povezavi ima vodja drugačno čakalno vrsto kot ta naprava: kateri naj velja.
Future<void> vprasajZaVrsto(
  BuildContext context,
  Spil spil, {
  required List<Naslednja> moja,
  required List<Naslednja> vodjeva,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final izbira = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Vodja ima drugačno čakalno vrsto'),
      content: Text('Pri vodji: ${vodjeva.length} pesmi. Tvoja: ${moja.length} pesmi.'),
      actions: [
        TextButton(
          key: const ValueKey('vrsta-dodaj-moje'),
          onPressed: () => Navigator.pop(c, 'dodaj'),
          child: const Text('Dodaj moje na konec'),
        ),
        TextButton(
          key: const ValueKey('vrsta-zamenjaj'),
          onPressed: () => Navigator.pop(c, 'zamenjaj'),
          child: const Text('Zamenjaj z mojo'),
        ),
        FilledButton(
          key: const ValueKey('vrsta-obdrzi'),
          onPressed: () => Navigator.pop(c, 'obdrzi'),
          child: const Text('Obdrži vodjevo'),
        ),
      ],
    ),
  );
  switch (izbira) {
    case 'zamenjaj':
      spil.obnoviVrsto(moja);
      messenger?.showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 10),
          content: const Text('Čakalna vrsta je zdaj tvoja (pri vseh).'),
          action: SnackBarAction(label: 'Razveljavi', onPressed: () => spil.obnoviVrsto(vodjeva)),
        ),
      );
    case 'dodaj':
      final ze = {for (final n in vodjeva) n.pesem};
      for (final n in moja) {
        if (!ze.contains(n.pesem)) spil.dodajNaslednjo(n);
      }
  }
}

const _kljucClana = 'jaz_clan';

/// iPad prek vodje: kateri član je na tej napravi (shranjeno v brskalniku za naslov vodje).
Future<String?> clanNaSpilu() async => (await SharedPreferences.getInstance()).getString(_kljucClana);

/// Klici na vodjo v imenu člana (brez Google prijave).
Api apiNaSpilu(String? clan) => Api(() async => '', clan: clan);

/// iPad prek vodje: vpraša, kdo je, in od vodje prenese njegove risbe.
Future<void> izberiClana(BuildContext context, Baza baza) async {
  final clani = baza.clani;
  if (clani.isEmpty) return;
  final id = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Kdo igra na tem iPadu?'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Tako vidiš svoje opombe in risbe.'),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final c in clani)
                    GumbClana(ime: c.ime, slika: baza.slikeClanov[c.id], onPressed: () => Navigator.pop(context, c.id)),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (id == null) return;
  await (await SharedPreferences.getInstance()).setString(_kljucClana, id);
  final api = apiNaSpilu(id);
  baza.risbe.api = api;
  try {
    await baza.risbe.sinhroniziraj(api);
  } catch (_) {
    // vodja ni dosegljiv: risbe se prenesejo ob naslednjem odprtju
  }
}

/// Ob prvem odprtju prek vodje (ko so člani znani) vpraša, kdo je na iPadu.
class ZahtevajClana extends StatefulWidget {
  const ZahtevajClana({super.key, required this.baza, required this.child});

  final Baza baza;
  final Widget child;

  @override
  State<ZahtevajClana> createState() => _ZahtevajClanaState();
}

class _ZahtevajClanaState extends State<ZahtevajClana> {
  bool _vprasano = false;

  @override
  void initState() {
    super.initState();
    widget.baza.addListener(_preveri);
    WidgetsBinding.instance.addPostFrameCallback((_) => _preveri());
  }

  @override
  void dispose() {
    widget.baza.removeListener(_preveri);
    super.dispose();
  }

  Future<void> _preveri() async {
    if (_vprasano || widget.baza.clani.isEmpty) return;
    _vprasano = true;
    if (await clanNaSpilu() != null || !mounted) return;
    await izberiClana(context, widget.baza);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Gumb v zgornji vrstici vseh zaslonov: pokaže stanje špila in odpre nastavitve povezave.
class SpilGumb extends StatelessWidget {
  const SpilGumb({super.key, required this.spil, required this.baza, required this.prijava});

  final Spil spil;
  final Baza baza;
  final Prijava prijava;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: spil,
      builder: (context, _) {
        // Samo ikona: vodja s številom sledilcev (zeleno WiFi, modro internet), povezan sledilec zelen
        // (WiFi) ali moder (internet), brez povezave rdeč, padla povezava utripa rdeče, dokler se ne obnovi.
        const zelena = Color(0xFF43A047);
        const modra = Color(0xFF1E88E5);
        final rdeca = Theme.of(context).colorScheme.error;
        final internet = spil.sledilcevPrekInterneta;
        final wifi = spil.sledilcev - internet;
        final (ikona, barva, opis) = switch (spil.vloga) {
          VlogaSpila.vodja => (
            Icons.cast_connected,
            zelena,
            'Vodim, sledi ${spil.sledilcev}${internet > 0 ? ' (WiFi $wifi, internet $internet)' : ''}',
          ),
          VlogaSpila.sledilec when spil.povezan && spil.prekInterneta => (
            Icons.cast_connected,
            modra,
            'Povezan z vodjo prek interneta',
          ),
          VlogaSpila.sledilec when spil.povezan => (Icons.cast_connected, zelena, 'Povezan z vodjo prek WiFi-ja'),
          VlogaSpila.sledilec when spil.prekinjeno => (Icons.cast, rdeca, 'Povezava z vodjo je padla'),
          VlogaSpila.sledilec => (Icons.cast, rdeca, 'Iščem vodjo'),
          VlogaSpila.nic when spil.izklopljen => (
            Icons.wifi_tethering_off,
            Theme.of(context).colorScheme.outline,
            'Špil izklopljen: tap vklopi',
          ),
          VlogaSpila.nic => (Icons.cast, Theme.of(context).colorScheme.onSurfaceVariant, 'Špil'),
        };
        Widget ikonaGumba = Icon(ikona, color: barva);
        if (spil.vloga == VlogaSpila.vodja) {
          // Dve številki: zelena za WiFi, modra za internet (modra le, ko je kdo prek interneta).
          ikonaGumba = Badge(
            key: const ValueKey('sledilci-wifi'),
            label: Text('$wifi'),
            backgroundColor: zelena,
            child: internet == 0
                ? ikonaGumba
                : Badge(
                    key: const ValueKey('sledilci-internet'),
                    label: Text('$internet'),
                    backgroundColor: modra,
                    alignment: AlignmentDirectional.bottomEnd,
                    child: ikonaGumba,
                  ),
          );
        }
        if (spil.vloga == VlogaSpila.sledilec && spil.prekinjeno) ikonaGumba = _Utripa(child: ikonaGumba);
        // Tap: glavno stikalo (vklop/izklop špila), pridržanje: meni.
        return SledenjeVidnosti(
          child: Tooltip(
            message: opis,
            triggerMode: TooltipTriggerMode.manual,
            child: InkResponse(
              key: const ValueKey('gumb-spil'),
              radius: 22,
              onTap: () => preklopiSpil(spil, baza, api: apiZaKlicaje(baza, prijava)),
              onLongPress: () => _meni(context),
              onSecondaryTap: () => _meni(context),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Semantics(button: true, label: opis, child: ikonaGumba),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _odpriVodjo(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return;
    // Zadnji naslovi: na napravi in pri članu v bazi (Safari na iPadu po tednu dni pobriše shrambo strani).
    final zadnji = [
      ...?prefs.getStringList(_kljucVodij),
      ?prefs.getString(_kljucVodje),
      ...(baza.mojeNastavitve[_kljucVodje] ?? '').split(',').where((x) => x.trim().isNotEmpty),
    ].map((x) => x.trim()).toSet().toList();
    final c = TextEditingController(text: zadnji.firstOrNull ?? '');
    final vnos = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sledi vodji'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Ta stran se z vodjo ne more povezati. Odpri naslov, ki ga vodja vidi pod '
              'Špil → Pokaži kodo za iPade (ali skeniraj kodo). Biti moraš na istem WiFi-ju.\n\n'
              'Prek interneta se ta stran z vodjo poveže sama, ko je član prijavljen in vodja vodi.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Naslov vodje', hintText: '192.168.1.5'),
              onSubmitted: (s) => Navigator.pop(context, s),
            ),
            if (zadnji.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final z in zadnji.take(3))
                    ActionChip(
                      key: ValueKey('zadnji-vodja-$z'),
                      avatar: const Icon(Icons.history, size: 16),
                      label: Text(z),
                      onPressed: () => Navigator.pop(context, z),
                    ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
          TextButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Odpri')),
        ],
      ),
    );
    c.dispose();
    final ws = naslovWebSocket(vnos ?? '');
    if (ws == null) return;
    final nov = vnos!.trim();
    final seznam = [nov, ...zadnji.where((x) => x != nov)].take(3).toList();
    await prefs.setString(_kljucVodje, nov);
    await prefs.setStringList(_kljucVodij, seznam);
    await baza.shraniMojoNastavitev(apiZaKlicaje(baza, prijava), _kljucVodje, seznam.join(','));
    await launchUrl(Uri.parse('http://${ws.host}:${ws.port}/'), webOnlyWindowName: '_self');
  }

  Future<void> _meni(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (meni) => ListenableBuilder(
      listenable: spil,
      builder: (meni, _) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: _moznosti(meni, context)),
        ),
      ),
    ),
  );

  /// [meni] je odprt spodnji meni, [zaslon] pa zaslon pod njim (za dialoge, ko se meni zapre).
  List<Widget> _moznosti(BuildContext meni, BuildContext zaslon) {
    void zapri() => Navigator.pop(meni);
    final lahkoVodi = baza.smeVoditi && spil.lahkoVodi;
    return [
      ListTile(
        leading: const Icon(Icons.info_outline),
        title: Text(switch (spil.vloga) {
          VlogaSpila.vodja => 'Ta naprava vodi špil (sledi ${spil.sledilcev})',
          VlogaSpila.sledilec when spil.povezan => 'Povezan z vodjo ${spil.naslovVodje ?? ''}',
          VlogaSpila.sledilec =>
            spil.naslovVodje == null ? 'Iščem vodjo na WiFi-ju …' : 'Povezujem se z vodjo ${spil.naslovVodje} …',
          VlogaSpila.nic => 'Ni povezave z drugimi napravami',
        }),
        subtitle: spil.napaka == null ? null : Text(spil.napaka!),
      ),
      // Namesto besedila: velik naslov, stanje špila in statistika večera (vsak član na svoji napravi).
      ListTile(
        key: const ValueKey('nadzorna-plosca'),
        leading: const Icon(Icons.dashboard_outlined),
        title: const Text('Nadzorna plošča'),
        subtitle: const Text('Brez besedila: naslov, runda, snemanje in statistika špila'),
        onTap: () {
          zapri();
          NadzornaPlosca.odpri(Navigator.of(zaslon), spil: spil, baza: baza);
        },
      ),
      ListTile(
        key: const ValueKey('preizkus'),
        leading: const Icon(Icons.fact_check_outlined),
        title: const Text('Preizkus pred špilom'),
        subtitle: Text(
          spil.vloga == VlogaSpila.vodja
              ? 'PDF-ji, risbe, MIDI in povezava vseh naprav'
              : 'PDF-ji, risbe, MIDI in povezava te naprave',
        ),
        onTap: () {
          zapri();
          Navigator.of(zaslon).push(
            MaterialPageRoute<void>(
              builder: (_) => PreizkusZaslon(baza: baza, spil: spil),
            ),
          );
        },
      ),
      if (spil.lahkoPomikaVsem && !Config.prekoVodje)
        SwitchListTile(
          key: const ValueKey('pomikam-vsem'),
          secondary: const Icon(Icons.swap_vert),
          title: const Text('Pomikam besedilo vsem'),
          subtitle: const Text('Kdor ima odprto isto pesem, vidi isti del besedila ali PDF-ja'),
          value: spil.pomikamVsem,
          onChanged: spil.nastaviPomikamVsem,
        ),
      // Vodja takoj vidi, katere naprave so povezane.
      // Zelena pika: povezana (vodja jo preverja z utripom); rdeča: bila je povezana in je izpadla.
      if (spil.vloga == VlogaSpila.vodja) ...[
        for (final (i, kdo) in spil.povezani.indexed)
          ListTile(key: ValueKey('povezan-$i'), dense: true, leading: const _Pika(povezana: true), title: Text(kdo)),
        for (final kdo in spil.odpadli)
          ListTile(
            dense: true,
            leading: const _Pika(povezana: false),
            title: Text(kdo),
            subtitle: const Text('Ni več povezan'),
          ),
      ],
      if (Config.prekoVodje)
        FutureBuilder(
          future: clanNaSpilu(),
          builder: (context, s) {
            final ime = baza.clani.where((c) => c.id == s.data).firstOrNull?.ime;
            return ListTile(
              leading: const Icon(Icons.person),
              title: Text(ime == null ? 'Izberi, kdo si' : 'Na tem iPadu: $ime'),
              subtitle: const Text('Za tvoje opombe in risbe'),
              onTap: () {
                zapri();
                izberiClana(zaslon, baza);
              },
            );
          },
        )
      else ...[
        if (spil.vloga == VlogaSpila.vodja) ...[
          ListTile(
            leading: const Icon(Icons.qr_code),
            title: const Text('Pokaži kodo za iPade'),
            onTap: () {
              zapri();
              pokaziNaslovVodje(zaslon, spil);
            },
          ),
          ListTile(
            leading: const Icon(Icons.stop),
            title: const Text('Končaj vodenje'),
            onTap: () {
              spil.ustavi();
              zapri();
            },
          ),
        ],
        if (spil.vloga == VlogaSpila.sledilec) ...[
          // Več vodij na istem WiFi-ju: izbereš, komu slediš.
          if (spil.najdeniVodje.length > 1)
            for (final MapEntry(key: ws, value: ime) in spil.najdeniVodje.entries)
              ListTile(
                leading: Icon(ws == spil.vodja ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                title: Text(ime.isEmpty ? 'Vodja' : 'Vodi $ime'),
                subtitle: Text('${ws.host}:${ws.port}'),
                onTap: () async {
                  zapri();
                  spil.sledi(ws);
                  (await SharedPreferences.getInstance()).setString(_kljucVodje, '${ws.host}:${ws.port}');
                },
              ),
          if (spil.stanje != null)
            ListTile(
              leading: const Icon(Icons.music_note),
              title: const Text('Pokaži pesem vodje'),
              onTap: () {
                zapri();
                pokaziSledenje(Navigator.of(zaslon), spil: spil, baza: baza, prijava: prijava);
              },
            ),
          ListTile(
            leading: const Icon(Icons.stop),
            title: const Text('Nehaj slediti'),
            onTap: () {
              spil.ustavi();
              zapri();
            },
          ),
        ],
        if (spil.vloga == VlogaSpila.nic) ...[
          ListTile(
            key: const ValueKey('glavno-stikalo'),
            leading: Icon(spil.izklopljen ? Icons.wifi_tethering : Icons.wifi_tethering_off),
            title: Text(spil.izklopljen ? 'Vklopi špil' : 'Izklopi špil'),
            subtitle: const Text('Isto naredi tap na gumb Špil'),
            onTap: () {
              zapri();
              preklopiSpil(spil, baza, api: apiZaKlicaje(baza, prijava));
            },
          ),
          // Vodje, ki jih naprava vidi (tudi prek interneta): ročna povezava, npr. po Nehaj slediti.
          for (final MapEntry(key: ws, value: ime) in spil.vidniVodje.entries)
            ListTile(
              key: ValueKey('povezi-$ws'),
              leading: Icon(ws.scheme == 'oblak' ? Icons.cloud_outlined : Icons.wifi),
              title: Text('Poveži z vodjo${ime.isEmpty ? '' : ' $ime'}'),
              onTap: () {
                zapri();
                spil.poveziZ(ws);
              },
            ),
          if (kIsWeb)
            ListTile(
              leading: const Icon(Icons.wifi),
              title: const Text('Odpri naslov vodje na WiFi-ju'),
              subtitle: const Text('Brez interneta: stran vodje na istem WiFi-ju'),
              onTap: () {
                zapri();
                _odpriVodjo(zaslon);
              },
            ),
          if (lahkoVodi)
            ListTile(
              leading: const Icon(Icons.cast),
              title: const Text('Vodi špil'),
              onTap: () async {
                zapri();
                await spil.zacniVoditi(baza);
              },
            ),
          ListTile(
            leading: const Icon(Icons.cast_connected),
            title: const Text('Sledi vodji'),
            subtitle: Text(kIsWeb ? 'Vodjo poišče sam prek interneta' : 'Vodjo poišče sam (WiFi ali internet)'),
            onTap: () async {
              zapri();
              final prefs = await SharedPreferences.getInstance();
              if (spil.izklopljen) await spil.nastaviIzklopljen(false);
              spil.samodejnoSledi(zadnji: kIsWeb ? null : naslovWebSocket(prefs.getString(_kljucVodje) ?? ''));
            },
          ),
        ],
        if (spil.vloga != VlogaSpila.vodja)
          ListTile(
            leading: const Icon(Icons.edit),
            title: const Text('Poveži z vpisanim naslovom'),
            onTap: () {
              zapri();
              zacniSlediti(zaslon, spil: spil, baza: baza, prijava: prijava);
            },
          ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: _IzbiraPrivzete(spil: spil, baza: baza, lahkoVodi: lahkoVodi),
        ),
      ],
    ];
  }
}

/// Utripanje (opozorilo, da je povezava padla).
class _Utripa extends StatefulWidget {
  const _Utripa({required this.child});

  final Widget child;

  @override
  State<_Utripa> createState() => _UtripaState();
}

class _UtripaState extends State<_Utripa> with SingleTickerProviderStateMixin {
  late final _animacija = AnimationController(vsync: this, duration: const Duration(milliseconds: 500))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _animacija.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: Tween(begin: 1.0, end: 0.15).animate(_animacija), child: widget.child);
}

/// Nastavitev, ali je ta naprava ob zagonu vodja, sledilec ali sama zase.
class _IzbiraPrivzete extends StatefulWidget {
  const _IzbiraPrivzete({required this.spil, required this.baza, required this.lahkoVodi});

  final Spil spil;
  final Baza baza;
  final bool lahkoVodi;

  @override
  State<_IzbiraPrivzete> createState() => _IzbiraPrivzeteState();
}

class _IzbiraPrivzeteState extends State<_IzbiraPrivzete> {
  PrivzetaVloga? _vloga;

  @override
  void initState() {
    super.initState();
    privzetaVloga().then((v) {
      if (mounted) setState(() => _vloga = v);
    });
  }

  Future<void> _izberi(PrivzetaVloga v) async {
    setState(() => _vloga = v);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kljucVloge, v.name);
    // Izbira velja takoj, ne šele ob naslednjem zagonu.
    final spil = widget.spil;
    // Izbira vloge vklopi tudi glavno stikalo.
    if (spil.izklopljen) await spil.nastaviIzklopljen(false);
    spil.ponujaj = false;
    if (v == PrivzetaVloga.auto && !Config.prekoVodje) spil.isciVodjoVOzadju();
    if (v == PrivzetaVloga.vodja && spil.vloga != VlogaSpila.vodja) await spil.zacniVoditi(widget.baza);
    if (v == PrivzetaVloga.sledilec && spil.vloga != VlogaSpila.sledilec) {
      if (spil.vloga == VlogaSpila.vodja) await spil.ustavi();
      spil.samodejnoSledi(zadnji: naslovWebSocket(prefs.getString(_kljucVodje) ?? ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _vloga;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ob zagonu aplikacije je ta naprava', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        if (v != null)
          SegmentedButton<PrivzetaVloga>(
            selected: {v},
            onSelectionChanged: (x) => _izberi(x.first),
            segments: [
              const ButtonSegment(value: PrivzetaVloga.auto, label: Text('Auto')),
              const ButtonSegment(value: PrivzetaVloga.sama, label: Text('Sama')),
              ButtonSegment(value: PrivzetaVloga.vodja, label: const Text('Vodja'), enabled: widget.lahkoVodi),
              const ButtonSegment(value: PrivzetaVloga.sledilec, label: Text('Sledilec')),
            ],
          ),
      ],
    );
  }
}

/// Pokaže zaslon sledenja (če še ni odprt) nad seznamom pesmi.
void pokaziSledenje(NavigatorState navigator, {required Spil spil, required Baza baza, required Prijava prijava}) {
  // Na nadzorni plošči in v pogledu tonskega tehnika se besedilo ne odpre samo.
  if (NadzornaPlosca.odprtih.value > 0 || TehnikZaslon.odprtih > 0) return;
  var odprt = false;
  navigator.popUntil((r) {
    odprt = r.settings.name == SledilecZaslon.ime;
    return true;
  });
  if (odprt) return;
  navigator.popUntil((r) => r.isFirst);
  navigator.push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: SledilecZaslon.ime),
      builder: (_) => SledilecZaslon(spil: spil, baza: baza, prijava: prijava),
    ),
  );
}

/// Povezan sledilec s pravico obračanja: pesem, ki jo odpre (s seznama, setliste, podrsajem …), pokaže vsem.
/// Vodja jo odpre in pošlje naprej, ta naprava pa se vrne na zaslon sledenja. Vrne false, če ne velja.
bool pokaziVsemKotSledilec(
  BuildContext context, {
  required Spil? spil,
  required Baza baza,
  required Prijava prijava,
  required Pesem pesem,
}) {
  if (spil == null || spil.vloga != VlogaSpila.sledilec || !spil.povezan || !baza.obracaZaVse) return false;
  spil.zamenjajVsem(StanjeSpila(pesem: pesem.id));
  final navigator = Navigator.of(context);
  var odprt = false;
  navigator.popUntil((r) {
    odprt = odprt || r.settings.name == SledilecZaslon.ime;
    return true;
  });
  if (odprt) {
    navigator.popUntil((r) => r.settings.name == SledilecZaslon.ime || r.isFirst);
  } else {
    pokaziSledenje(navigator, spil: spil, baza: baza, prijava: prijava);
  }
  return true;
}

/// Sledilec: ko vodja izbere drugo pesem, jo samodejno pokaže, kjerkoli je član v aplikaciji.
/// Med urejanjem ne zapre zaslona (ne izgubi sprememb), pesem se pokaže ob naslednji menjavi.
class SamodejnoSledenje {
  SamodejnoSledenje({required this.spil, required this.baza, required this.prijava, required this.navigator}) {
    spil.addListener(_sprememba);
    PesemZaslon.urejam.addListener(_sprememba);
  }

  final Spil spil;
  final Baza baza;
  final Prijava prijava;
  final GlobalKey<NavigatorState> navigator;
  StanjeSpila? _zadnje;

  void _sprememba() {
    if (spil.vloga != VlogaSpila.sledilec) {
      _zadnje = null;
      return;
    }
    // Med izpadom pozabi zadnjo pesem: po ponovni povezavi skoči na trenutno pesem vodje.
    if (!spil.povezan) {
      _zadnje = null;
      return;
    }
    final s = spil.stanje;
    if (s == null || s == _zadnje) return;
    // Med risanjem ali urejanjem opomb počaka; ob »Končano« pokaže trenutno pesem.
    if (PesemZaslon.urejam.value) return;
    _zadnje = s;
    final nav = navigator.currentState;
    // Odprta nadzorna plošča sama kaže pesem vodje, zato je sledenje ne zapre.
    if (nav == null ||
        OdprtoUrejanje.odprtih > 0 ||
        NadzornaPlosca.odprtih.value > 0 ||
        !Nastavitve.aplikacija.samodejnoSledenje) {
      return;
    }
    pokaziSledenje(nav, spil: spil, baza: baza, prijava: prijava);
  }
}

/// Naslov in QR koda, s katero se sledilci povežejo z vodjo.
Future<void> pokaziNaslovVodje(BuildContext context, Spil spil) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: spil,
    builder: (context, _) {
      final naslov = spil.naslov;
      return AlertDialog(
        title: const Text('Vodim špil'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (spil.napaka != null)
                Text(spil.napaka!, style: TextStyle(color: Theme.of(context).colorScheme.error))
              else if (naslov != null) ...[
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(8),
                  child: QrImageView(data: naslov, size: 200),
                ),
                const SizedBox(height: 12),
                SelectableText(naslov, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                const Text(
                  'iPad: s kamero skeniraj kodo ali vpiši naslov v Safari.\n'
                  'Android: Meni → Sledi vodji in vpiši ta naslov.\n'
                  'Vsi morajo biti na istem WiFi-ju.',
                ),
                const SizedBox(height: 8),
                Text('Sledilcev: ${spil.sledilcev}'),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              spil.ustavi();
              Navigator.pop(context);
            },
            child: const Text('Končaj vodenje'),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Zapri')),
        ],
      );
    },
  ),
);

/// Vpraša za naslov vodje (zapomni si zadnjega) in začne slediti.
Future<void> zacniSlediti(
  BuildContext context, {
  required Spil spil,
  required Baza baza,
  required Prijava prijava,
}) async {
  const kljuc = _kljucVodje;
  final prefs = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  final c = TextEditingController(text: prefs.getString(kljuc) ?? '192.168.');
  final vnos = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Sledi vodji'),
      content: TextField(
        controller: c,
        autofocus: true,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(labelText: 'Naslov vodje', helperText: 'Vodja ga vidi ob gumbu za vodenje'),
        onSubmitted: (s) => Navigator.pop(context, s),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
        TextButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Poveži')),
      ],
    ),
  );
  c.dispose();
  final ws = naslovWebSocket(vnos ?? '');
  if (ws == null || !context.mounted) return;
  await prefs.setString(kljuc, vnos!.trim());
  spil.samodejnoSledi(zadnji: ws);
  if (!context.mounted) return;
  pokaziSledenje(Navigator.of(context), spil: spil, baza: baza, prijava: prijava);
}

/// Sledilec: kaže pesem, ki jo je izbral vodja.
class SledilecZaslon extends StatelessWidget {
  const SledilecZaslon({super.key, required this.spil, required this.baza, required this.prijava, this.koren = false});

  static const ime = '/sledilec';

  /// Pesem, ki ostane odprta, dokler član riše ali ureja opombe.
  static StanjeSpila? _drzano;

  final Spil spil;
  final Baza baza;
  final Prijava prijava;

  /// Prvi zaslon (iPad, odprt prek vodje): brez gumba za nazaj na seznam.
  final bool koren;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([spil, baza, PesemZaslon.urejam]),
      builder: (context, _) {
        // Med risanjem ali urejanjem opomb ostane pesem, ki je bila odprta; ob »Končano« skoči na trenutno.
        final urejam = PesemZaslon.urejam.value;
        if (!urejam) _drzano = null;
        final s = urejam ? (_drzano ??= spil.stanje) : spil.stanje;
        final p = s == null ? null : baza.pesem(s.pesem);
        if (p == null) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('Špil'),
              actions: [SpilGumb(spil: spil, baza: baza, prijava: prijava)],
            ),
            bottomNavigationBar: _vrstica(context, s, vedno: true),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  s == null
                      ? (spil.povezan ? 'Čakam, da vodja izbere pesem …' : 'Povezujem se z vodjo …')
                      : 'Te pesmi ni v tvoji kopiji. Osveži pesmi, ko imaš internet.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        return PesemZaslon(
          key: ValueKey(s),
          pesem: p,
          baza: baza,
          prijava: prijava,
          spil: spil,
          stanje: s,
          spodaj: _vrstica(context, s),
          odpri: (p) {
            // S pravico obračanja pesem (npr. s čakalne vrste) zamenja vsem; sledenje ostane.
            if (baza.obracaZaVse) return spil.zamenjajVsem(StanjeSpila(pesem: p.id));
            // iPad prek vodje brez pravice: pesem le predlaga, ne odpre je zase (ostane na sledenju).
            if (Config.samoKlicaji) {
              if (!spil.naslednje.any((n) => n.pesem == p.id)) spil.dodajNaslednjo(Naslednja(pesem: p.id));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('${p.naslov}: samo vodja (ali kdor ima pravico) jo lahko pokaže vsem.')),
              );
              return;
            }
            // Prijavljen sledilec brez pravice: pesem se odpre nad sledenjem, da ostane povezan.
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PesemZaslon(pesem: p, baza: baza, prijava: prijava, spil: spil),
              ),
            );
          },
        );
      },
    );
  }

  /// Vrstica sledenja pod pesmijo: samo, ko povezave ni (rdeča ikona) ali ko vodja igra setlisto
  /// (mesto v setlisti, opomba in naslednja pesem). Sicer je ni, da ne jemlje prostora besedilu.
  Widget? _vrstica(BuildContext context, StanjeSpila? s, {bool vedno = false}) {
    final tema = Theme.of(context);
    final vrsta = s?.setlista == null ? null : baza.pesmiSetlist[s!.setlista];
    final i = s?.indeks;
    final naslednja = (vrsta != null && i != null && i + 1 < vrsta.length) ? baza.pesem(vrsta[i + 1].pesem) : null;
    final opomba = (vrsta != null && i != null && i < vrsta.length) ? vrsta[i].opomba : '';
    if (!vedno && spil.povezan && (vrsta == null || i == null)) return null;
    return Material(
      color: tema.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(
                spil.povezan ? Icons.cast_connected : Icons.cast,
                color: spil.povezan ? tema.colorScheme.primary : tema.colorScheme.error,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        spil.povezan ? 'Sledim vodji' : 'Iščem vodjo …',
                        if (vrsta != null && i != null) '${i + 1} / ${vrsta.length}',
                        if (opomba.isNotEmpty) opomba,
                      ].join(' · '),
                      style: tema.textTheme.labelLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (naslednja != null)
                      Text(
                        '→ ${napisVrste(naslednja)}',
                        style: tema.textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              // Sledenje ostane vklopljeno: ob naslednji pesmi vodje se zaslon spet odpre.
              if (!koren)
                TextButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.list),
                  label: const Text('Seznam'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pika stanja povezave naprave pri vodji.
class _Pika extends StatelessWidget {
  const _Pika({required this.povezana});

  final bool povezana;

  @override
  Widget build(BuildContext context) => Container(
    width: 14,
    height: 14,
    margin: const EdgeInsets.all(5),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: povezana ? Colors.green : Theme.of(context).colorScheme.error,
    ),
  );
}

/// Velik gumb člana s sličico (ali začetnicami) in imenom.
class GumbClana extends StatelessWidget {
  const GumbClana({super.key, required this.ime, this.slika, required this.onPressed});

  final String ime;
  final Uint8List? slika;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final barve = Theme.of(context).colorScheme;
    final zacetnice = ime.trim().split(RegExp(r'\s+')).where((d) => d.isNotEmpty).take(2).map((d) => d[0]).join();
    return SizedBox(
      width: 120,
      child: Material(
        color: barve.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 44,
                  backgroundColor: barve.primaryContainer,
                  foregroundImage: slika == null ? null : MemoryImage(slika!),
                  child: Text(zacetnice.toUpperCase(), style: TextStyle(fontSize: 28, color: barve.onPrimaryContainer)),
                ),
                const SizedBox(height: 8),
                Text(ime, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
