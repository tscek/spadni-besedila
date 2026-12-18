import 'package:flutter/material.dart';

import '../api.dart';
import '../baza.dart';
import '../models.dart';
import '../filtri.dart';
import '../nastavitve.dart';
import 'iskalnik_pesmi.dart';
import 'oznake.dart';
import 'pesem_zaslon.dart';
import 'urejanje_pesmi.dart';

/// Nova setlista ali urejanje obstoječe. Ob shranjevanju vrne [Setlista], ob brisanju null.
class UrejanjeSetlisteZaslon extends StatefulWidget {
  const UrejanjeSetlisteZaslon({
    super.key,
    required this.baza,
    required this.api,
    this.setlista,
    this.mapa,
    this.zacetnePesmi = const [],
    this.zacetnoIme = '',
    this.kopija,
  });

  final Baza baza;
  final Api api;
  final Setlista? setlista;

  /// Mapa nove playliste (obstoječa ostane v svoji).
  final String? mapa;

  /// Nova playlista z že izbranimi pesmimi (npr. iz čakalne vrste ali odigranih pesmi).
  final List<String> zacetnePesmi;
  final String zacetnoIme;

  /// Nova playlista kot kopija te: iste pesmi z opombami, mapa, skupina in opombe; ime »(kopija)«, brez datuma.
  final Setlista? kopija;

  @override
  State<UrejanjeSetlisteZaslon> createState() => _UrejanjeSetlisteZaslonState();
}

class _Vnos {
  _Vnos(this.pesem, [this.opomba = '']);
  final Pesem pesem;
  String opomba;
}

class _UrejanjeSetlisteZaslonState extends State<UrejanjeSetlisteZaslon> with OdprtoUrejanje {
  late final _ime = TextEditingController(
    text: widget.setlista?.ime ?? (widget.kopija != null ? '${widget.kopija!.ime} (kopija)' : widget.zacetnoIme),
  )..addListener(_spremenjeno);
  late final _opombe = TextEditingController(text: (widget.setlista ?? widget.kopija)?.opombe ?? '')
    ..addListener(_spremenjeno);
  late DateTime? _datum = widget.setlista?.datum;
  late String _skupina =
      widget.setlista?.skupina ??
      // Kopija ostane v skupini originala, če jo član ureja.
      (widget.baza.urednikSkupine.contains(widget.kopija?.skupina) ? widget.kopija!.skupina : null) ??
      (widget.baza.urednikSkupine.isNotEmpty ? widget.baza.urednikSkupine.first : '');
  late final List<_Vnos> _pesmi = [
    for (final v in widget.baza.pesmiSetlist[(widget.setlista ?? widget.kopija)?.id] ?? const <SetlistaPesem>[])
      if (widget.baza.pesem(v.pesem) case final p?) _Vnos(p, v.opomba),
    if (widget.setlista == null)
      for (final id in widget.zacetnePesmi)
        if (widget.baza.pesem(id) case final p?) _Vnos(p),
  ];
  late bool _spremembe = widget.setlista == null && (widget.zacetnePesmi.isNotEmpty || widget.kopija != null);
  bool _shranjujem = false;

  /// Mapa playliste; pri izbiri pesmi so najprej pesmi iz nje.
  late String? _mapa = switch (widget.setlista ?? widget.kopija) {
    final s? => s.mapa.isEmpty ? null : s.mapa,
    null => widget.mapa,
  };

  void _spremenjeno() {
    if (!_spremembe) setState(() => _spremembe = true);
  }

  @override
  void dispose() {
    _ime.dispose();
    _opombe.dispose();
    super.dispose();
  }

  void _dodaj(Pesem p) => setState(() {
    _pesmi.add(_Vnos(p));
    _spremembe = true;
  });

  Future<void> _izberi() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _IzbiraPesmi(
          baza: widget.baza,
          mapa: _mapa,
          izbrane: {for (final v in _pesmi) v.pesem.id},
          onIzbrana: _dodaj,
          api: widget.api,
        ),
      ),
    );
  }

  Future<void> _opomba(_Vnos v) async {
    final c = TextEditingController(text: v.opomba);
    final nova = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(v.pesem.naslov),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Opomba (npr. brez uvoda, 2x refren)'),
          onSubmitted: (s) => Navigator.pop(context, s),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
          TextButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('V redu')),
        ],
      ),
    );
    c.dispose();
    if (nova != null) {
      setState(() {
        v.opomba = nova.trim();
        _spremembe = true;
      });
    }
  }

  Future<void> _izberiDatum() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _datum ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) {
      setState(() {
        _datum = d;
        _spremembe = true;
      });
    }
  }

  Future<void> _shrani() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_ime.text.trim().isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Setlista mora imeti ime.')));
      return;
    }
    setState(() => _shranjujem = true);
    try {
      final s = await widget.baza.shraniSetlisto(
        widget.api,
        {
          if (widget.setlista != null) 'ID': widget.setlista!.id,
          'Ime': _ime.text.trim(),
          'Datum': _datum == null ? '' : datumIso(_datum!),
          'Opombe': _opombe.text.trim(),
          'Skupina': _skupina,
          'Mapa': _mapa ?? '',
        },
        [for (final v in _pesmi) (pesem: v.pesem.id, opomba: v.opomba)],
      );
      if (mounted) Navigator.pop(context, s);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Shranjevanje ni uspelo: $e')));
      if (mounted) setState(() => _shranjujem = false);
    }
  }

  Future<void> _izbrisi() async {
    final da = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Izbriši setlisto?'),
        content: const Text('Setlista bo izbrisana za vse člane. Pesmi ostanejo v repertoarju.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Prekliči')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Izbriši')),
        ],
      ),
    );
    if (!(da ?? false) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _shranjujem = true);
    try {
      await widget.baza.izbrisiSetlisto(widget.api, widget.setlista!.id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Brisanje ni uspelo: $e')));
      if (mounted) setState(() => _shranjujem = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mojeSkupine = widget.baza.skupine.where((s) => widget.baza.urednikSkupine.contains(s.id)).toList();
    return PopScope(
      canPop: !_spremembe || _shranjujem,
      onPopInvokedWithResult: (umaknjen, _) async {
        if (umaknjen) return;
        final navigator = Navigator.of(context);
        if (await potrdiOdhod(context)) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.setlista == null ? 'Nova playlista' : 'Uredi playlisto'),
          actions: [
            if (widget.setlista != null && !_shranjujem)
              IconButton(tooltip: 'Izbriši playlisto', icon: const Icon(Icons.delete_outline), onPressed: _izbrisi),
            _shranjujem
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : TextButton.icon(onPressed: _shrani, icon: const Icon(Icons.save), label: const Text('Shrani')),
          ],
        ),
        body: ReorderableListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          header: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _ime,
                  decoration: const InputDecoration(labelText: 'Ime (npr. Poroka Novak)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _izberiDatum,
                        icon: const Icon(Icons.event),
                        label: Text(_datum == null ? 'Datum' : datumBesedilo(_datum!)),
                      ),
                    ),
                    if (mojeSkupine.length > 1) ...[
                      const SizedBox(width: 12),
                      DropdownButton<String>(
                        value: mojeSkupine.any((s) => s.id == _skupina) ? _skupina : null,
                        items: [for (final s in mojeSkupine) DropdownMenuItem(value: s.id, child: Text(s.ime))],
                        onChanged: (v) => setState(() {
                          _skupina = v!;
                          _spremembe = true;
                        }),
                      ),
                    ],
                  ],
                ),
                if (widget.baza.mape.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: _mapa,
                    decoration: const InputDecoration(labelText: 'Mapa', border: OutlineInputBorder()),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Brez mape (samo pod Vse)')),
                      for (final m in widget.baza.mape) DropdownMenuItem(value: m.id, child: Text(m.ime)),
                    ],
                    onChanged: (v) => setState(() {
                      _mapa = v;
                      _spremembe = true;
                    }),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _opombe,
                  decoration: const InputDecoration(labelText: 'Opombe', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 20),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('dodaj-pesmi'),
                    onPressed: _izberi,
                    icon: const Icon(Icons.search),
                    label: const Text('Dodaj pesmi'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _pesmi.isEmpty ? 'Ni še pesmi.' : '${_pesmi.length} pesmi. Vrstni red spremeniš z vlečenjem.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          itemCount: _pesmi.length,
          onReorderItem: (staro, novo) => setState(() {
            _pesmi.insert(novo, _pesmi.removeAt(staro));
            _spremembe = true;
          }),
          itemBuilder: (context, i) {
            final v = _pesmi[i];
            // Isti podatki kot na seznamu pesmi; opomba playliste nad njimi.
            final d = podatkiVrsticePesmi(context, widget.baza, v.pesem, pred: v.opomba);
            return ListTile(
              key: ObjectKey(v),
              leading: SizedBox(width: 28, child: Text('${i + 1}.', textAlign: TextAlign.right)),
              title: NaslovZOznakami(pesem: v.pesem),
              subtitle: d.podnaslov,
              onTap: () => _opomba(v),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  d.zadaj,
                  IconButton(
                    tooltip: 'Odstrani',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      _pesmi.removeAt(i);
                      _spremembe = true;
                    }),
                  ),
                  ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                ],
              ),
            );
          },
          buildDefaultDragHandles: false,
        ),
      ),
    );
  }
}

/// Iskanje in dodajanje pesmi v setlisto; ostane odprto za več pesmi.
/// Vrstice imajo iste podatke kot seznam pesmi, z razvrščanjem in hitrimi filtri kot v mapi.
class _IzbiraPesmi extends StatefulWidget {
  const _IzbiraPesmi({required this.baza, required this.izbrane, required this.onIzbrana, this.mapa, this.api});

  final Baza baza;

  /// Prikazane so pesmi iz te mape (null: vse).
  final String? mapa;
  final Set<String> izbrane;
  final void Function(Pesem) onIzbrana;
  final Api? api;

  @override
  State<_IzbiraPesmi> createState() => _IzbiraPesmiState();
}

class _IzbiraPesmiState extends State<_IzbiraPesmi> {
  final _iskanje = TextEditingController();
  IzbraniFiltri _izbrani = const {};

  /// Isti ključ kot na seznamu pesmi: razvrščanje in filtri so skupni z mapo.
  String get _kljuc => widget.mapa ?? PesemZaslon.vse;

  @override
  void dispose() {
    _iskanje.dispose();
    super.dispose();
  }

  Widget _razvrscanje() {
    final n = Nastavitve.aplikacija;
    final (izbrano, padajoce) = n.razvrscanjeMape(_kljuc);
    return PopupMenuButton<PoljePesmi>(
      key: const ValueKey('izbira-razvrsti'),
      tooltip: 'Razvrsti',
      icon: const Icon(Icons.sort),
      onSelected: (polje) => n.nastaviRazvrscanje(polje, polje == izbrano && !padajoce, mapa: _kljuc),
      itemBuilder: (_) => [
        for (final polje in PoljePesmi.values)
          CheckedPopupMenuItem(
            value: polje,
            checked: polje == izbrano,
            child: Text(
              '${polje == PoljePesmi.koda ? 'Vrstni red v bazi' : polje.ime}'
              '${polje == izbrano ? ' ${padajoce ? '↓' : '↑'}' : ''}',
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final baza = widget.baza;
    return ListenableBuilder(
      listenable: Listenable.merge([Nastavitve.aplikacija, baza]),
      builder: (context, _) {
        final vMapi = baza.pesmiMape(widget.mapa);
        final (polje, padajoce) = Nastavitve.aplikacija.razvrscanjeMape(_kljuc);
        final zadetki = vMapi.where((p) => ustrezaFiltrom(p, _izbrani, baza) && p.ustreza(_iskanje.text)).toList()
          ..sort((a, b) => padajoce ? polje.primerjaj(b, a) : polje.primerjaj(a, b));
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _iskanje,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Išči po kodi, naslovu ali izvajalcu',
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: IconButton(
                          tooltip: 'Končano',
                          icon: const Icon(Icons.check),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    ),
                  ),
                  _razvrscanje(),
                ],
              ),
            ),
            if (vMapi.isNotEmpty)
              HitriFiltri(
                baza: baza,
                pesmi: vMapi,
                mapa: _kljuc,
                api: () => widget.api,
                izbrani: _izbrani,
                vse: true,
                vednoGumb: false,
                spremeni: (i) => setState(() => _izbrani = i),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: zadetki.length,
                itemBuilder: (context, i) {
                  final p = zadetki[i];
                  final dodana = widget.izbrane.contains(p.id);
                  final d = podatkiVrsticePesmi(context, baza, p);
                  return ListTile(
                    key: ValueKey('izbira-${p.id}'),
                    title: NaslovZOznakami(pesem: p),
                    subtitle: d.podnaslov,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [d.zadaj, Icon(dodana ? Icons.check_circle : Icons.add_circle_outline)],
                    ),
                    onTap: () {
                      widget.onIzbrana(p);
                      setState(() => widget.izbrane.add(p.id));
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
