import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../glasba/glasba.dart';
import '../nastavitve.dart';
import '../uvodi.dart' show IzhodZvoka, Predvajanje;
import 'vrstica_nastavitve.dart';

/// Nastavitve → Glasba: predvajanje na tej napravi, izhod, mono, izenačena glasnost, crossfade in playliste.
class GlasbaNastavitveZaslon extends StatefulWidget {
  const GlasbaNastavitveZaslon({super.key});

  @override
  State<GlasbaNastavitveZaslon> createState() => _GlasbaNastavitveZaslonState();
}

class _GlasbaNastavitveZaslonState extends State<GlasbaNastavitveZaslon> {
  List<IzhodZvoka>? _izhodi;

  @override
  void initState() {
    super.initState();
    if (Glasba.aplikacija.mozno()) {
      Predvajanje.playback.izhodi().then((v) {
        if (mounted) setState(() => _izhodi = v);
      });
    }
  }

  Future<void> _shrani(List<Playlista> p) =>
      Nastavitve.aplikacija.nastaviGlasbaPlayliste(jsonEncode([for (final x in p) x.vJson()]));

  Future<void> _uredi(Playlista? p) async {
    final nova = await showDialog<Playlista>(
      context: context,
      builder: (_) => _UrediPlaylisto(
        playlista: p ?? Playlista(id: DateTime.now().millisecondsSinceEpoch.toString(), ime: ''),
      ),
    );
    if (nova == null) return;
    final vse = [...Glasba.aplikacija.playliste];
    final i = vse.indexWhere((x) => x.id == nova.id);
    if (i >= 0) {
      vse[i] = nova;
    } else {
      vse.add(nova);
    }
    await _shrani(vse);
    if (Glasba.aplikacija.playlista == null) Glasba.aplikacija.pripravi();
  }

  Future<void> _izbrisi(Playlista p) async {
    final da = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Izbrišem playlisto »${p.ime}«?'),
        content: const Text('Glasba v mapah ostane.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Prekliči')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Izbriši')),
        ],
      ),
    );
    if (da == true) await _shrani([...Glasba.aplikacija.playliste.where((x) => x.id != p.id)]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Glasba med pavzami')),
    body: ListenableBuilder(
      listenable: Listenable.merge([Nastavitve.aplikacija, Glasba.aplikacija]),
      builder: (context, _) {
        final n = Nastavitve.aplikacija;
        final g = Glasba.aplikacija;
        final mozno = g.mozno();
        final izhodi = _izhodi ?? const <IzhodZvoka>[];
        return ListView(
          children: [
            SwitchListTile(
              key: const ValueKey('glasba-tu'),
              title: const Text('Predvajaj glasbo na tej napravi'),
              subtitle: Text(
                mozno
                    ? 'Samo na računalniku, ki je priključen na mešalko. Druge naprave glasbo upravljajo prek vodje.'
                    : 'Ta naprava glasbe ne more predvajati (samo računalnik); upravljaš jo v oknu PAVZA / ŠPILEJ!!.',
              ),
              value: n.glasbaTu && mozno,
              onChanged: mozno ? n.nastaviGlasbaTu : null,
            ),
            if (mozno) ...[
              if (g.napaka != null)
                ListTile(
                  leading: const Icon(Icons.error_outline, color: Colors.redAccent),
                  title: const Text('Zadnja napaka predvajalnika'),
                  subtitle: SelectableText(g.napaka!),
                ),
              VrsticaNastavitve(
                title: const Text('Zvočni izhod'),
                trailing: DropdownButton<String>(
                  value: izhodi.any((i) => i.id == n.glasbaIzhod) ? n.glasbaIzhod : '',
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Privzeti')),
                    for (final i in izhodi)
                      DropdownMenuItem(
                        value: i.id,
                        child: SizedBox(width: 220, child: Text(i.ime, overflow: TextOverflow.ellipsis)),
                      ),
                  ],
                  onChanged: (v) => n.nastaviGlasbaIzhod(v ?? ''),
                ),
              ),
              SwitchListTile(
                title: const Text('Mono'),
                subtitle: const Text('Levi in desni kanal združena (glasba gre v en kanal mešalke)'),
                value: n.glasbaMono,
                onChanged: n.nastaviGlasbaMono,
              ),
              SwitchListTile(
                title: const Text('Izenačena glasnost'),
                subtitle: const Text(
                  'Po oznakah ReplayGain v datotekah: dodaš jih enkrat za vso mapo, npr. v programu '
                  'foobar2000 (ReplayGain → Scan per-file track gain) ali MP3Tag',
                ),
                value: n.glasbaIzenaci,
                onChanged: n.nastaviGlasbaIzenaci,
              ),
              VrsticaNastavitve(
                title: const Text('Fade ob predvajaj in pavza'),
                subtitle: const Text('Glasba se postopno začne in utihne; v makru izjema, npr. »GLASBA pavza 0s«'),
                trailing: DropdownButton<int>(
                  key: const ValueKey('glasba-fade'),
                  value: n.glasbaFade,
                  items: [
                    for (final ms in {0, 500, 1000, 2000, 3000, 5000, n.glasbaFade})
                      DropdownMenuItem(
                        value: ms,
                        child: Text(ms == 0 ? 'Brez' : '${ms / 1000} s'.replaceAll('.0 ', ' ')),
                      ),
                  ],
                  onChanged: (v) => n.nastaviGlasbaFade(v ?? 2000),
                ),
              ),
              VrsticaNastavitve(
                title: const Text('Crossfade (privzeto)'),
                subtitle: const Text('Naslednja pesem se začne pred koncem prejšnje'),
                trailing: DropdownButton<int>(
                  value: n.glasbaCrossfade,
                  items: [
                    for (final s in const [0, 2, 3, 4, 5, 6, 8, 10, 12, 15])
                      DropdownMenuItem(value: s, child: Text(s == 0 ? 'Brez' : '$s s')),
                  ],
                  onChanged: (v) => n.nastaviGlasbaCrossfade(v ?? 6),
                ),
              ),
              const Divider(),
              ListTile(
                title: const Text('Playliste'),
                subtitle: const Text('Vsaka je ena ali več map z glasbo na tem računalniku'),
                trailing: IconButton(
                  key: const ValueKey('glasba-dodaj'),
                  tooltip: 'Nova playlista',
                  icon: const Icon(Icons.add),
                  onPressed: () => _uredi(null),
                ),
              ),
              for (final p in g.playliste)
                ListTile(
                  key: ValueKey('playlista-${p.id}'),
                  leading: Icon(p.id == g.playlista ? Icons.queue_music : Icons.library_music_outlined),
                  title: Text(p.ime),
                  subtitle: Text(
                    '${p.nacin.ime}${p.shuffle ? ' · shuffle' : ''}'
                    '${p.nacin == NacinPlayliste.enaPesem ? '' : ' · crossfade ${p.crossfade ?? n.glasbaCrossfade} s'}\n'
                    '${p.mape.isEmpty ? 'Ni map' : p.mape.join('\n')}',
                  ),
                  isThreeLine: true,
                  onTap: () => _uredi(p),
                  trailing: IconButton(
                    tooltip: 'Izbriši',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _izbrisi(p),
                  ),
                ),
            ],
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Ukazi za glasbo v makrih (MIDI → Makri → Dodaj ukaz → Glasba), npr. pri PAVZI in ŠPILEJ!!:\n'
                '• GLASBA predvajaj / pavza / naslednja / prejsnja / stop\n'
                '• GLASBA glasnost 80 5s  (na 80 % v 5 s)\n'
                '• GLASBA glasnost 0 3s pavza  (utiša v 3 s, nato pavza)\n'
                '• GLASBA playlista Narodne\n'
                'Ročni ▶ vrne utišano glasbo na običajno glasnost. Ob playbacku pesmi glasba v 2 s utihne.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _UrediPlaylisto extends StatefulWidget {
  const _UrediPlaylisto({required this.playlista});

  final Playlista playlista;

  @override
  State<_UrediPlaylisto> createState() => _UrediPlaylistoState();
}

class _UrediPlaylistoState extends State<_UrediPlaylisto> {
  late final _ime = TextEditingController(text: widget.playlista.ime);
  late List<String> _mape = [...widget.playlista.mape];
  late bool _shuffle = widget.playlista.shuffle;
  late NacinPlayliste _nacin = widget.playlista.nacin;
  late int? _xf = widget.playlista.crossfade;
  int? _stevilo;

  @override
  void initState() {
    super.initState();
    _prestej();
  }

  @override
  void dispose() {
    _ime.dispose();
    super.dispose();
  }

  Future<void> _prestej() async {
    final n = (await Glasba.aplikacija.preberi(_mape)).length;
    if (mounted) setState(() => _stevilo = n);
  }

  Future<void> _dodajMapo() async {
    final m = await FilePicker.getDirectoryPath(dialogTitle: 'Mapa z glasbo');
    if (m == null || _mape.contains(m)) return;
    setState(() => _mape = [..._mape, m]);
    await _prestej();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.playlista.ime.isEmpty ? 'Nova playlista' : 'Playlista'),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('playlista-ime'),
              controller: _ime,
              autofocus: widget.playlista.ime.isEmpty,
              decoration: const InputDecoration(labelText: 'Ime (npr. Narodne, Zabavne, Namensko)'),
            ),
            const SizedBox(height: 12),
            Text('Mape${_stevilo == null ? '' : ' · $_stevilo pesmi'}', style: Theme.of(context).textTheme.labelLarge),
            for (final m in _mape)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.folder_outlined),
                title: Text(m),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    setState(() => _mape = [..._mape.where((x) => x != m)]);
                    _prestej();
                  },
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _dodajMapo,
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('Dodaj mapo'),
              ),
            ),
            DropdownButtonFormField<NacinPlayliste>(
              initialValue: _nacin,
              decoration: const InputDecoration(labelText: 'Predvajanje'),
              items: [for (final v in NacinPlayliste.values) DropdownMenuItem(value: v, child: Text(v.ime))],
              onChanged: (v) => setState(() => _nacin = v ?? _nacin),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Shuffle'),
              subtitle: const Text('Naključni vrstni red; pesem se ne ponovi, dokler ne gredo vse'),
              value: _shuffle,
              onChanged: (v) => setState(() => _shuffle = v),
            ),
            if (_nacin != NacinPlayliste.enaPesem)
              DropdownButtonFormField<int?>(
                initialValue: _xf,
                decoration: const InputDecoration(labelText: 'Crossfade'),
                items: [
                  DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Privzeto (${Nastavitve.aplikacija.glasbaCrossfade} s)'),
                  ),
                  for (final s in const [0, 2, 3, 4, 5, 6, 8, 10, 12, 15])
                    DropdownMenuItem<int?>(value: s, child: Text(s == 0 ? 'Brez' : '$s s')),
                ],
                onChanged: (v) => setState(() => _xf = v),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
      FilledButton(
        onPressed: () {
          final ime = _ime.text.trim();
          if (ime.isEmpty) return;
          Navigator.pop(
            context,
            Playlista(id: widget.playlista.id, ime: ime, mape: _mape, shuffle: _shuffle, nacin: _nacin, crossfade: _xf),
          );
        },
        child: const Text('Shrani'),
      ),
    ],
  );
}
