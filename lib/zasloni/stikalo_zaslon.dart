import 'dart:async';

import 'package:flutter/material.dart';

import '../baza.dart';
import '../midi/luci.dart';
import '../midi/midi.dart';
import '../midi/prenos.dart';
import '../midi/ukazi.dart';
import '../stikalo/nozno_stikalo.dart';
import 'midi_zaslon.dart' show IkonaKoraka;
import 'nastavitve_gumbov.dart';
import 'vnos_predlogi.dart';
import 'vrstica_nastavitve.dart';

/// Turkizna barva nožnega stikala (mešalka je rdeča, FX oranžen).
const barvaStikala = Color(0xFF00ACC1);

/// Gumb zgoraj: dotik pokaže ali skrije pogled stikala, dolg pritisk odpre nastavitve.
class StikaloGumb extends StatelessWidget {
  const StikaloGumb({super.key});

  /// Smiseln, ko je MIDI vklopljen ali je nastavljen profil stikala.
  static bool get smiseln => Midi.aplikacija.vklopljen || NoznaStikala.aplikacija.profili.isNotEmpty;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([NoznaStikala.aplikacija, NoznaStikala.aplikacija.prikazan]),
    builder: (context, _) {
      final odprt = NoznaStikala.aplikacija.prikazan.value;
      return DolgPritisk(
        kaj: NastavitevGumba.stikalo,
        child: IconButton(
          key: const ValueKey('stikalo-gumb'),
          tooltip: 'Nožno stikalo (dolg pritisk: nastavitve)',
          isSelected: odprt,
          color: barvaStikala,
          onPressed: NoznaStikala.aplikacija.preklopiPogled,
          icon: Icon(odprt ? Icons.gamepad : Icons.gamepad_outlined, color: barvaStikala),
        ),
      );
    },
  );
}

Color _napisNa(Color c) => c.computeLuminance() > 0.45 ? Colors.black87 : Colors.white;

/// Mreža gumbov in mostičkov za pare (par je nad režo med svojima gumboma).
class MrezaStikala extends StatelessWidget {
  const MrezaStikala({
    super.key,
    required this.profil,
    required this.meni,
    this.visina = 64,
    this.prazni = false,
    this.dotik,
    this.dolgDotik,
  });

  final ProfilStikala profil;
  final MeniStikala? meni;
  final double visina;

  /// Pokaži tudi mesta brez funkcije (urejanje).
  final bool prazni;
  final void Function(String mesto)? dotik;
  final void Function(String mesto)? dolgDotik;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([NoznaStikala.aplikacija, NoznaStikala.aplikacija.sveti]),
    builder: (context, _) {
      final s = NoznaStikala.aplikacija;
      final barve = Theme.of(context).colorScheme;
      Widget polje(String mesto, {bool par = false}) {
        final f = meni?.gumbi[mesto];
        final varovalka = mesto == profil.varovalka;
        final sveti = s.sveti.value == mesto;
        final vklop = s.vklopljeno(profil, mesto);
        final ozadje = f != null && f.barva != 0 ? Color(f.barva) : barve.surfaceContainerHighest;
        final napis = _napisNa(ozadje);
        final stevilka = mesto.split('+').map((x) => '${int.parse(x) + 1}').join('+');
        final dolg = f?.imeDolg.isNotEmpty ?? false ? f!.imeDolg : (varovalka ? 'domov' : '');
        return Material(
          key: ValueKey('stikalo-polje-$mesto'),
          color: vklop ? Color.alphaBlend(Colors.white.withValues(alpha: 0.35), ozadje) : ozadje,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(par ? 14 : 10),
            side: BorderSide(
              color: sveti ? barve.primary : (vklop ? napis : Colors.black26),
              width: sveti || vklop ? 3 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: dotik == null ? null : () => dotik!(mesto),
            onLongPress: dolgDotik == null ? null : () => dolgDotik!(mesto),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    f == null || f.ime.isEmpty ? (varovalka ? 'Domov' : stevilka) : f.ime,
                    maxLines: par ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: napis, fontWeight: FontWeight.bold, fontSize: par ? 12 : 14),
                  ),
                  if (dolg.isNotEmpty && !par)
                    Text(
                      '⏱ $dolg',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: napis.withValues(alpha: 0.8), fontSize: 11),
                    ),
                ],
              ),
            ),
          ),
        );
      }

      bool vidno(String mesto) => prazni || (meni?.gumbi[mesto]?.prazna == false) || mesto == profil.varovalka;
      return LayoutBuilder(
        builder: (context, meje) {
          final sirina = meje.maxWidth / profil.stolpcev;
          const most = 28.0;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var r = 0; r < profil.vrst; r++)
                Builder(
                  builder: (context) {
                    final pariVrste = [
                      for (final p in profil.pari)
                        if (p.split('+').map(int.parse).toList() case [final a, final b]
                            when a ~/ profil.stolpcev == r && b == a + 1 && b ~/ profil.stolpcev == r && vidno(p))
                          (p, a % profil.stolpcev),
                    ];
                    final zgoraj = pariVrste.isEmpty ? 0.0 : most + 4;
                    return SizedBox(
                      height: zgoraj + visina + 4,
                      child: Stack(
                        children: [
                          for (var c = 0; c < profil.stolpcev; c++)
                            Positioned(
                              left: c * sirina + 2,
                              width: sirina - 4,
                              top: zgoraj,
                              height: visina,
                              child: polje('${r * profil.stolpcev + c}'),
                            ),
                          for (final (p, c) in pariVrste)
                            Positioned(
                              left: (c + 1) * sirina - sirina * 0.42,
                              width: sirina * 0.84,
                              top: 0,
                              height: most,
                              child: polje(p, par: true),
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          );
        },
      );
    },
  );
}

/// Pogled stikala spodaj: 📌 pripni, ime menija, ⚙ nastavitve; brez pripetja se skrije po 5 s.
class PogledStikala extends StatefulWidget {
  const PogledStikala({super.key, required this.nastavitve});

  /// Odpre nastavitve stikala (pogled je nad navigatorjem).
  final VoidCallback nastavitve;

  @override
  State<PogledStikala> createState() => _PogledStikalaState();
}

class _PogledStikalaState extends State<PogledStikala> {
  Timer? _ura;

  @override
  void dispose() {
    _ura?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([NoznaStikala.aplikacija, NoznaStikala.aplikacija.prikazan]),
    builder: (context, _) {
      final s = NoznaStikala.aplikacija;
      final p = s.aktivni;
      if (!s.prikazan.value || p == null) {
        _ura?.cancel();
        _ura = null;
        return const SizedBox.shrink();
      }
      final meni = s.meniZa(p);
      final domov = s.doDomov;
      // Odštevanje do vrnitve domov.
      if (domov != null) {
        _ura ??= Timer.periodic(const Duration(milliseconds: 200), (_) {
          if (mounted) setState(() {});
        });
      } else {
        _ura?.cancel();
        _ura = null;
      }
      final ostalo = domov == null
          ? null
          : (domov.difference(DateTime.now()).inMilliseconds / (p.domovSek * 1000)).clamp(0.0, 1.0);
      final tema = Theme.of(context);
      return Listener(
        onPointerDown: (_) => s.dotik(),
        child: SafeArea(
          top: false,
          child: Material(
            key: const ValueKey('pogled-stikala'),
            elevation: 12,
            color: tema.colorScheme.surface,
            shape: const Border(top: BorderSide(color: barvaStikala, width: 2)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 40,
                      child: Row(
                        children: [
                          IconButton(
                            key: const ValueKey('stikalo-pripni'),
                            tooltip: s.pripet ? 'Odpni (skrij po 5 s)' : 'Pripni',
                            icon: Icon(s.pripet ? Icons.push_pin : Icons.push_pin_outlined, size: 20),
                            color: s.pripet ? barvaStikala : null,
                            onPressed: () => s.nastaviPripet(!s.pripet),
                          ),
                          Expanded(
                            child: Text(
                              meni == null ? p.ime : meni.ime,
                              key: const ValueKey('stikalo-meni'),
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: tema.textTheme.titleSmall,
                            ),
                          ),
                          if (meni != null && meni.id != p.domaci?.id)
                            IconButton(
                              tooltip: 'Domov',
                              icon: const Icon(Icons.home_outlined, size: 20),
                              onPressed: () => s.domov(p),
                            ),
                          IconButton(
                            key: const ValueKey('stikalo-nastavitve'),
                            tooltip: 'Nastavitve stikala',
                            icon: const Icon(Icons.settings_outlined, size: 20),
                            onPressed: widget.nastavitve,
                          ),
                        ],
                      ),
                    ),
                    if (ostalo != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: LinearProgressIndicator(value: ostalo, minHeight: 3, color: barvaStikala),
                      ),
                    MrezaStikala(
                      profil: p,
                      meni: meni,
                      dotik: (m) => s.dotikPolja(p, m),
                      dolgDotik: (m) => s.dolgDotikPolja(p, m),
                    ),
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

/// Nastavitve nožnih stikal: profili, pripet pogled.
class NastavitveStikalZaslon extends StatelessWidget {
  const NastavitveStikalZaslon({super.key, required this.baza});

  final Baza baza;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Nožna stikala')),
    body: ListenableBuilder(
      listenable: Listenable.merge([NoznaStikala.aplikacija, Midi.aplikacija]),
      builder: (context, _) {
        final s = NoznaStikala.aplikacija;
        final midi = Midi.aplikacija;
        return ListView(
          children: [
            if (!midi.vklopljen)
              SwitchListTile(
                key: const ValueKey('stikalo-midi-vklop'),
                secondary: const Icon(Icons.warning_amber, color: Colors.orange),
                title: const Text('MIDI na tej napravi je izklopljen'),
                subtitle: const Text('Stikalo deluje samo, ko je MIDI vklopljen.'),
                value: false,
                onChanged: (v) => midi.vklopi(v),
              ),
            SwitchListTile(
              key: const ValueKey('stikalo-pripet'),
              secondary: const Icon(Icons.push_pin_outlined),
              title: const Text('Pogled stikala pripet spodaj'),
              subtitle: const Text('Sicer se pokaže ob pritisku in skrije po 5 s brez dotika.'),
              value: s.pripet,
              onChanged: s.nastaviPripet,
            ),
            const Divider(),
            for (final p in s.profili)
              ListTile(
                key: ValueKey('stikalo-profil-${p.id}'),
                leading: const Icon(Icons.gamepad_outlined, color: barvaStikala),
                title: Text(p.ime),
                subtitle: Text(
                  '${p.naprava.isEmpty ? 'katerakoli MIDI naprava' : 'naprava: ${p.naprava}'} · '
                  '${p.vrst} × ${p.stolpcev} gumbov · ${p.meniji.length} menijev'
                  '${p.signali.any((x) => x.dol.isNotEmpty) ? '' : ' · gumbi še niso naučeni'}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => UrejanjeProfilaZaslon(baza: baza, id: p.id),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!s.profili.any((p) => p.id == 'chocolate'))
                    FilledButton.icon(
                      key: const ValueKey('stikalo-dodaj-chocolate'),
                      onPressed: () => s.nastaviProfil(ProfilStikala.chocolate()),
                      icon: const Icon(Icons.add),
                      label: const Text('MIDI Chocolate (4 gumbi)'),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('stikalo-nov'),
                    onPressed: () {
                      final id = 'p${DateTime.now().millisecondsSinceEpoch}';
                      s.nastaviProfil(
                        ProfilStikala(
                          id: id,
                          ime: 'Stikalo ${s.profili.length + 1}',
                          meniji: const [MeniStikala(id: 'domov', ime: 'Domov')],
                          domov: 'domov',
                        ),
                      );
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => UrejanjeProfilaZaslon(baza: baza, id: id),
                        ),
                      );
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Nov profil'),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Text(
                'Vsak gumb ima lahko ukaze za pritisk, kratek pritisk, dolg pritisk, spust, dvojni pritisk in '
                'ponavljanje med držanjem. Dva sosednja gumba hkrati (par) sta svoja funkcija. Gumb brez dvojnega '
                'pritiska se sproži brez zamika. Dotik polja na pogledu sproži isto kot stikalo.',
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Urejanje profila: naprava, postavitev, pari, časi, učenje gumbov in meniji.
class UrejanjeProfilaZaslon extends StatefulWidget {
  const UrejanjeProfilaZaslon({super.key, required this.baza, required this.id});

  final Baza baza;
  final String id;

  @override
  State<UrejanjeProfilaZaslon> createState() => _UrejanjeProfilaZaslonState();
}

class _UrejanjeProfilaZaslonState extends State<UrejanjeProfilaZaslon> {
  NoznaStikala get _s => NoznaStikala.aplikacija;
  ProfilStikala? get _p => _s.profili.where((p) => p.id == widget.id).firstOrNull;

  void _shrani(ProfilStikala p) => _s.nastaviProfil(p);

  Future<String?> _vnos(String naslov, String zacetek) {
    final k = TextEditingController(text: zacetek);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(naslov),
        content: TextField(controller: k, autofocus: true, onSubmitted: (v) => Navigator.pop(context, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
          FilledButton(onPressed: () => Navigator.pop(context, k.text), child: const Text('V redu')),
        ],
      ),
    );
  }

  Widget _naprava(ProfilStikala p) {
    final midi = Midi.aplikacija;
    final imena = {for (final n in midi.naprave) n.ime};
    return VrsticaNastavitve(
      leading: const Icon(Icons.usb),
      title: const Text('MIDI naprava'),
      subtitle: Text(
        p.naprava.isEmpty
            ? 'Katerakoli naprava (USB ali Bluetooth)'
            : 'Ob povezavi jo aplikacija prepozna po imenu »${p.naprava}«'
                  '${midi.naprave.any((n) => n.povezana && n.ime.toLowerCase().contains(p.naprava.toLowerCase())) ? ' · povezana' : ''}',
      ),
      trailing: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DropdownButton<String>(
            key: const ValueKey('stikalo-naprava'),
            value: p.naprava,
            items: [
              const DropdownMenuItem(value: '', child: Text('Katerakoli')),
              for (final i in {...imena, if (p.naprava.isNotEmpty) p.naprava})
                DropdownMenuItem(
                  value: i,
                  child: Text(i, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              _shrani(p.kopija(naprava: v ?? ''));
              // Izbrana naprava se odslej poveže sama (Bluetooth ali USB).
              final n = midi.naprave.where((n) => n.ime == v).firstOrNull;
              if (n != null && !midi.shranjeneNaprave.contains(n.ime)) midi.povezi(n, true);
            },
          ),
          OutlinedButton.icon(
            onPressed: midi.iscem ? null : () => midi.isci(),
            icon: midi.iscem
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.bluetooth_searching),
            label: const Text('Išči'),
          ),
        ],
      ),
    );
  }

  List<Widget> _napraveZaPovezavo() {
    final midi = Midi.aplikacija;
    return [
      for (final NapravaMidi n in midi.naprave)
        if (n.ime.isNotEmpty)
          CheckboxListTile(
            dense: true,
            secondary: Icon(n.vrsta == 'Bluetooth' ? Icons.bluetooth : Icons.usb, size: 20),
            title: Text(n.ime),
            subtitle: Text('${n.vrsta}${n.povezana ? ' · povezana' : ''}'),
            value: midi.shranjeneNaprave.contains(n.ime),
            onChanged: (v) => midi.povezi(n, v ?? false),
          ),
    ];
  }

  List<Widget> _postavitev(ProfilStikala p) {
    final moznosti = [
      for (var r = 0; r < p.vrst; r++)
        for (var c = 0; c + 1 < p.stolpcev; c++) '${r * p.stolpcev + c}+${r * p.stolpcev + c + 1}',
    ];
    String ime(String par) => par.split('+').map((x) => '${int.parse(x) + 1}').join('+');
    return [
      VrsticaNastavitve(
        leading: const Icon(Icons.grid_view),
        title: const Text('Gumbov'),
        subtitle: Text('${p.vrst} ${p.vrst == 1 ? 'vrsta' : 'vrsti'} × ${p.stolpcev}'),
        trailing: Wrap(
          spacing: 8,
          children: [
            DropdownButton<int>(
              value: p.vrst,
              items: [for (var i = 1; i <= 3; i++) DropdownMenuItem(value: i, child: Text('$i ×'))],
              onChanged: (v) => _shrani(p.kopija(vrst: v, pari: const [], varovalka: '')),
            ),
            DropdownButton<int>(
              value: p.stolpcev,
              items: [for (var i = 1; i <= 8; i++) DropdownMenuItem(value: i, child: Text('$i'))],
              onChanged: (v) => _shrani(p.kopija(stolpcev: v, pari: const [], varovalka: '')),
            ),
          ],
        ),
      ),
      if (moznosti.isNotEmpty)
        ListTile(
          title: const Text('Pari (sosednja gumba hkrati)'),
          subtitle: Wrap(
            spacing: 6,
            children: [
              for (final m in moznosti)
                FilterChip(
                  key: ValueKey('stikalo-par-$m'),
                  label: Text(ime(m)),
                  selected: p.pari.contains(m),
                  onSelected: (v) => _shrani(
                    p.kopija(
                      pari: v ? [...p.pari, m] : p.pari.where((x) => x != m).toList(),
                      varovalka: !v && p.varovalka == m ? '' : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
      if (p.pari.isNotEmpty)
        VrsticaNastavitve(
          title: const Text('Varovalka: dolg pritisk vrne domov'),
          subtitle: const Text('Velja v vsakem meniju.'),
          trailing: DropdownButton<String>(
            value: p.pari.contains(p.varovalka) ? p.varovalka : '',
            items: [
              const DropdownMenuItem(value: '', child: Text('Brez')),
              for (final m in p.pari) DropdownMenuItem(value: m, child: Text(ime(m))),
            ],
            onChanged: (v) => _shrani(p.kopija(varovalka: v ?? '')),
          ),
        ),
    ];
  }

  Widget _drsnik(String naslov, int vrednost, int od, int doo, ValueChanged<int> ob, {String enota = 'ms'}) =>
      VrsticaNastavitve(
        title: Text(naslov),
        subtitle: Text('$vrednost $enota'),
        trailing: SizedBox(
          width: 220,
          child: Slider(
            min: od.toDouble(),
            max: doo.toDouble(),
            value: vrednost.clamp(od, doo).toDouble(),
            onChanged: (v) => ob(v.round()),
          ),
        ),
      );

  List<Widget> _ucenje(ProfilStikala p) => [
    for (var i = 0; i < p.gumbov; i++)
      ListTile(
        key: ValueKey('stikalo-signal-$i'),
        leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
        title: Text(
          _s.ucim == (p.id, i)
              ? 'Pritisni in spusti gumb ${i + 1} na stikalu …'
              : p.signal(i).dol.isEmpty
              ? 'Še ni naučen'
              : 'Pritisk ${p.signal(i).dol}${p.signal(i).gor.isEmpty ? '' : ' · spust ${p.signal(i).gor}'}',
        ),
        trailing: _s.ucim == (p.id, i)
            ? TextButton(onPressed: () => _s.uci(null), child: const Text('Prekliči'))
            : OutlinedButton(
                key: ValueKey('stikalo-nauci-$i'),
                onPressed: () => _s.uci(p.id, i),
                child: const Text('Nauči'),
              ),
      ),
  ];

  List<Widget> _meniji(ProfilStikala p) => [
    for (final m in p.meniji)
      ListTile(
        key: ValueKey('stikalo-meni-${m.id}'),
        leading: Icon(m.id == p.domaci?.id ? Icons.home : Icons.folder_outlined),
        title: Text(m.ime),
        subtitle: Text('${m.gumbi.length} funkcij${m.id == p.domaci?.id ? ' · domači meni' : ''}'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => UrejanjeMenijaZaslon(baza: widget.baza, profil: p.id, meni: m.id),
          ),
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (k) async {
            switch (k) {
              case 'domov':
                _shrani(p.kopija(domov: m.id));
              case 'ime':
                final ime = await _vnos('Ime menija', m.ime);
                if (ime != null && ime.trim().isNotEmpty) {
                  _shrani(p.kopija(meniji: [for (final x in p.meniji) x.id == m.id ? x.kopija(ime: ime.trim()) : x]));
                }
              case 'gor':
                final i = p.meniji.indexOf(m);
                if (i > 0) {
                  final l = [...p.meniji]
                    ..removeAt(i)
                    ..insert(i - 1, m);
                  _shrani(p.kopija(meniji: l));
                }
              case 'izbrisi':
                _shrani(p.kopija(meniji: p.meniji.where((x) => x.id != m.id).toList()));
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'domov', child: Text('Domači meni')),
            PopupMenuItem(value: 'ime', child: Text('Preimenuj')),
            PopupMenuItem(value: 'gor', child: Text('Premakni gor')),
            PopupMenuItem(value: 'izbrisi', child: Text('Izbriši')),
          ],
        ),
      ),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const ValueKey('stikalo-nov-meni'),
          onPressed: () async {
            final ime = await _vnos('Nov meni', '');
            if (ime == null || ime.trim().isEmpty) return;
            final id = 'm${DateTime.now().millisecondsSinceEpoch}';
            _shrani(
              p.kopija(
                meniji: [
                  ...p.meniji,
                  MeniStikala(id: id, ime: ime.trim()),
                ],
              ),
            );
          },
          icon: const Icon(Icons.add),
          label: const Text('Nov meni'),
        ),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_s, Midi.aplikacija]),
    builder: (context, _) {
      final p = _p;
      if (p == null) return const Scaffold(body: SizedBox.shrink());
      final naslov = Theme.of(context).textTheme.titleSmall?.copyWith(color: barvaStikala);
      Widget glava(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(t, style: naslov),
      );
      return Scaffold(
        appBar: AppBar(
          title: Text(p.ime),
          actions: [
            IconButton(
              tooltip: 'Preimenuj',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final ime = await _vnos('Ime stikala', p.ime);
                if (ime != null && ime.trim().isNotEmpty) _shrani(p.kopija(ime: ime.trim()));
              },
            ),
            IconButton(
              tooltip: 'Izbriši profil',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final da = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text('Izbrišem profil ${p.ime}?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Ne')),
                      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Izbriši')),
                    ],
                  ),
                );
                if (da != true || !context.mounted) return;
                Navigator.pop(context);
                await _s.odstraniProfil(p.id);
              },
            ),
          ],
        ),
        body: ListView(
          children: [
            glava('Povezava'),
            _naprava(p),
            ..._napraveZaPovezavo(),
            glava('Gumbi'),
            ..._postavitev(p),
            glava('Nauči gumbe (pritisk in spust)'),
            ..._ucenje(p),
            glava('Časi'),
            _drsnik('Dolg pritisk po', p.dolgMs, 200, 1500, (v) => _shrani(p.kopija(dolgMs: v))),
            _drsnik('Dvojni pritisk v', p.dvojniMs, 150, 600, (v) => _shrani(p.kopija(dvojniMs: v))),
            _drsnik('Ponavljanje vsakih', p.ponoviMs, 80, 1000, (v) => _shrani(p.kopija(ponoviMs: v))),
            SwitchListTile(
              title: const Text('Samodejno nazaj v domači meni'),
              subtitle: const Text('Po nekaj sekundah brez pritiska (zgoraj odšteva črta).'),
              value: p.samodejnoDomov,
              onChanged: (v) => _shrani(p.kopija(samodejnoDomov: v)),
            ),
            if (p.samodejnoDomov)
              _drsnik('Nazaj domov po', p.domovSek, 2, 60, (v) => _shrani(p.kopija(domovSek: v)), enota: 's'),
            glava('Meniji'),
            ..._meniji(p),
            const SizedBox(height: 40),
          ],
        ),
      );
    },
  );
}

/// Urejanje menija: isti pogled kot spodaj, dotik polja odpre funkcijo.
class UrejanjeMenijaZaslon extends StatelessWidget {
  const UrejanjeMenijaZaslon({super.key, required this.baza, required this.profil, required this.meni});

  final Baza baza;
  final String profil;
  final String meni;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: NoznaStikala.aplikacija,
    builder: (context, _) {
      final s = NoznaStikala.aplikacija;
      final p = s.profili.where((x) => x.id == profil).firstOrNull;
      final m = p?.meni(meni);
      if (p == null || m == null) return const Scaffold(body: SizedBox.shrink());
      return Scaffold(
        appBar: AppBar(title: Text('${p.ime}: ${m.ime}')),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const Text('Dotakni se polja, da nastaviš njegovo funkcijo. Mostički zgoraj so pari gumbov.'),
            const SizedBox(height: 12),
            MrezaStikala(
              profil: p,
              meni: m,
              visina: 72,
              prazni: true,
              dotik: (mesto) async {
                final f = await showDialog<FunkcijaGumba>(
                  context: context,
                  builder: (_) => _UrejanjeFunkcije(baza: baza, profil: p, mesto: mesto, funkcija: m.gumbi[mesto]),
                );
                if (f == null) return;
                final gumbi = {...m.gumbi};
                if (f.prazna && f.ime.isEmpty) {
                  gumbi.remove(mesto);
                } else {
                  gumbi[mesto] = f;
                }
                await s.nastaviProfil(
                  p.kopija(meniji: [for (final x in p.meniji) x.id == m.id ? x.kopija(gumbi: gumbi) : x]),
                );
              },
            ),
            const SizedBox(height: 16),
            Text(
              'Ukazi so kot v makrih: ime ukaza ali makra, »XR …«, »FX ime gumba«, »LUCI …«, ločeni s »;«. '
              'Posebni: »STIKALO meni IME«, »STIKALO domov«, »STIKALO nazaj«, »DEJANJE …« (dejanja aplikacije, '
              'npr. naslednja pesem). Pri »Vsak drugi kratek pritisk« gumb preklaplja (vklop, izklop).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    },
  );
}

const _paleta = [
  0,
  0xFFE53935,
  0xFFEF6C00,
  0xFFFDD835,
  0xFF43A047,
  0xFF00ACC1,
  0xFF1E88E5,
  0xFF7E57C2,
  0xFFD81B60,
  0xFFE0E0E0,
  0xFF37474F,
];

class _UrejanjeFunkcije extends StatefulWidget {
  const _UrejanjeFunkcije({required this.baza, required this.profil, required this.mesto, this.funkcija});

  final Baza baza;
  final ProfilStikala profil;
  final String mesto;
  final FunkcijaGumba? funkcija;

  @override
  State<_UrejanjeFunkcije> createState() => _UrejanjeFunkcijeState();
}

class _UrejanjeFunkcijeState extends State<_UrejanjeFunkcije> {
  late final _ime = TextEditingController(text: widget.funkcija?.ime ?? '');
  late final _dolg = TextEditingController(text: widget.funkcija?.imeDolg ?? '');
  late int _barva = widget.funkcija?.barva ?? 0;
  late final _akcije = {
    for (final d in DogodekGumba.values) d: TextEditingController(text: widget.funkcija?.akcije[d] ?? ''),
  };
  late final _fokusi = {for (final d in DogodekGumba.values) d: FocusNode()};

  @override
  void dispose() {
    _ime.dispose();
    _dolg.dispose();
    for (final k in _akcije.values) {
      k.dispose();
    }
    for (final f in _fokusi.values) {
      f.dispose();
    }
    super.dispose();
  }

  List<String> get _predlogi {
    final k = widget.baza.midi;
    return [
      for (final m in widget.profil.meniji) 'STIKALO meni ${m.ime}',
      'STIKALO domov',
      'STIKALO nazaj',
      for (final d in DejanjeMidi.values) 'DEJANJE ${d.name}',
      'LUCI obraz L preklop',
      'LUCI obraz D preklop',
      'LUCI obraz vse preklop',
      'LUCI sredina',
      for (var i = 1; i <= ShranjeneLuci.mest; i++) 'LUCI poklici $i',
      for (final g in widget.baza.fx.gumbi)
        if (g.ime.trim().isNotEmpty) 'FX ${g.ime.trim()}',
      ...k.imena,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final mesto = widget.mesto.split('+').map((x) => '${int.parse(x) + 1}').join('+');
    final predlogi = _predlogi;
    return AlertDialog(
      title: Text('Gumb $mesto'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('funkcija-ime'),
                controller: _ime,
                decoration: const InputDecoration(labelText: 'Ime na gumbu'),
              ),
              TextField(
                controller: _dolg,
                decoration: const InputDecoration(labelText: 'Opis dolgega pritiska (manjša vrstica)'),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final b in _paleta)
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _barva = b),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: b == 0 ? Theme.of(context).colorScheme.surfaceContainerHighest : Color(b),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _barva == b ? Theme.of(context).colorScheme.onSurface : Colors.black26,
                            width: _barva == b ? 3 : 1,
                          ),
                        ),
                        child: b == 0 ? const Icon(Icons.block, size: 16) : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (final d in DogodekGumba.values)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: VnosPredlogi(
                    kontroler: _akcije[d]!,
                    fokus: _fokusi[d]!,
                    predlogi: predlogi,
                    vec: true,
                    ikona: (x) => x.startsWith('STIKALO') || x.startsWith('DEJANJE')
                        ? const Icon(Icons.gamepad_outlined, size: 18, color: barvaStikala)
                        : IkonaKoraka(korak: x, knjiznica: widget.baza.midi, velikost: 18),
                    polje: (context, k, f, vsi) => TextField(
                      key: ValueKey('funkcija-${d.name}'),
                      controller: k,
                      focusNode: f,
                      decoration: InputDecoration(isDense: true, labelText: d.oznaka, suffixIcon: vsi),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, const FunkcijaGumba()), child: const Text('Počisti')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
        FilledButton(
          key: const ValueKey('funkcija-shrani'),
          onPressed: () => Navigator.pop(
            context,
            FunkcijaGumba(
              ime: _ime.text.trim(),
              imeDolg: _dolg.text.trim(),
              barva: _barva,
              akcije: {
                for (final e in _akcije.entries)
                  if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
              },
            ),
          ),
          child: const Text('Shrani'),
        ),
      ],
    );
  }
}
