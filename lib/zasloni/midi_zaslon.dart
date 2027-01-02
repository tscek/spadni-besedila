import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../baza.dart';
import '../efekti.dart';
import '../midi/midi.dart';
import '../midi/prenos.dart';
import '../midi/takt.dart';
import '../midi/ukazi.dart';
import '../midi/xy.dart';
import '../models.dart' show hexBarva;
import '../prijava.dart';
import 'drsnik.dart' show ukazDrsnika;
import 'nastavitve_zaslon.dart' show IzbiraBarve;
import 'sestavi_glasbo.dart';
import 'sestavi_xr.dart';
import 'urejanje_pesmi.dart';
import 'tempo_nastavitve.dart';
import 'vrstica_nastavitve.dart';

/// Barva gumba MIDI po imenu iz baze (prazno: privzeta).
ButtonStyle? barvaGumba(String barva) {
  final c = switch (barva) {
    'rdeča' => Colors.red,
    'oranžna' => Colors.orange,
    'rumena' => Colors.amber,
    'zelena' => Colors.green,
    'modra' => Colors.blue,
    'vijolična' => Colors.purple,
    _ => null,
  };
  if (c == null) return null;
  return FilledButton.styleFrom(backgroundColor: c.shade700, foregroundColor: Colors.white);
}

/// Barvna pika s številko MIDI kanala (barva kanala iz zavihka Kanali).
class PikaKanala extends StatelessWidget {
  const PikaKanala({super.key, required this.kanal, required this.knjiznica, this.velikost = 22});

  final int kanal;
  final KnjiznicaMidi knjiznica;
  final double velikost;

  @override
  Widget build(BuildContext context) {
    final argb = knjiznica.barveKanalov[kanal];
    final ozadje = argb == null ? Theme.of(context).colorScheme.surfaceContainerHighest : Color(argb);
    final crke = ThemeData.estimateBrightnessForColor(ozadje) == Brightness.dark ? Colors.white : Colors.black87;
    final ime = knjiznica.imeKanala(kanal);
    return Tooltip(
      message: ime.isEmpty ? 'Kanal $kanal' : 'Kanal $kanal: $ime',
      child: Container(
        width: velikost,
        height: velikost,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: ozadje, shape: BoxShape.circle),
        child: Text(
          '$kanal',
          style: TextStyle(color: crke, fontSize: velikost * 0.5, fontWeight: FontWeight.bold, height: 1),
        ),
      ),
    );
  }
}

/// Ikona koraka, da se vidi, kaj dodajaš: makro, ukaz (barvna pika kanala), mešalka, FX, glasba, luči.
class IkonaKoraka extends StatelessWidget {
  const IkonaKoraka({super.key, required this.korak, required this.knjiznica, this.velikost = 22});

  final String korak;
  final KnjiznicaMidi knjiznica;
  final double velikost;

  @override
  Widget build(BuildContext context) {
    final barve = Theme.of(context).colorScheme;
    final k = korak.trim();
    Widget znak(IconData i, String opis, Color ozadje, Color barva) => Tooltip(
      message: opis,
      child: Container(
        width: velikost,
        height: velikost,
        decoration: BoxDecoration(color: ozadje, borderRadius: BorderRadius.circular(velikost * 0.25)),
        child: Icon(i, size: velikost * 0.7, color: barva),
      ),
    );
    if (knjiznica.makro(k) != null) {
      return znak(Icons.playlist_play, 'Makro', barve.tertiaryContainer, barve.onTertiaryContainer);
    }
    final velike = k.toUpperCase();
    final posebni = switch (velike) {
      _ when velike.startsWith('XR ') => (Icons.tune, 'Mešalka XR18'),
      _ when velike.startsWith('FX ') => (Icons.graphic_eq, 'Efekt FX'),
      _ when velike.startsWith('GLASBA ') => (Icons.queue_music, 'Glasba'),
      _ when velike.startsWith('LUCI ') => (Icons.lightbulb_outline, 'Luči'),
      _ => null,
    };
    if (posebni != null) return znak(posebni.$1, posebni.$2, barve.secondaryContainer, barve.onSecondaryContainer);
    final u = knjiznica.ukaz(k) ?? razcleniUkaz(k);
    if (u != null) return PikaKanala(kanal: u.kanal, knjiznica: knjiznica, velikost: velikost);
    return znak(Icons.help_outline, 'Neznano', barve.errorContainer, barve.onErrorContainer);
  }
}

/// Pošlje ukaze in javi, če MIDI na tej napravi ni vklopljen ali ni kam poslati.
Future<void> preizkusiMidi(BuildContext context, KnjiznicaMidi k, String zapis) async {
  final messenger = ScaffoldMessenger.of(context);
  final midi = Midi.aplikacija;
  final ukazi = k.razsiri(zapis);
  if (ukazi.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('Ni ukazov za pošiljanje.')));
    return;
  }
  if (!midi.vklopljen) {
    messenger.showSnackBar(const SnackBar(content: Text('MIDI je na tej napravi izklopljen (Nastavitve MIDI).')));
    return;
  }
  final brez = await midi.poslji(ukazi, knjiznica: k);
  if (midi.prekoVodje != null && midi.napaka != null) {
    messenger.showSnackBar(SnackBar(content: Text(midi.napaka!)));
    return;
  }
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        brez == 0 ? 'Poslano: ${ukazi.length} ukazov.' : 'Poslano, a $brez od ${ukazi.length} ukazov ni imelo naprave.',
      ),
    ),
  );
}

/// Nastavitve MIDI na tej napravi: vklop, naprave in preslikava izhodov.
class MidiNastavitveZaslon extends StatelessWidget {
  const MidiNastavitveZaslon({super.key, required this.baza});

  final Baza baza;

  @override
  Widget build(BuildContext context) {
    final midi = Midi.aplikacija;
    return Scaffold(
      appBar: AppBar(title: const Text('Nastavitve MIDI')),
      body: ListenableBuilder(
        listenable: midi,
        builder: (context, _) {
          final tema = Theme.of(context);
          final imenaNaprav = {...midi.shranjeneNaprave, ...midi.naprave.map((n) => n.ime)}.toList()..sort();
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              if (midi.prekoVodje != null)
                const ListTile(
                  leading: Icon(Icons.cast_connected),
                  title: Text('MIDI pošilja vodja'),
                  subtitle: Text(
                    'Ta naprava je na špilu prek vodje. Gumbi in preizkusi gredo vodji, ki jih pošlje na svoje '
                    'MIDI naprave. Ukaze ob odprtju pesmi pošlje vodja sam.',
                  ),
                )
              else
                SwitchListTile(
                  title: const Text('Pošiljaj MIDI s te naprave'),
                  subtitle: const Text('Ob odprtju in zaprtju pesmi ter z gumbi. Velja samo za to napravo.'),
                  value: midi.vklopljen,
                  onChanged: midi.vklopi,
                ),
              if (midi.vklopljen && midi.prekoVodje == null)
                SwitchListTile(
                  title: const Text('Ukazi ob odprtju in zaprtju pesmi'),
                  subtitle: const Text(
                    'Ukazi pesmi in splošna makra ob odprtju/zaprtju. Privzeto izklopljeno; vklopi le na napravi, '
                    'ki upravlja MIDI. Gumbi in knjižnica delujejo tudi brez tega.',
                  ),
                  value: midi.obOdprtju,
                  onChanged: midi.nastaviObOdprtju,
                ),
              if (midi.vklopljen && midi.prekoVodje == null)
                SwitchListTile(
                  key: const ValueKey('midi-tyros'),
                  title: const Text('Preset za Tyros ob odprtju pesmi'),
                  subtitle: Text(
                    'Pošlje banko (MSB, LSB) in program iz polja Povezava Tyros na privzeti izhod (kanal ${baza.tyros.kanal}). '
                    'Vklopi le na napravi, ki je povezana s klaviaturo. Kanal nastavi administrator v Nastavitvah.',
                  ),
                  value: midi.tyros,
                  onChanged: midi.nastaviTyros,
                ),
              if (midi.vklopljen && midi.prekoVodje == null && midi.obOdprtju) ..._takt(context, midi),
              // XY pad (FX) je skupen vsem napravam; ureja ga administrator.
              if (baza.jeAdministrator) ..._xy(context, midi),
              if (midi.napaka case final n?)
                ListTile(
                  leading: Icon(Icons.error_outline, color: tema.colorScheme.error),
                  title: Text(n),
                ),
              if (midi.vklopljen && midi.prekoVodje == null) ...[
                const Divider(),
                ListTile(
                  title: Text('Naprave', style: tema.textTheme.titleMedium),
                  subtitle: const Text('Vklopljene naprave se ob zagonu povežejo same.'),
                  trailing: midi.iscem
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                      : TextButton.icon(
                          onPressed: midi.isci,
                          icon: const Icon(Icons.search),
                          label: const Text('Išči'),
                        ),
                ),
                if (midi.naprave.isEmpty)
                  const ListTile(
                    title: Text('Ni najdenih naprav'),
                    subtitle: Text('Vklopi napravo MIDI (Bluetooth ali USB) in pritisni Išči.'),
                  ),
                for (final n in midi.naprave) _naprava(midi, n),
                const Divider(),
                ListTile(
                  title: Text('Izhodi', style: tema.textTheme.titleMedium),
                  subtitle: const Text('Ukaz gre na izhod, ki ga ima nastavljenega, sicer na Privzeti.'),
                ),
                for (final izhod in baza.midi.izhodi) _izhod(midi, izhod, imenaNaprav),
                const Divider(),
                ListTile(
                  key: const ValueKey('midi-na-stikalo'),
                  leading: const Icon(Icons.touch_app),
                  title: const Text('Nožno stikalo'),
                  subtitle: const Text('Je v Nastavitve → Geste, tipke in nožno stikalo'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => NoznoStikaloZaslon(baza: baza))),
                ),
              ],
              const Divider(),
              ListTile(title: Text('Nazadnje poslano', style: tema.textTheme.titleMedium)),
              if (midi.dnevnik.isEmpty) const ListTile(title: Text('Še nič.')),
              for (final p in midi.dnevnik)
                ListTile(
                  dense: true,
                  leading: p.kanal == 0 ? null : PikaKanala(kanal: p.kanal, knjiznica: baza.midi),
                  title: Text(p.opis),
                  subtitle: Text(
                    '${_cas(p.cas)} · ${p.izhod} → ${p.naprave.isEmpty ? 'ni naprave' : p.naprave.join(', ')}',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static String _cas(DateTime t) =>
      '${t.hour}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  /// XY pad v orodni vrstici: skupine osi (gumbi pod padom) in do 4 gumbi nad padom.
  List<Widget> _xy(BuildContext context, Midi midi) {
    final n = midi.xy;
    return [
      const Divider(),
      ListTile(
        title: Text('XY pad', style: Theme.of(context).textTheme.titleMedium),
        subtitle: const Text(
          'Skupen vsem napravam. Odpre se v panelu FX (orodna vrstica) ali z gumbom FX, ki odpre XY pad. '
          'Skupina ima CC za vodoravno (X) in navpično (Y) os; skupine izbiraš z gumbi pod padom. Pošlje ga '
          'naprava z vklopljenim MIDI, sicer gre prek špila na napravo z efekti (PC).',
        ),
      ),
      for (var i = 0; i < n.skupine.length; i++)
        ListTile(
          dense: true,
          leading: const Icon(Icons.control_camera),
          title: Text(n.skupine[i].ime),
          subtitle: Text(
            'X: ${n.skupine[i].x.isEmpty ? '—' : n.skupine[i].x} · Y: ${n.skupine[i].y.isEmpty ? '—' : n.skupine[i].y}',
          ),
          onTap: () => _urediSkupinoXy(context, midi, i),
          trailing: IconButton(
            tooltip: 'Odstrani',
            icon: const Icon(Icons.close),
            onPressed: () => midi.nastaviXy(n.kopija(skupine: [...n.skupine]..removeAt(i))),
          ),
        ),
      if (n.skupine.length < NastavitveXy.najvecSkupin)
        ListTile(
          dense: true,
          leading: const Icon(Icons.add),
          title: const Text('Dodaj skupino (X in Y)'),
          onTap: () => _urediSkupinoXy(context, midi, null),
        ),
      for (var i = 0; i < n.gumbi.length; i++)
        ListTile(
          dense: true,
          leading: const Icon(Icons.smart_button_outlined),
          title: Text(n.gumbi[i].napis),
          subtitle: Text(n.gumbi[i].ukazi),
          onTap: () => _urediGumbXy(context, midi, i),
          trailing: IconButton(
            tooltip: 'Odstrani',
            icon: const Icon(Icons.close),
            onPressed: () => midi.nastaviXy(n.kopija(gumbi: [...n.gumbi]..removeAt(i))),
          ),
        ),
      if (n.gumbi.length < NastavitveXy.najvecGumbov)
        ListTile(
          dense: true,
          leading: const Icon(Icons.add),
          title: const Text('Dodaj gumb nad padom'),
          onTap: () => _urediGumbXy(context, midi, null),
        ),
    ];
  }

  Future<void> _urediSkupinoXy(BuildContext context, Midi midi, int? i) async {
    final n = midi.xy;
    final k = baza.midi;
    final zacetna = i == null ? null : n.skupine[i];
    final ime = TextEditingController(text: zacetna?.ime ?? '');
    var x = zacetna?.x ?? '';
    var y = zacetna?.y ?? '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, nastavi) {
          Widget os(String naslov, String zapis, void Function(String) spremeni) => ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(naslov),
            subtitle: Text(
              zapis.isEmpty ? 'ni izbrano' : '$zapis · ${ukazDrsnika(k, zapis, 0)?.ukaz.zapis ?? 'ni CC'}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: () async {
                    final izbran = await izberiMidi(context, k);
                    if (izbran == null) return;
                    if (ukazDrsnika(k, izbran, 0) == null) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text('Os potrebuje CC ukaz (vrednost določa pad).')));
                      }
                      return;
                    }
                    nastavi(() => spremeni(izbran));
                  },
                  child: const Text('Izberi'),
                ),
                if (zapis.isNotEmpty)
                  IconButton(
                    tooltip: 'Odstrani',
                    icon: const Icon(Icons.close),
                    onPressed: () => nastavi(() => spremeni('')),
                  ),
              ],
            ),
          );
          return AlertDialog(
            title: Text(i == null ? 'Nova skupina XY' : 'Skupina XY'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ime,
                    autofocus: i == null,
                    decoration: const InputDecoration(labelText: 'Ime (gumb pod padom, npr. Efekt)'),
                  ),
                  const SizedBox(height: 8),
                  os('Vodoravno (X)', x, (v) => x = v),
                  os('Navpično (Y)', y, (v) => y = v),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Shrani')),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    final s = SkupinaXy(ime.text.trim().isEmpty ? 'Skupina ${(i ?? n.skupine.length) + 1}' : ime.text.trim(), x, y);
    final skupine = [...n.skupine];
    i == null ? skupine.add(s) : skupine[i] = s;
    await midi.nastaviXy(n.kopija(skupine: skupine));
  }

  Future<void> _urediGumbXy(BuildContext context, Midi midi, int? i) async {
    final n = midi.xy;
    final napis = TextEditingController(text: i == null ? '' : n.gumbi[i].napis);
    final ukazi = TextEditingController(text: i == null ? '' : n.gumbi[i].ukazi);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(i == null ? 'Nov gumb nad padom' : 'Gumb nad padom'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: napis,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Napis'),
              ),
              const SizedBox(height: 12),
              PoljeMidi(oznaka: 'MIDI ukazi ali makri', vnos: ukazi, knjiznica: baza.midi),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Shrani')),
        ],
      ),
    );
    if (ok != true || napis.text.trim().isEmpty) return;
    final g = GumbXy(napis.text.trim(), ukazi.text.trim());
    final gumbi = [...n.gumbi];
    i == null ? gumbi.add(g) : gumbi[i] = g;
    await midi.nastaviXy(n.kopija(gumbi: gumbi));
  }

  /// MIDI clock ali ukaz na dobo v tempu pesmi.
  List<Widget> _takt(BuildContext context, Midi midi) {
    final t = midi.takt;
    final k = baza.midi;
    return [
      const Divider(),
      VrsticaNastavitve(
        title: Text('Takt v tempu pesmi', style: Theme.of(context).textTheme.titleMedium),
        subtitle: const Text('Ob odprtju pesmi v njenem tempu (Tempo (BPM)). Pesem brez tempa ne pošlje nič.'),
        trailing: DropdownButton<NacinTakta>(
          key: const ValueKey('takt-nacin'),
          value: t.nacin,
          items: [for (final n in NacinTakta.values) DropdownMenuItem(value: n, child: Text(n.ime))],
          onChanged: (v) => midi.nastaviTakt(t.kopija(nacin: v)),
        ),
      ),
      if (t.nacin != NacinTakta.izklop) const VirTempa(),
      if (t.nacin == NacinTakta.ukaz) ...[
        ListTile(
          title: const Text('Ukaz na dobo'),
          subtitle: Text(t.ukaz.isEmpty ? 'ni izbran' : t.ukaz),
          trailing: TextButton(
            onPressed: () async {
              final i = await izberiMidi(context, k);
              if (i != null) await midi.nastaviTakt(t.kopija(ukaz: i));
            },
            child: const Text('Izberi'),
          ),
        ),
        VrsticaNastavitve(
          title: const Text('Pogostost'),
          trailing: DropdownButton<int>(
            value: t.delitelj,
            items: [
              for (final d in [1, 2, 3, 4])
                DropdownMenuItem(value: d, child: Text(d == 1 ? 'vsaka doba' : 'vsaka $d. doba')),
            ],
            onChanged: (v) => midi.nastaviTakt(t.kopija(delitelj: v)),
          ),
        ),
      ],
      if (t.nacin == NacinTakta.clock)
        VrsticaNastavitve(
          title: const Text('Izhod za clock'),
          trailing: DropdownButton<String>(
            value: k.izhodi.contains(t.izhod) ? t.izhod : privzetiIzhod,
            items: [for (final i in k.izhodi) DropdownMenuItem(value: i, child: Text(i))],
            onChanged: (v) => midi.nastaviTakt(t.kopija(izhod: v == privzetiIzhod ? '' : v)),
          ),
        ),
      if (t.nacin != NacinTakta.izklop)
        VrsticaNastavitve(
          title: const Text('Trajanje'),
          subtitle: Text(
            t.vesCas ? 'Teče, dokler je pesem odprta.' : 'Ob odprtju pesmi ${t.udarcev} udarcev, nato utihne.',
          ),
          trailing: DropdownButton<int>(
            key: const ValueKey('takt-trajanje'),
            value: t.udarcev,
            items: [
              for (final n in {2, 4, 8, 16, t.udarcev, 0})
                DropdownMenuItem(value: n, child: Text(n == 0 ? 'ves čas' : '$n udarcev')),
            ],
            onChanged: (v) => midi.nastaviTakt(t.kopija(udarcev: v)),
          ),
        ),
    ];
  }

  Widget _naprava(Midi midi, NapravaMidi n) => SwitchListTile(
    secondary: Icon(n.vrsta == 'Bluetooth' ? Icons.bluetooth : Icons.usb),
    title: Text(n.ime),
    subtitle: Text([if (n.vrsta.isNotEmpty) n.vrsta, n.povezana ? 'povezana' : 'ni povezana'].join(' · ')),
    value: midi.shranjeneNaprave.contains(n.ime),
    onChanged: (da) => midi.povezi(n, da),
  );

  Widget stikalo(BuildContext context, Midi midi, String s) {
    final d = midi.stikala[s];
    final tema = Theme.of(context);
    return ListTile(
      key: ValueKey('stikalo-$s'),
      tileColor: midi.zadnjeStikalo == s ? tema.colorScheme.primaryContainer.withValues(alpha: 0.4) : null,
      leading: Icon(Icons.radio_button_checked, color: midi.zadnjePrejeto == s ? Colors.green : null),
      title: Text(s),
      subtitle: DropdownButton<DejanjeMidi?>(
        key: ValueKey('stikalo-dejanje-$s'),
        isExpanded: true,
        value: d,
        hint: const Text('Izberi, kaj naredi'),
        items: [
          const DropdownMenuItem(value: null, child: Text('Ne naredi nič')),
          for (final x in DejanjeMidi.values) DropdownMenuItem(value: x, child: Text(x.oznaka)),
        ],
        onChanged: (x) => midi.nastaviStikalo(s, x),
      ),
      trailing: IconButton(
        tooltip: 'Odstrani stikalo',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => midi.odstraniStikalo(s),
      ),
    );
  }

  Future<String?> vpisiStikalo(BuildContext context) {
    final c = TextEditingController();
    String? napaka;
    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, nastavi) {
          void potrdi() {
            final m = RegExp(r'^\s*(cc|nota|note|pc)\s+(\d+)\s+(\d+)\s*$', caseSensitive: false).firstMatch(c.text);
            final kanal = int.tryParse(m?[2] ?? '');
            final st = int.tryParse(m?[3] ?? '');
            if (m == null || kanal == null || st == null || kanal < 1 || kanal > 16 || st > 127) {
              nastavi(() => napaka = 'Vpiši npr. CC 1 64, Nota 10 20 ali PC 1 3 (kanal 1–16, številka 0–127).');
              return;
            }
            final vrsta = switch (m[1]!.toLowerCase()) {
              'cc' => 'CC',
              'pc' => 'PC',
              _ => 'Nota',
            };
            Navigator.pop(context, '$vrsta $kanal $st');
          }

          return AlertDialog(
            title: const Text('Vpiši signal stikala'),
            content: TextField(
              key: const ValueKey('vpisi-stikalo-polje'),
              controller: c,
              autofocus: true,
              decoration: InputDecoration(hintText: 'CC 1 64', errorText: napaka, errorMaxLines: 3),
              onSubmitted: (_) => potrdi(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
              FilledButton(onPressed: potrdi, child: const Text('Dodaj')),
            ],
          );
        },
      ),
    );
  }

  Widget _izhod(Midi midi, String izhod, List<String> imenaNaprav) {
    final privzeti = izhod == privzetiIzhod;
    final moznosti = <String, String>{
      vsePovezane: privzeti ? 'Vse povezane naprave' : 'Kot Privzeti',
      for (final i in imenaNaprav) i: i,
      nePosiljaj: 'Ne pošiljaj',
    };
    final izbrano = midi.izhodi[izhod] ?? vsePovezane;
    return VrsticaNastavitve(
      title: Text(izhod),
      trailing: DropdownButton<String>(
        value: moznosti.containsKey(izbrano) ? izbrano : vsePovezane,
        items: [for (final e in moznosti.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
        onChanged: (v) => midi.nastaviIzhod(izhod, v ?? vsePovezane),
      ),
    );
  }
}

/// Ukazi, makri in imena kanalov zasedbe (skupni za vse, shranjeni v bazi).
/// Nožno stikalo (MIDI vhod): učenje signalov, dejanja, nazadnje prejeto in poslano.
class NoznoStikaloZaslon extends StatelessWidget {
  const NoznoStikaloZaslon({super.key, required this.baza});

  final Baza baza;

  @override
  Widget build(BuildContext context) {
    final midi = Midi.aplikacija;
    final pomoc = MidiNastavitveZaslon(baza: baza);
    return Scaffold(
      appBar: AppBar(title: const Text('Nožno stikalo')),
      body: ListenableBuilder(
        listenable: midi,
        builder: (context, _) {
          final tema = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              if (!midi.vklopljen)
                ListTile(
                  leading: Icon(Icons.info_outline, color: tema.colorScheme.error),
                  title: const Text('MIDI na tej napravi ni vklopljen'),
                  subtitle: const Text('Vklopi ga v Nastavitve → Naprave → MIDI naprave in kanali.'),
                ),
              ListTile(
                title: Text('Nožno stikalo (MIDI vhod)', style: tema.textTheme.titleMedium),
                subtitle: Text(
                  'Pritisni Nauči stikalo in nato stikalo (ali signal vpiši ročno), nato izberi, kaj naredi. '
                  'Nazadnje prejeto: ${midi.zadnjePrejeto ?? 'še nič'}',
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      key: const ValueKey('nauci-stikalo'),
                      icon: Icon(midi.ucimStikalo ? Icons.close : Icons.touch_app),
                      label: Text(midi.ucimStikalo ? 'Prekliči (pritisni stikalo …)' : 'Nauči stikalo'),
                      onPressed: () => midi.uciStikalo(!midi.ucimStikalo),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('vpisi-stikalo'),
                      icon: const Icon(Icons.edit),
                      label: const Text('Vpiši ročno'),
                      onPressed: () async {
                        final s = await pomoc.vpisiStikalo(context);
                        if (s != null) await midi.nastaviStikalo(s, midi.stikala[s]);
                      },
                    ),
                  ],
                ),
              ),
              if (midi.stikala.isEmpty) const ListTile(title: Text('Ni še nobenega stikala.')),
              for (final s in midi.stikala.keys.toList()) pomoc.stikalo(context, midi, s),
              const Divider(),
              ListTile(
                title: Text('Nazadnje poslano', style: tema.textTheme.titleMedium),
                subtitle: Text('Nazadnje prejeto: ${midi.zadnjePrejeto ?? 'še nič'}'),
              ),
              if (midi.dnevnik.isEmpty) const ListTile(title: Text('Še nič.')),
              for (final p in midi.dnevnik)
                ListTile(
                  dense: true,
                  leading: p.kanal == 0 ? null : PikaKanala(kanal: p.kanal, knjiznica: baza.midi),
                  title: Text(p.opis),
                  subtitle: Text(
                    '${MidiNastavitveZaslon._cas(p.cas)} · ${p.izhod} → ${p.naprave.isEmpty ? 'ni naprave' : p.naprave.join(', ')}',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class MidiKnjiznicaZaslon extends StatelessWidget {
  const MidiKnjiznicaZaslon({super.key, required this.baza, required this.prijava});

  final Baza baza;
  final Prijava prijava;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: ListenableBuilder(
        listenable: baza,
        builder: (context, _) {
          final k = baza.midi;
          return Scaffold(
            appBar: AppBar(
              title: const Text('Makri in ukazi'),
              bottom: const TabBar(
                tabs: [
                  Tab(text: 'Ukazi'),
                  Tab(text: 'Makri'),
                  Tab(text: 'Gumbi'),
                  Tab(text: 'Kanali'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _seznam([
                  // Ukazi po kanalih: glava kanala z barvno piko, pod njo gost seznam ukazov.
                  for (final kanal in {for (final u in k.ukazi) u.kanal}.toList()..sort())
                    ExpansionTile(
                      key: PageStorageKey('kanal-$kanal'),
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      leading: PikaKanala(kanal: kanal, knjiznica: k, velikost: 28),
                      title: Text(k.imeKanala(kanal).isEmpty ? 'Kanal $kanal' : 'Kanal $kanal · ${k.imeKanala(kanal)}'),
                      trailing: Text('${k.ukazi.where((u) => u.kanal == kanal).length}'),
                      childrenPadding: const EdgeInsets.only(left: 16),
                      children: [for (final u in k.ukazi.where((u) => u.kanal == kanal)) _vrsticaUkaza(context, k, u)],
                    ),
                ], 'Ni še ukazov.'),
                _seznam([
                  for (final (ime, opis) in [
                    (KnjiznicaMidi.makroOdprtja, 'Pošlje se ob odprtju vsake pesmi, pred ukazi pesmi.'),
                    (KnjiznicaMidi.makroZaprtja, 'Pošlje se ob zaprtju vsake pesmi, za ukazi pesmi.'),
                  ])
                    // Splošna makra sta vedno na vrhu: »Dodaj …« ali shranjeni makro.
                    if (k.makro(ime) case final m?)
                      ListTile(
                        key: ValueKey('splosni-makro-$ime'),
                        leading: IkonaKoraka(korak: m.ime, knjiznica: k),
                        title: Text(m.ime, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          Midi.aplikacija.obOdprtju
                              ? [m.koraki.join(' · '), if (m.izhod.isNotEmpty) '→ ${m.izhod}'].join(' · ')
                              : 'Na tej napravi se ne pošlje: v MIDI nastavitvah vklopi »Ukazi ob odprtju in zaprtju pesmi«.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Midi.aplikacija.obOdprtju
                              ? null
                              : TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                        trailing: _gumbPoslji(context, k, m.ime),
                        onTap: () => _urediMakro(context, m),
                      )
                    else
                      ListTile(
                        leading: const Icon(Icons.add),
                        title: Text('Dodaj makro »$ime«'),
                        subtitle: Text(opis),
                        onTap: () => _urediMakro(context, Makro(ime: ime, koraki: const [])),
                      ),
                  const Divider(height: 8),
                  for (final m in k.makri)
                    if (m.ime != KnjiznicaMidi.makroOdprtja && m.ime != KnjiznicaMidi.makroZaprtja)
                      ListTile(
                        dense: true,
                        visualDensity: const VisualDensity(vertical: -4),
                        title: Text(m.ime, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          [m.koraki.join(' · '), if (m.izhod.isNotEmpty) '→ ${m.izhod}'].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: _gumbPoslji(context, k, m.ime),
                        onTap: () => _urediMakro(context, m),
                      ),
                ], 'Ni še makrov.'),
                _seznam([
                  for (final g in [
                    ...k.gumbi.where((g) => g.pesem.isEmpty),
                    ...k.gumbi.where((g) => g.pesem.isNotEmpty),
                  ])
                    ListTile(
                      dense: true,
                      visualDensity: const VisualDensity(vertical: -4),
                      title: Text(g.ime, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${_pesemGumba(g)} · ${g.ukazi}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: _gumbPoslji(context, k, g.ukazi),
                      onTap: () => _urediGumb(context, g),
                    ),
                ], 'Ni še gumbov. Gumb pošlje ukaze ali makre in ga sprožiš tudi z nožnim stikalom.'),
                _seznam([
                  for (var c = 1; c <= 16; c++)
                    ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      leading: PikaKanala(kanal: c, knjiznica: k, velikost: 28),
                      title: Text(k.imeKanala(c).isEmpty ? '—' : k.imeKanala(c)),
                      onTap: () => _urediKanal(context, c),
                    ),
                ], ''),
              ],
            ),
            floatingActionButton: Builder(
              builder: (context) => FloatingActionButton(
                tooltip: 'Dodaj',
                onPressed: () => switch (DefaultTabController.of(context).index) {
                  1 => _urediMakro(context, null),
                  2 => _urediGumb(context, null),
                  _ => _urediUkaz(context, null),
                },
                child: const Icon(Icons.add),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Ena vrstica ukaza: ime, kratek zapis (npr. CC 7 = 100) in izhod.
  Widget _vrsticaUkaza(BuildContext context, KnjiznicaMidi k, MidiUkaz u) => ListTile(
    dense: true,
    visualDensity: const VisualDensity(vertical: -4),
    contentPadding: const EdgeInsets.only(left: 12, right: 4),
    title: Text(u.ime, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      [
        switch (u.vrsta) {
          VrstaUkaza.pc => 'PC ${u.stevilka}',
          VrstaUkaza.cc => 'CC ${u.stevilka} = ${u.vrednost}',
          VrstaUkaza.nota => 'Nota ${u.stevilka} (${u.vrednost})',
        },
        if (u.izhod.isNotEmpty) '→ ${u.izhod}',
        if (u.skupina.isNotEmpty) u.skupina,
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: _gumbPoslji(context, k, u.ime),
    onTap: () => _urediUkaz(context, u),
  );

  Widget _seznam(List<Widget> vrstice, String prazno) => vrstice.isEmpty
      ? Center(child: Text(prazno))
      : ListView(padding: const EdgeInsets.only(bottom: 88), children: vrstice);

  Widget _gumbPoslji(BuildContext context, KnjiznicaMidi k, String ime) => IconButton(
    tooltip: 'Pošlji',
    icon: const Icon(Icons.play_arrow),
    onPressed: () => preizkusiMidi(context, k, ime),
  );

  /// Shrani na strežnik; ob napaki pokaže sporočilo in vrne false.
  Future<bool> _shrani(
    BuildContext context,
    String tabela,
    Map<String, dynamic> vrstica, {
    bool izbrisi = false,
  }) async {
    final api = apiZaUrejanje(context, prijava);
    if (api == null) return false;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await baza.shraniMidi(api, tabela, vrstica, izbrisi: izbrisi);
      return true;
    } catch (e) {
      final s = e.toString();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            s.contains('Neznana akcija')
                ? 'Skripta še ne zna shraniti MIDI ukazov. Uvedi novo različico skripte.'
                : 'Shranjevanje ni uspelo: $s',
          ),
        ),
      );
      return false;
    }
  }

  Future<void> _urediUkaz(BuildContext context, MidiUkaz? u) async {
    var ukaz = u;
    while (true) {
      if (!context.mounted) return;
      final nov = await showDialog<(MidiUkaz, _Dejanje)>(
        context: context,
        builder: (_) => _UkazDialog(baza: baza, ukaz: ukaz),
      );
      if (nov == null || !context.mounted) return;
      final (u2, dejanje) = nov;
      if (dejanje == _Dejanje.podvoji) {
        // Kopija se odpre kot nov ukaz; shrani se šele s Shrani.
        ukaz = u2.podvojen(imeKopije(u2.ime, {for (final x in baza.midi.ukazi) x.ime.toLowerCase()}));
        continue;
      }
      await _shrani(context, 'MIDI ukazi', u2.vVrstico(), izbrisi: dejanje == _Dejanje.izbrisi);
      return;
    }
  }

  Future<void> _urediMakro(BuildContext context, Makro? m) async {
    var makro = m;
    while (true) {
      if (!context.mounted) return;
      final nov = await Navigator.of(context).push(
        MaterialPageRoute<(Makro, _Dejanje)>(
          builder: (_) => _MakroZaslon(baza: baza, makro: makro),
        ),
      );
      if (nov == null || !context.mounted) return;
      final (m2, dejanje) = nov;
      if (dejanje == _Dejanje.podvoji) {
        makro = Makro(
          skupina: m2.skupina,
          ime: imeKopije(m2.ime, {for (final x in baza.midi.makri) x.ime.toLowerCase()}),
          koraki: [...m2.koraki],
          izhod: m2.izhod,
        );
        continue;
      }
      await _shrani(context, 'Makri', m2.vVrstico(), izbrisi: dejanje == _Dejanje.izbrisi);
      return;
    }
  }

  String _pesemGumba(MidiGumb g) {
    if (g.pesem.isEmpty) return 'pri vseh pesmih';
    final p = baza.pesem(g.pesem);
    return p == null ? 'pesem ni v repertoarju' : '${p.koda} ${p.naslov}';
  }

  Future<void> _urediGumb(BuildContext context, MidiGumb? g) async {
    final nov = await showDialog<(MidiGumb, bool)>(
      context: context,
      builder: (_) => _GumbDialog(baza: baza, gumb: g),
    );
    if (nov == null || !context.mounted) return;
    final (gumb, izbrisi) = nov;
    await _shrani(context, 'MIDI gumbi', gumb.vVrstico(), izbrisi: izbrisi);
  }

  Future<void> _urediKanal(BuildContext context, int kanal) async {
    final vnos = TextEditingController(text: baza.midi.imeKanala(kanal));
    int? barva = baza.midi.barveKanalov[kanal];
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, nastavi) => AlertDialog(
          title: Text('Kanal $kanal'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: vnos,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Kaj je na tem kanalu (npr. Luči)'),
                  onSubmitted: (_) => Navigator.pop(context, true),
                ),
                const SizedBox(height: 8),
                IzbiraBarve(naslov: 'Barva kanala', barva: barva, izberi: (b) => nastavi(() => barva = b)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Shrani')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await _shrani(context, 'MIDI kanali', {'ID': '$kanal', 'Ime': vnos.text.trim(), 'Barva': hexBarva(barva)});
  }
}

/// Polje za izhod s predlogi že uporabljenih izhodov; prazno pomeni Privzeti.
Widget _poljeIzhoda(TextEditingController vnos, List<String> izhodi) => TextField(
  controller: vnos,
  decoration: InputDecoration(
    labelText: 'Izhod',
    hintText: privzetiIzhod,
    helperText: 'Prazno: kot makro oziroma Privzeti',
    suffixIcon: PopupMenuButton<String>(
      tooltip: 'Izberi izhod',
      icon: const Icon(Icons.arrow_drop_down),
      onSelected: (v) => vnos.text = v == privzetiIzhod ? '' : v,
      itemBuilder: (_) => [for (final i in izhodi) PopupMenuItem(value: i, child: Text(i))],
    ),
  ),
);

enum _Dejanje { shrani, izbrisi, podvoji }

/// »Ime (kopija)«, ob že obstoječem »Ime (kopija 2)« … (imena primerja brez velikih črk).
String imeKopije(String ime, Set<String> obstojeca) {
  final osnova = ime.replaceFirst(RegExp(r' \(kopija( \d+)?\)$'), '');
  var kandidat = '$osnova (kopija)';
  for (var i = 2; obstojeca.contains(kandidat.toLowerCase()); i++) {
    kandidat = '$osnova (kopija $i)';
  }
  return kandidat;
}

class _UkazDialog extends StatefulWidget {
  const _UkazDialog({required this.baza, this.ukaz});

  final Baza baza;
  final MidiUkaz? ukaz;

  @override
  State<_UkazDialog> createState() => _UkazDialogState();
}

class _UkazDialogState extends State<_UkazDialog> {
  late final _ime = TextEditingController(text: widget.ukaz?.ime ?? '');
  late VrstaUkaza _vrsta = widget.ukaz?.vrsta ?? VrstaUkaza.cc;
  late int _kanal = widget.ukaz?.kanal ?? 1;
  late final _stevilka = TextEditingController(text: '${widget.ukaz?.stevilka ?? 0}');
  late final _vrednost = TextEditingController(text: '${widget.ukaz?.vrednost ?? 127}');
  late final _izhod = TextEditingController(text: widget.ukaz?.izhod ?? '');
  late final _opombe = TextEditingController(text: widget.ukaz?.opombe ?? '');
  String? _napaka;

  MidiUkaz? _ukaz() {
    final st = int.tryParse(_stevilka.text.trim());
    final vr = _vrsta == VrstaUkaza.pc ? 0 : int.tryParse(_vrednost.text.trim());
    if (_ime.text.trim().isEmpty) {
      setState(() => _napaka = 'Vpiši ime ukaza.');
      return null;
    }
    if (st == null || st < 0 || st > 127 || vr == null || vr < 0 || vr > 127) {
      setState(() => _napaka = 'Številka in vrednost morata biti od 0 do 127.');
      return null;
    }
    return MidiUkaz(
      id: widget.ukaz?.id ?? '',
      skupina: widget.ukaz?.skupina ?? '',
      ime: _ime.text.trim(),
      vrsta: _vrsta,
      kanal: _kanal,
      stevilka: st,
      vrednost: _vrsta == VrstaUkaza.pc ? 127 : vr,
      izhod: _izhod.text.trim(),
      opombe: _opombe.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.baza.midi;
    final smeUrejati = widget.baza.smeUrejati;
    final stevilka = switch (_vrsta) {
      VrstaUkaza.pc => 'Program',
      VrstaUkaza.cc => 'Kontroler (CC)',
      VrstaUkaza.nota => 'Nota',
    };
    return AlertDialog(
      title: Text(widget.ukaz == null ? 'Nov ukaz' : 'Ukaz'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _ime,
              decoration: const InputDecoration(labelText: 'Ime (npr. Delay ON)'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<VrstaUkaza>(
              segments: [for (final v in VrstaUkaza.values) ButtonSegment(value: v, label: Text(v.oznaka))],
              selected: {_vrsta},
              onSelectionChanged: (s) => setState(() => _vrsta = s.first),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _kanal,
              decoration: const InputDecoration(labelText: 'Kanal'),
              items: [
                for (var c = 1; c <= 16; c++)
                  DropdownMenuItem(value: c, child: Text(k.imeKanala(c).isEmpty ? '$c' : '$c · ${k.imeKanala(c)}')),
              ],
              onChanged: (v) => setState(() => _kanal = v ?? 1),
            ),
            TextField(
              controller: _stevilka,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: '$stevilka (0–127)'),
            ),
            if (_vrsta != VrstaUkaza.pc)
              TextField(
                controller: _vrednost,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: _vrsta == VrstaUkaza.nota ? 'Hitrost (0–127)' : 'Vrednost (0–127)',
                ),
              ),
            _poljeIzhoda(_izhod, k.izhodi),
            TextField(
              controller: _opombe,
              decoration: const InputDecoration(labelText: 'Opombe'),
            ),
            if (_napaka case final n?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(n, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.ukaz != null && smeUrejati)
          TextButton(
            onPressed: () => Navigator.pop(context, (widget.ukaz!, _Dejanje.izbrisi)),
            child: const Text('Izbriši'),
          ),
        if (widget.ukaz != null && widget.ukaz!.id.isNotEmpty && smeUrejati)
          TextButton(
            key: const ValueKey('ukaz-podvoji'),
            onPressed: () {
              final u = _ukaz();
              if (u != null) Navigator.pop(context, (u, _Dejanje.podvoji));
            },
            child: const Text('Podvoji'),
          ),
        TextButton(
          onPressed: () {
            final u = _ukaz();
            if (u != null) preizkusiMidi(context, k, u.zapis);
          },
          child: const Text('Preizkusi'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
        if (smeUrejati)
          FilledButton(
            onPressed: () {
              final u = _ukaz();
              if (u != null) Navigator.pop(context, (u, _Dejanje.shrani));
            },
            child: const Text('Shrani'),
          ),
      ],
    );
  }
}

class _GumbDialog extends StatefulWidget {
  const _GumbDialog({required this.baza, this.gumb});

  final Baza baza;
  final MidiGumb? gumb;

  @override
  State<_GumbDialog> createState() => _GumbDialogState();
}

class _GumbDialogState extends State<_GumbDialog> {
  late final _ime = TextEditingController(text: widget.gumb?.ime ?? '');
  late final _ukazi = TextEditingController(text: berljivZapis(widget.gumb?.ukazi ?? ''));
  late final _koda = TextEditingController(text: widget.baza.pesem(widget.gumb?.pesem ?? '')?.koda ?? '');
  late final _zaporedje = TextEditingController(text: '${widget.gumb?.zaporedje ?? ''}');
  late String _barva = widget.gumb?.barva ?? '';
  String? _napaka;

  @override
  void dispose() {
    for (final c in [_ime, _ukazi, _koda, _zaporedje]) {
      c.dispose();
    }
    super.dispose();
  }

  MidiGumb? _gumb() {
    final koda = _koda.text.trim();
    final pesem = koda.isEmpty ? null : widget.baza.pesmi.where((p) => p.koda == koda).firstOrNull;
    final napaka = _ime.text.trim().isEmpty
        ? 'Vpiši ime gumba.'
        : _ukazi.text.trim().isEmpty
        ? 'Dodaj vsaj en ukaz ali makro.'
        : koda.isNotEmpty && pesem == null
        ? 'Pesmi s kodo $koda ni.'
        : null;
    setState(() => _napaka = napaka);
    if (napaka != null) return null;
    return MidiGumb(
      id: widget.gumb?.id ?? '',
      skupina: widget.gumb?.skupina ?? '',
      pesem: pesem?.id ?? '',
      ime: _ime.text.trim(),
      ukazi: _ukazi.text.trim(),
      barva: _barva,
      zaporedje: int.tryParse(_zaporedje.text.trim()) ?? 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final smeUrejati = widget.baza.smeUrejati;
    return AlertDialog(
      title: Text(widget.gumb == null ? 'Nov gumb' : 'Gumb'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _ime,
                decoration: const InputDecoration(labelText: 'Ime (npr. Solo kitara)'),
              ),
              const SizedBox(height: 16),
              PoljeMidi(oznaka: 'Ukazi in makri', vnos: _ukazi, knjiznica: widget.baza.midi),
              TextField(
                controller: _koda,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Koda pesmi',
                  helperText: 'Prazno: gumb je pri vseh pesmih (ti so pred gumbi pesmi).',
                ),
              ),
              TextField(
                controller: _zaporedje,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Zaporedje', helperText: 'Manjše je bolj levo.'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final b in ['', ...MidiGumb.barve])
                    ChoiceChip(
                      label: Text(b.isEmpty ? 'privzeta' : b),
                      selected: _barva == b,
                      onSelected: (_) => setState(() => _barva = b),
                    ),
                ],
              ),
              if (_napaka case final n?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(n, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.gumb != null && smeUrejati)
          TextButton(onPressed: () => Navigator.pop(context, (widget.gumb!, true)), child: const Text('Izbriši')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
        if (smeUrejati)
          FilledButton(
            onPressed: () {
              final g = _gumb();
              if (g != null) Navigator.pop(context, (g, false));
            },
            child: const Text('Shrani'),
          ),
      ],
    );
  }
}

class _MakroZaslon extends StatefulWidget {
  const _MakroZaslon({required this.baza, this.makro});

  final Baza baza;
  final Makro? makro;

  @override
  State<_MakroZaslon> createState() => _MakroZaslonState();
}

class _MakroZaslonState extends State<_MakroZaslon> {
  late final _ime = TextEditingController(text: widget.makro?.ime ?? '');
  late final _izhod = TextEditingController(text: widget.makro?.izhod ?? '');
  late final List<String> _koraki = [for (final k in widget.makro?.koraki ?? const <String>[]) berljivZapis(k)];

  Makro get _makro => Makro(
    id: widget.makro?.id ?? '',
    skupina: widget.makro?.skupina ?? '',
    ime: _ime.text.trim(),
    koraki: _koraki,
    izhod: _izhod.text.trim(),
  );

  Future<void> _dodaj() async {
    final korak = await izberiMidi(context, widget.baza.midi, brez: _ime.text.trim());
    if (korak != null) setState(() => _koraki.add(korak));
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.baza.midi;
    final smeUrejati = widget.baza.smeUrejati;
    return Scaffold(
      appBar: AppBar(
        title: Text((widget.makro?.id ?? '').isEmpty ? 'Nov makro' : 'Makro'),
        actions: [
          IconButton(
            tooltip: 'Preizkusi',
            icon: const Icon(Icons.play_arrow),
            onPressed: () => preizkusiMidi(context, k, _koraki.join('; ')),
          ),
          if ((widget.makro?.id ?? '').isNotEmpty && smeUrejati) ...[
            IconButton(
              key: const ValueKey('makro-kopiraj'),
              tooltip: 'Kopiraj makro',
              icon: const Icon(Icons.copy),
              onPressed: () => Navigator.pop(context, (_makro, _Dejanje.podvoji)),
            ),
            IconButton(
              tooltip: 'Izbriši makro',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => Navigator.pop(context, (widget.makro!, _Dejanje.izbrisi)),
            ),
          ],
          if (smeUrejati)
            TextButton(
              onPressed: () {
                if (_ime.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Vpiši ime makra.')));
                  return;
                }
                Navigator.pop(context, (_makro, _Dejanje.shrani));
              },
              child: const Text('Shrani'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _ime,
            decoration: const InputDecoration(labelText: 'Ime makra', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          _poljeIzhoda(_izhod, k.izhodi),
          const SizedBox(height: 16),
          Text('Koraki (po vrsti)', style: Theme.of(context).textTheme.titleSmall),
          for (var i = 0; i < _koraki.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: IkonaKoraka(korak: _koraki[i], knjiznica: k),
              title: Text(_koraki[i]),
              subtitle: Text(_opisKoraka(k, _koraki[i])),
              // Ukaz za mešalko se ureja v istem oknu, kot je bil sestavljen.
              onTap: _koraki[i].toUpperCase().startsWith('XR ')
                  ? () async {
                      final z = await sestaviXr(context, zacetni: _koraki[i]);
                      if (z != null) setState(() => _koraki[i] = z);
                    }
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Gor',
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: i == 0 ? null : () => setState(() => _koraki.insert(i - 1, _koraki.removeAt(i))),
                  ),
                  IconButton(
                    key: ValueKey('korak-podvoji-$i'),
                    tooltip: 'Podvoji',
                    icon: const Icon(Icons.copy),
                    onPressed: () => setState(() => _koraki.insert(i + 1, _koraki[i])),
                  ),
                  IconButton(
                    tooltip: 'Odstrani',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _koraki.removeAt(i)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(onPressed: _dodaj, icon: const Icon(Icons.add), label: const Text('Dodaj ukaz')),
          ),
        ],
      ),
    );
  }
}

/// Kratek opis, kaj korak (ime ukaza, makra ali neposreden ukaz) pošlje.
String _opisKoraka(KnjiznicaMidi k, String korak) {
  if (k.makro(korak) != null) return 'makro';
  final u = k.ukaz(korak) ?? razcleniUkaz(korak);
  if (u == null) return 'neznan ukaz';
  return u.opis(k.imeKanala(u.kanal));
}

/// Izbira gumba FX po imenu.
Future<String?> _izberiFx(BuildContext context) {
  final gumbi = [
    for (final g in Efekti.aplikacija.postavitev().gumbi)
      if (g.ime.trim().isNotEmpty) g,
  ];
  return showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Efekt FX'),
      children: [
        if (gumbi.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Na FX panelu ni gumbov z imenom.')),
        for (final g in gumbi)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, g.ime.trim()),
            child: Row(
              children: [
                Icon(Icons.circle, size: 14, color: Color(g.barva)),
                const SizedBox(width: 8),
                Text(g.ime.trim()),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Izbira ukaza ali makra po imenu; vpišeš lahko tudi neposreden ukaz (npr. CC 9 12 127).
Future<String?> izberiMidi(BuildContext context, KnjiznicaMidi k, {String brez = ''}) => showDialog<String>(
  context: context,
  builder: (_) => _IzbiraMidi(knjiznica: k, brez: brez),
);

class _IzbiraMidi extends StatefulWidget {
  const _IzbiraMidi({required this.knjiznica, required this.brez});

  final KnjiznicaMidi knjiznica;
  final String brez;

  @override
  State<_IzbiraMidi> createState() => _IzbiraMidiState();
}

class _IzbiraMidiState extends State<_IzbiraMidi> {
  final _iskanje = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final k = widget.knjiznica;
    final q = _iskanje.text.trim().toLowerCase();
    final imena = k.imena.where((i) => i != widget.brez && i.toLowerCase().contains(q)).toList();
    final neposreden = razcleniUkaz(_iskanje.text);
    return AlertDialog(
      title: const Text('Dodaj ukaz ali makro'),
      content: SizedBox(
        width: 420,
        // Na telefonu s tipkovnico ostane dovolj prostora za seznam (vse je v enem seznamu, ki se pomika).
        height: math.min(420, MediaQuery.sizeOf(context).height * 0.6),
        child: Column(
          children: [
            TextField(
              controller: _iskanje,
              // Tipkovnica na telefonu se odpre šele ob tapu na iskanje.
              autofocus: const {
                TargetPlatform.windows,
                TargetPlatform.linux,
                TargetPlatform.macOS,
              }.contains(defaultTargetPlatform),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Išči ali vpiši npr. CC 9 12 127',
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (neposreden == null) ...[
                    ListTile(
                      key: const ValueKey('izbira-xr'),
                      leading: const Icon(Icons.tune),
                      title: const Text('Ukaz za mešalko XR18'),
                      subtitle: const Text('Mute, mix on, fejder, pošiljanje, gain, iDCA'),
                      onTap: () async {
                        final navigator = Navigator.of(context);
                        final zapis = await sestaviXr(context);
                        if (zapis != null) navigator.pop(zapis);
                      },
                    ),
                    ListTile(
                      key: const ValueKey('izbira-glasba'),
                      leading: const Icon(Icons.queue_music),
                      title: const Text('Glasba'),
                      subtitle: const Text('Predvajaj, pavza, glasnost postopno, playlista'),
                      onTap: () async {
                        final navigator = Navigator.of(context);
                        final zapis = await sestaviGlasbo(context);
                        if (zapis != null) navigator.pop(zapis);
                      },
                    ),
                    ListTile(
                      key: const ValueKey('izbira-fx'),
                      leading: const Icon(Icons.graphic_eq),
                      title: const Text('Efekt FX'),
                      subtitle: const Text('Kot pritisk gumba na FX panelu'),
                      onTap: () async {
                        final navigator = Navigator.of(context);
                        final ime = await _izberiFx(context);
                        if (ime != null) navigator.pop('FX $ime');
                      },
                    ),
                  ],
                  if (neposreden != null)
                    ListTile(
                      leading: PikaKanala(kanal: neposreden.kanal, knjiznica: k),
                      title: Text(neposreden.zapis),
                      subtitle: Text(neposreden.opis(k.imeKanala(neposreden.kanal))),
                      onTap: () => Navigator.pop(context, neposreden.zapis),
                    )
                  else
                    ListTile(
                      leading: const Icon(Icons.tune),
                      title: const Text('Sestavi ukaz (CC / PC / Nota)'),
                      subtitle: const Text('Brez imena, samo za to mesto'),
                      onTap: () async {
                        final navigator = Navigator.of(context);
                        final zapis = await showDialog<String>(
                          context: context,
                          builder: (_) => SestaviUkaz(knjiznica: k),
                        );
                        if (zapis != null) navigator.pop(zapis);
                      },
                    ),
                  for (final i in imena)
                    ListTile(
                      dense: true,
                      leading: IkonaKoraka(korak: i, knjiznica: k),
                      title: Text(i),
                      subtitle: Text(_opisKoraka(k, i)),
                      onTap: () => Navigator.pop(context, i),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči'))],
    );
  }
}

/// Ukaz brez imena: vrsta, kanal, številka in vrednost. Vrne zapis, npr. »CC 15 0 1«.
class SestaviUkaz extends StatefulWidget {
  const SestaviUkaz({super.key, required this.knjiznica, this.zacetni});

  final KnjiznicaMidi knjiznica;
  final MidiUkaz? zacetni;

  @override
  State<SestaviUkaz> createState() => _SestaviUkazState();
}

class _SestaviUkazState extends State<SestaviUkaz> {
  late VrstaUkaza _vrsta = widget.zacetni?.vrsta ?? VrstaUkaza.cc;
  late int _kanal = widget.zacetni?.kanal ?? 1;
  late final _stevilka = TextEditingController(text: '${widget.zacetni?.stevilka ?? 0}');
  late final _vrednost = TextEditingController(text: '${widget.zacetni?.vrednost ?? 127}');
  String? _napaka;

  @override
  void dispose() {
    _stevilka.dispose();
    _vrednost.dispose();
    super.dispose();
  }

  MidiUkaz? _ukaz() {
    final st = int.tryParse(_stevilka.text.trim());
    final vr = _vrsta == VrstaUkaza.pc ? 127 : int.tryParse(_vrednost.text.trim());
    if (st == null || st < 0 || st > 127 || vr == null || vr < 0 || vr > 127) {
      setState(() => _napaka = 'Številka in vrednost morata biti od 0 do 127.');
      return null;
    }
    return MidiUkaz(vrsta: _vrsta, kanal: _kanal, stevilka: st, vrednost: vr);
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.knjiznica;
    return AlertDialog(
      title: const Text('Sestavi ukaz'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<VrstaUkaza>(
              segments: [for (final v in VrstaUkaza.values) ButtonSegment(value: v, label: Text(v.oznaka))],
              selected: {_vrsta},
              onSelectionChanged: (s) => setState(() => _vrsta = s.first),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _kanal,
              decoration: const InputDecoration(labelText: 'Kanal'),
              items: [
                for (var c = 1; c <= 16; c++)
                  DropdownMenuItem(value: c, child: Text(k.imeKanala(c).isEmpty ? '$c' : '$c · ${k.imeKanala(c)}')),
              ],
              onChanged: (v) => setState(() => _kanal = v ?? 1),
            ),
            TextField(
              controller: _stevilka,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText:
                    '${switch (_vrsta) {
                      VrstaUkaza.pc => 'Program',
                      VrstaUkaza.cc => 'Kontroler (CC)',
                      VrstaUkaza.nota => 'Nota',
                    }} (0–127)',
              ),
            ),
            if (_vrsta != VrstaUkaza.pc)
              TextField(
                controller: _vrednost,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: _vrsta == VrstaUkaza.nota ? 'Hitrost (0–127)' : 'Vrednost (0–127)',
                ),
              ),
            if (_napaka case final n?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(n, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
        FilledButton(
          onPressed: () {
            final u = _ukaz();
            if (u != null) Navigator.pop(context, u.zapis);
          },
          child: const Text('Dodaj'),
        ),
      ],
    );
  }
}

/// Polje pesmi z ukazi (ločenimi s ;), z izbiro iz knjižnice in predogledom, kaj se pošlje.
class PoljeMidi extends StatelessWidget {
  const PoljeMidi({super.key, required this.oznaka, required this.vnos, required this.knjiznica, this.pomoc});

  final String oznaka;
  final TextEditingController vnos;
  final KnjiznicaMidi knjiznica;
  final String? pomoc;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: ListenableBuilder(
        listenable: vnos,
        builder: (context, _) {
          final ukazi = knjiznica.razsiri(vnos.text);
          final neznani = razdeliZapis(vnos.text).where((d) => knjiznica.razsiri(d).isEmpty).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: vnos,
                decoration: InputDecoration(
                  labelText: oznaka,
                  helperText: pomoc,
                  helperMaxLines: 3,
                  border: const OutlineInputBorder(),
                  errorText: neznani.isEmpty ? null : 'Neznano: ${neznani.join(', ')}',
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Dodaj ukaz ali makro',
                        icon: const Icon(Icons.add),
                        onPressed: () async {
                          final i = await izberiMidi(context, knjiznica);
                          if (i == null) return;
                          final t = vnos.text.trim();
                          vnos.text = t.isEmpty ? i : '$t; $i';
                        },
                      ),
                      IconButton(
                        tooltip: 'Preizkusi',
                        icon: const Icon(Icons.play_arrow),
                        onPressed: ukazi.isEmpty ? null : () => preizkusiMidi(context, knjiznica, vnos.text),
                      ),
                    ],
                  ),
                ),
              ),
              if (razdeliZapis(vnos.text).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final d in razdeliZapis(vnos.text))
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: IkonaKoraka(korak: d, knjiznica: knjiznica, velikost: 18),
                          label: Text(d.trim(), style: tema.textTheme.bodySmall),
                        ),
                    ],
                  ),
                ),
              for (final u in ukazi)
                Padding(
                  padding: const EdgeInsets.only(left: 12, top: 4),
                  child: Row(
                    children: [
                      PikaKanala(kanal: u.ukaz.kanal, knjiznica: knjiznica, velikost: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${u.ukaz.ime.isEmpty ? '' : '${u.ukaz.ime}: '}'
                          '${u.ukaz.opis(knjiznica.imeKanala(u.ukaz.kanal))}'
                          '${u.izhod == privzetiIzhod ? '' : ' → ${u.izhod}'}',
                          style: tema.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
