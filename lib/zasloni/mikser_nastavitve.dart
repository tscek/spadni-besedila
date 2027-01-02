import 'package:flutter/material.dart';

import '../api.dart';
import '../baza.dart';
import '../mikser/idca.dart';
import '../mikser/mikser.dart';
import '../mikser/pogled.dart';
import '../nastavitve.dart';
import 'midi_zaslon.dart' show izberiMidi;
import 'mikser_okno.dart' show imePogleda;
import 'sestavi_xr.dart';
import 'vrstica_nastavitve.dart';

/// Nastavitve → Mešalka XR18: naslov IP (na vodji), moj AUX, trakovi v oknu, virtualni DCA-ji in ukazi XR.
class MikserNastavitveZaslon extends StatefulWidget {
  const MikserNastavitveZaslon({super.key, this.baza, this.api});

  /// Za osebni intercom člana (brez baze velja nastavitev naprave).
  final Baza? baza;
  final Api? api;

  @override
  State<MikserNastavitveZaslon> createState() => _MikserNastavitveZaslonState();
}

class _MikserNastavitveZaslonState extends State<MikserNastavitveZaslon> {
  late final _ip = TextEditingController(text: Nastavitve.aplikacija.mikserIp);

  @override
  void dispose() {
    _ip.dispose();
    super.dispose();
  }

  Future<void> _urediSkupino(int? i) async {
    final n = Nastavitve.aplikacija;
    final m = Mikser.aplikacija;
    final zacetna = i == null ? const Idca(ime: '') : n.mikserSkupine[i];
    final ime = TextEditingController(text: zacetna.ime);
    var cilj = zacetna.cilj;
    final trakovi = {...zacetna.trakovi};
    final shrani = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, osvezi) => AlertDialog(
          title: Text(i == null ? 'Nov iDCA' : 'iDCA ${i + 1}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    key: const ValueKey('idca-ime'),
                    controller: ime,
                    decoration: const InputDecoration(labelText: 'Ime (npr. Lider vokal)'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: cilj,
                    decoration: const InputDecoration(labelText: 'Premika'),
                    items: [
                      const DropdownMenuItem(value: 'lr', child: Text('Glavni fejder (ozvočenje)')),
                      for (var a = 1; a <= 6; a++)
                        DropdownMenuItem(value: 'aux$a', child: Text('Pošiljanje na ${m.ime(Trak.aux(a))}')),
                    ],
                    onChanged: (v) => osvezi(() => cilj = v ?? 'lr'),
                  ),
                  const SizedBox(height: 12),
                  const Text('Trakovi'),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in Trak.viri)
                        FilterChip(
                          key: ValueKey('idca-trak-${t.id}'),
                          label: Text(m.ime(t)),
                          selected: trakovi.contains(t.id),
                          onSelected: (da) => osvezi(() => da ? trakovi.add(t.id) : trakovi.remove(t.id)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Prekliči')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Shrani')),
          ],
        ),
      ),
    );
    if (shrani != true) return;
    final nova = Idca(
      ime: ime.text.trim(),
      cilj: cilj,
      trakovi: [
        for (final t in Trak.viri)
          if (trakovi.contains(t.id)) t.id,
      ],
    );
    final s = [...n.mikserSkupine];
    if (i == null) {
      s.add(nova);
      // Nov iDCA se pokaže na začetku privzetega zavihka za njegov mix.
      final id = 'idca${s.length}';
      await n.nastaviMikserPoglede([
        for (final p in n.mikserPogledi) p.privzet && p.aux == nova.aux ? p.kopija(trakovi: [id, ...p.trakovi]) : p,
      ]);
    } else {
      s[i] = nova;
    }
    await n.nastaviMikserSkupine(s);
    Mikser.aplikacija.objavi();
  }

  Future<void> _izbrisiSkupino(int i) async {
    final n = Nastavitve.aplikacija;
    await n.nastaviMikserSkupine([...n.mikserSkupine]..removeAt(i));
    // Zavihki: izbrisani iDCA gre ven, poznejši se preštevilčijo.
    await n.nastaviMikserPoglede([
      for (final p in n.mikserPogledi)
        p.kopija(
          trakovi: [
            for (final id in p.trakovi)
              if (PogledMikserja.stIdca(id) case final st?)
                if (st == i + 1) ...[] else if (st > i + 1) 'idca${st - 1}' else id
              else
                id,
          ],
        ),
    ]);
    Mikser.aplikacija.idca.remove(i + 1);
    Mikser.aplikacija.objavi();
  }

  Future<void> _urediPogled(PogledMikserja? p) => urediPogledMikserja(context, p);

  /// Intercom je osebna nastavitev člana (velja na vseh njegovih napravah).
  Future<void> _intercom(String z) async {
    final b = widget.baza;
    if (b != null) {
      await b.shraniMojoNastavitev(widget.api, Mikser.kljucIntercoma, z);
    } else {
      await Nastavitve.aplikacija.nastaviIntercomUkazi(z);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mešalka XR18')),
    body: ListenableBuilder(
      listenable: Listenable.merge([Nastavitve.aplikacija, Mikser.aplikacija]),
      builder: (context, _) {
        final n = Nastavitve.aplikacija;
        final m = Mikser.aplikacija;
        final tema = Theme.of(context);
        return ListView(
          children: [
            ListTile(
              leading: Icon(Icons.circle, color: m.povezan ? Colors.green : Colors.orange),
              title: Text(
                m.povezan
                    ? (m.neposredno ? 'Povezano z mešalko' : 'Povezano prek vodje')
                    : (m.napaka ?? 'Ni povezave z mešalko'),
              ),
              subtitle: const Text(
                'Mešalko upravlja vodja (npr. PC); druge naprave pošiljajo spremembe vodji. '
                'Naprava in mešalka morata biti v istem omrežju.',
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('mikser-ip'),
                      controller: _ip,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Naslov IP mešalke (samo na vodji)',
                        hintText: 'npr. 192.168.1.50',
                      ),
                      onSubmitted: n.nastaviMikserIp,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('mikser-ip-shrani'),
                    onPressed: () => n.nastaviMikserIp(_ip.text),
                    child: const Text('Shrani'),
                  ),
                ],
              ),
            ),
            SwitchListTile(
              key: const ValueKey('mikser-tu'),
              title: const Text('Mešalka iz te naprave'),
              subtitle: const Text('Rezerva: ta naprava upravlja mešalko tudi, ko na špilu sledi vodji'),
              value: n.mikserTu,
              onChanged: n.nastaviMikserTu,
            ),
            const Divider(),
            VrsticaNastavitve(
              title: const Text('Čas prehoda v ukazih XR'),
              subtitle: const Text(
                'Fejderji, pošiljanja, gain in iDCA iz makrov se premikajo postopno. '
                'Izjema v ukazu: na koncu dodaj npr. 0s (takoj) ali 3s.',
              ),
              trailing: DropdownButton<int>(
                key: const ValueKey('mikser-prehod'),
                value: const [0, 500, 1000, 2000, 3000, 5000].contains(n.mikserPrehod) ? n.mikserPrehod : 1000,
                items: [
                  for (final ms in const [0, 500, 1000, 2000, 3000, 5000])
                    DropdownMenuItem(
                      value: ms,
                      child: Text(
                        ms == 0 ? 'Takoj' : '${(ms / 1000).toString().replaceAll('.0', '').replaceAll('.', ',')} s',
                      ),
                    ),
                ],
                onChanged: (v) => n.nastaviMikserPrehod(v ?? 1000),
              ),
            ),
            const Divider(),
            ListTile(
              title: const Text('Moj intercom'),
              subtitle: const Text(
                'Makro, ki se izvede ob vklopu (nožno stikalo, tipka ali gesta, nastavljiva v Nastavitve → Geste). '
                'Ob izklopu se vse vrne na prejšnje vrednosti, ob ŠPILEJ!! pa se intercom izklopi sam. ',
              ),
            ),
            ListTile(
              key: const ValueKey('mikser-intercom'),
              leading: const Icon(Icons.record_voice_over),
              title: Text(m.intercomZapis().isEmpty ? 'Ni nastavljeno' : m.intercomZapis()),
              subtitle: const Text('Makro ali ukaz; makre urejaš v MIDI → Makri, skupaj z MIDI in FX'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.intercomZapis().isNotEmpty)
                    IconButton(tooltip: 'Počisti', icon: const Icon(Icons.close), onPressed: () => _intercom('')),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: () async {
                final b = widget.baza;
                final z = b == null ? await sestaviXr(context) : await izberiMidi(context, b.midi);
                if (z != null) await _intercom(z);
              },
            ),
            const SizedBox(height: 8),
            const Divider(),
            ListTile(
              title: const Text('Zavihki v oknu mešalke'),
              subtitle: const Text(
                'Kljukica = zavihek je viden. Vrstni red spremeniš z vlečenjem, trakove in njihov vrstni red '
                'pa z dotikom zavihka. Okno se odpre na prvem vidnem zavihku.',
              ),
              trailing: IconButton(
                key: const ValueKey('pogled-dodaj'),
                tooltip: 'Nov zavihek',
                icon: const Icon(Icons.add),
                onPressed: () => _urediPogled(null),
              ),
            ),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (od, na) {
                final l = [...n.mikserPogledi];
                l.insert(na, l.removeAt(od));
                n.nastaviMikserPoglede(l);
              },
              children: [
                for (final (i, p) in n.mikserPogledi.indexed)
                  ListTile(
                    key: ValueKey('pogled-${p.id}'),
                    leading: Checkbox(
                      key: ValueKey('pogled-viden-${p.id}'),
                      value: p.viden,
                      onChanged: (v) => n.nastaviMikserPoglede([
                        for (final x in n.mikserPogledi) x.id == p.id ? x.kopija(viden: v ?? true) : x,
                      ]),
                    ),
                    title: Text(imePogleda(p)),
                    subtitle: Text(
                      '${p.aux == 0 ? 'LR' : 'AUX ${p.aux}'} · ${p.trakovi.length} trakov',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _urediPogled(p),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!p.privzet)
                          IconButton(
                            tooltip: 'Izbriši zavihek',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => n.nastaviMikserPoglede([
                              for (final x in n.mikserPogledi)
                                if (x.id != p.id) x,
                            ]),
                          ),
                        ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                      ],
                    ),
                  ),
              ],
            ),
            VrsticaNastavitve(
              title: const Text('Širina trakov'),
              subtitle: const Text('Fit: vsi trakovi zavihka na zaslon, naj jih bo 1 ali 16'),
              trailing: DropdownButton<int>(
                key: const ValueKey('mikser-sirina'),
                value: const [0, -1, 4, 6, 8, 12, 16].contains(n.mikserSirina) ? n.mikserSirina : 0,
                items: [
                  for (final v in const [0, -1, 4, 6, 8, 12, 16])
                    DropdownMenuItem(
                      value: v,
                      child: Text(switch (v) {
                        0 => 'Običajna',
                        -1 => 'Fit (vsi)',
                        _ => '$v na zaslon',
                      }),
                    ),
                ],
                onChanged: (v) => n.nastaviMikserSirino(v ?? 0),
              ),
            ),
            const SizedBox(height: 8),
            const Divider(),
            ListTile(
              title: const Text('Virtualni DCA (iDCA)'),
              subtitle: const Text(
                'En fejder premakne več trakov za enako število dB, M utiša vse. Trak ob robu (−∞, +10 dB) ohrani razmerje do drugih, '
                'ko gre iDCA nazaj. Na 0 ga vrneš z makrom ob odprtju ali zaprtju pesmi (XR idca all 0). '
                'Nastavi jih na napravi, ki upravlja mešalko.',
              ),
              trailing: IconButton(
                key: const ValueKey('idca-dodaj'),
                tooltip: 'Dodaj iDCA',
                icon: const Icon(Icons.add),
                onPressed: () => _urediSkupino(null),
              ),
            ),
            for (var i = 0; i < n.mikserSkupine.length; i++)
              ListTile(
                key: ValueKey('idca-$i'),
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text(n.mikserSkupine[i].ime.isEmpty ? 'iDCA ${i + 1}' : n.mikserSkupine[i].ime),
                subtitle: Text(
                  '${n.mikserSkupine[i].aux == 0 ? 'LR' : 'AUX ${n.mikserSkupine[i].aux}'}: '
                  '${n.mikserSkupine[i].trakovi.map((id) => Trak.zId(id)).nonNulls.map(m.ime).join(', ')}',
                ),
                onTap: () => _urediSkupino(i),
                trailing: IconButton(
                  tooltip: 'Izbriši',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _izbrisiSkupino(i),
                ),
              ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Ukazi za mešalko v makrih, gumbih, nožnem stikalu in gumbih PAVZA / ŠPILEJ!! (ločeni s ;):\n'
                '• XR mute 5 on / off / preklopi  (kanali: 1, 1-4, 1,3,7, in = AUX vhod, fx1–fx4, fxs1–fxs4 = FX send, aux1–aux6, lr)\n'
                '• XR mix 3 off  (mix on: ali gre kanal v ozvočenje)\n'
                '• XR fader 4 -10  (dB; -inf = čisto dol; -=10 ali +=5 = relativno)\n'
                '• XR gain 1 +=5  (gain kanala; pazi, vpliva na vse mixe)\n'
                '• XR send 2 aux1 -5  (pošiljanje kanala 2 na AUX 1)\n'
                '• XR idca 1 3  (iDCA 1 dvigni za 3 dB; 0 = nazaj)\n'
                '• XR idca all 0  (vsi iDCA nazaj na 0)\n'
                '• XR /ch/01/mix/on 0  (neposreden ukaz OSC)\n'
                'Na koncu ukaza lahko dodaš čas prehoda, npr. XR fader 3 -inf 0s (takoj) ali 3s.',
                style: tema.textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Urejanje zavihka: ime, mix (LR ali AUX) in trakovi v vrstnem redu (vlečenje), dodajanje z dotikom.
/// Uredi zavihek mešalke ([p] null = nov zavihek) in ga shrani; vrne id shranjenega (null = preklicano ali izbrisano).
Future<String?> urediPogledMikserja(BuildContext context, PogledMikserja? p) async {
  final r = await Navigator.push<(PogledMikserja, bool)>(
    context,
    MaterialPageRoute(
      builder: (_) => UrediPogledMikserja(
        zacetni: p ?? PogledMikserja(id: 'p${DateTime.now().millisecondsSinceEpoch}', ime: 'Nov zavihek'),
      ),
    ),
  );
  if (r == null) return null;
  final (nov, izbrisi) = r;
  final n = Nastavitve.aplikacija;
  if (izbrisi) {
    await n.nastaviMikserPoglede([
      for (final x in n.mikserPogledi)
        if (x.id != nov.id) x,
    ]);
    return null;
  }
  final obstaja = n.mikserPogledi.any((x) => x.id == nov.id);
  await n.nastaviMikserPoglede(
    obstaja ? [for (final x in n.mikserPogledi) x.id == nov.id ? nov : x] : [...n.mikserPogledi, nov],
  );
  return nov.id;
}

class UrediPogledMikserja extends StatefulWidget {
  const UrediPogledMikserja({super.key, required this.zacetni});

  final PogledMikserja zacetni;

  @override
  State<UrediPogledMikserja> createState() => _UrediPogledMikserjaState();
}

class _UrediPogledMikserjaState extends State<UrediPogledMikserja> {
  late final _ime = TextEditingController(text: widget.zacetni.ime);
  late int _aux = widget.zacetni.aux;
  late final List<String> _trakovi = [...widget.zacetni.trakovi];

  @override
  void dispose() {
    _ime.dispose();
    super.dispose();
  }

  /// Vsi trakovi, ki jih lahko daš v zavihek: iDCA, kanali, AUX vhod, FX povratki, FX send, AUX-i in LR.
  List<String> get _mozni => [
    for (var i = 1; i <= Mikser.aplikacija.skupine.length; i++) 'idca$i',
    for (final t in Trak.vsi) t.id,
  ];

  String _imeTraku(String id) {
    final m = Mikser.aplikacija;
    if (PogledMikserja.stIdca(id) case final st?) {
      final s = st <= m.skupine.length ? m.skupine[st - 1].ime : '';
      return s.isEmpty ? 'iDCA $st' : 'iDCA $s';
    }
    final t = Trak.zId(id);
    if (t == null) return id;
    final ime = m.ime(t);
    return switch (t.vrsta) {
      VrstaTraku.aux || VrstaTraku.lr || VrstaTraku.fxSend => '$ime (master)',
      VrstaTraku.dca => '$ime (DCA mize)',
      _ => ime,
    };
  }

  @override
  Widget build(BuildContext context) {
    final m = Mikser.aplikacija;
    final ostali = [
      for (final id in _mozni)
        if (!_trakovi.contains(id)) id,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Zavihek mešalke'),
        actions: [
          if (!widget.zacetni.privzet && Nastavitve.aplikacija.mikserPogledi.any((x) => x.id == widget.zacetni.id))
            IconButton(
              key: const ValueKey('pogled-izbrisi'),
              tooltip: 'Izbriši zavihek',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => Navigator.pop(context, (widget.zacetni, true)),
            ),
          TextButton(
            key: const ValueKey('pogled-shrani'),
            onPressed: () => Navigator.pop(context, (
              widget.zacetni.kopija(ime: _ime.text.trim(), aux: _aux, trakovi: List.of(_trakovi)),
              false,
            )),
            child: const Text('Shrani'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const ValueKey('pogled-ime'),
            controller: _ime,
            decoration: InputDecoration(
              labelText: 'Ime',
              hintText: widget.zacetni.privzet
                  ? 'prazno = ${_aux == 0 ? 'LR' : m.ime(Trak.aux(_aux))}'
                  : 'npr. Urgentno',
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: const ValueKey('pogled-aux'),
            initialValue: _aux,
            decoration: const InputDecoration(labelText: 'Fejderji kanalov kažejo'),
            items: [
              const DropdownMenuItem(value: 0, child: Text('Glavni mix (LR)')),
              for (var a = 1; a <= 6; a++)
                DropdownMenuItem(value: a, child: Text('Pošiljanje na ${m.ime(Trak.aux(a))}')),
            ],
            onChanged: widget.zacetni.privzet ? null : (v) => setState(() => _aux = v ?? 0),
          ),
          const SizedBox(height: 16),
          Text('Trakovi v zavihku (povleci za vrstni red)', style: Theme.of(context).textTheme.titleSmall),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (od, na) => setState(() => _trakovi.insert(na, _trakovi.removeAt(od))),
            children: [
              for (final (i, id) in _trakovi.indexed)
                ListTile(
                  key: ValueKey('pogled-trak-$id'),
                  dense: true,
                  title: Text(_imeTraku(id)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: ValueKey('pogled-odstrani-$id'),
                        tooltip: 'Odstrani',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => setState(() => _trakovi.remove(id)),
                      ),
                      ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Dodaj trak', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final id in ostali)
                ActionChip(
                  key: ValueKey('pogled-dodaj-$id'),
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text(_imeTraku(id)),
                  onPressed: () => setState(() => _trakovi.add(id)),
                ),
              // Nov virtualni DCA: nastavitve mešalke, nato je med trakovi za dodajanje.
              ActionChip(
                key: const ValueKey('pogled-nov-idca'),
                avatar: const Icon(Icons.tune, size: 16),
                label: const Text('Nov iDCA …'),
                onPressed: () async {
                  final prej = Mikser.aplikacija.skupine.length;
                  await Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const MikserNastavitveZaslon()));
                  if (!mounted) return;
                  final zdaj = Mikser.aplikacija.skupine.length;
                  setState(() {
                    for (var i = prej + 1; i <= zdaj; i++) {
                      if (!_trakovi.contains('idca$i')) _trakovi.insert(0, 'idca$i');
                    }
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
