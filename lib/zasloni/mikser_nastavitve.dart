import 'package:flutter/material.dart';

import '../api.dart';
import '../baza.dart';
import '../mikser/idca.dart';
import '../mikser/mikser.dart';
import '../nastavitve.dart';
import 'midi_zaslon.dart' show izberiMidi;
import 'sestavi_xr.dart';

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
    } else {
      s[i] = nova;
    }
    await n.nastaviMikserSkupine(s);
    Mikser.aplikacija.objavi();
  }

  Future<void> _izbrisiSkupino(int i) async {
    final n = Nastavitve.aplikacija;
    await n.nastaviMikserSkupine([...n.mikserSkupine]..removeAt(i));
    Mikser.aplikacija.idca.remove(i + 1);
    Mikser.aplikacija.objavi();
  }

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
        final izbrani = n.mikserTrakovi.toSet();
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
            ListTile(
              title: const Text('Moj AUX (in-ear)'),
              subtitle: const Text('Okno mešalke se odpre v tem pogledu'),
              trailing: DropdownButton<int>(
                key: const ValueKey('mikser-moj-aux'),
                value: n.mikserAux,
                items: [
                  const DropdownMenuItem(value: 0, child: Text('LR (glavni)')),
                  for (var a = 1; a <= 6; a++) DropdownMenuItem(value: a, child: Text(m.ime(Trak.aux(a)))),
                ],
                onChanged: (v) => n.nastaviMikserAux(v ?? 0),
              ),
            ),
            SwitchListTile(
              key: const ValueKey('mikser-samo-aux'),
              title: const Text('Samo moj AUX'),
              subtitle: const Text('V oknu nastavljam samo svoje slušalke (brez LR in drugih AUX-ov)'),
              value: n.mikserSamoAux,
              onChanged: n.mikserAux == 0 ? null : n.nastaviMikserSamoAux,
            ),
            ListTile(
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
              title: const Text('Trakovi v oknu'),
              subtitle: Text(izbrani.isEmpty ? 'Vsi (izberi, če želiš samo nekatere)' : '${izbrani.length} izbranih'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in Trak.viri)
                    FilterChip(
                      key: ValueKey('mikser-trak-${t.id}'),
                      label: Text(m.ime(t)),
                      selected: izbrani.contains(t.id),
                      onSelected: (da) => n.nastaviMikserTrakove([
                        for (final x in Trak.viri)
                          if (x == t ? da : izbrani.contains(x.id)) x.id,
                      ]),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            const Divider(),
            ListTile(
              title: const Text('Virtualni DCA (iDCA)'),
              subtitle: const Text(
                'En fejder premakne več trakov za enako število dB. Na 0 ga vrneš z makrom ob odprtju ali zaprtju pesmi (XR idca all 0). '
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
                '• XR mute 5 on / off / preklopi  (kanali: 1, 1-4, 1,3,7, in = AUX vhod, fx1–fx4, aux1–aux6, lr)\n'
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
