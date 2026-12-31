import 'package:flutter/material.dart';

import '../mikser/mikser.dart';
import '../nastavitve.dart';

/// Vrsta spremembe na mešalki v urejevalniku makra.
enum VrstaXr {
  mute('Mute', 'mute'),
  mix('Mix on (v ozvočenje)', 'mix'),
  fader('Fejder', 'fader'),
  send('Pošiljanje na AUX ali efekt', 'send'),
  gain('Gain', 'gain'),
  dca('DCA mize (1–4)', 'dca'),
  idca('iDCA', 'idca');

  const VrstaXr(this.ime, this.ukaz);
  final String ime;
  final String ukaz;

  bool get zvezno => this != mute && this != mix;
}

/// Žeton traku v ukazu XR (1–16, in, fx1, aux1, lr).
String zetonTraku(Trak t) => switch (t.vrsta) {
  VrstaTraku.kanal => '${t.st}',
  VrstaTraku.vhod => 'in',
  VrstaTraku.fx => 'fx${t.st}',
  VrstaTraku.aux => 'aux${t.st}',
  VrstaTraku.lr => 'lr',
  VrstaTraku.fxSend => 'fxs${t.st}',
  VrstaTraku.dca => 'dca${t.st}',
};

/// Sestavi ukaz za mešalko brez tipkanja: vrsta, trakovi, vrednost in čas prehoda. Vrne zapis »XR …«.
Future<String?> sestaviXr(BuildContext context, {String? zacetni}) => showDialog<String>(
  context: context,
  builder: (_) => SestaviXr(zacetni: zacetni),
);

class SestaviXr extends StatefulWidget {
  const SestaviXr({super.key, this.zacetni});

  /// Obstoječ zapis »XR …« za urejanje.
  final String? zacetni;

  @override
  State<SestaviXr> createState() => _SestaviXrState();
}

class _SestaviXrState extends State<SestaviXr> {
  VrstaXr _vrsta = VrstaXr.fader;
  final Set<String> _trakovi = {};
  String _vklop = 'off';
  double _db = 0;
  bool _dol = false;
  bool _relativno = false;
  int _aux = 1;
  int _idca = 1;

  /// null = privzeti čas iz nastavitev.
  int? _cas;

  @override
  void initState() {
    super.initState();
    _preberi(widget.zacetni ?? '');
  }

  /// Napolni polja iz obstoječega zapisa (če ga razume).
  void _preberi(String z) {
    var b = z.trim().split(RegExp(r'\s+'));
    if (b.isNotEmpty && b.first.toUpperCase() == 'XR') b = b.sublist(1);
    if (b.length < 3) return;
    final c = RegExp(r'^(\d+(?:[.,]\d+)?)s$').firstMatch(b.last.toLowerCase());
    if (c != null) {
      _cas = (double.parse(c[1]!.replaceAll(',', '.')) * 1000).round();
      b = b.sublist(0, b.length - 1);
    }
    final v = VrstaXr.values.where((x) => x.ukaz == b.first.toLowerCase()).firstOrNull;
    if (v == null) return;
    _vrsta = v;
    if (v == VrstaXr.idca) {
      _idca = int.tryParse(b[1]) ?? 1;
    } else if (v == VrstaXr.dca) {
      for (final d in b[1].split(',')) {
        if (Trak.zId('dca$d') case final t?) _trakovi.add(t.id);
      }
    } else {
      for (final t in b[1].split(',')) {
        final r = RegExp(r'^(\d+)-(\d+)$').firstMatch(t);
        if (r != null) {
          for (var i = int.parse(r[1]!); i <= int.parse(r[2]!); i++) {
            if (i >= 1 && i <= 16) _trakovi.add(Trak.vsi[i - 1].id);
          }
          continue;
        }
        final tr = Trak.vsi.where((x) => zetonTraku(x) == t.toLowerCase()).firstOrNull;
        if (tr != null) _trakovi.add(tr.id);
      }
    }
    if (v == VrstaXr.send && b.length >= 4) {
      final cilj = b[2].toLowerCase();
      _aux = cilj.startsWith('fx')
          ? 6 + (int.tryParse(cilj.substring(2)) ?? 1)
          : int.tryParse(cilj.replaceAll('aux', '')) ?? 1;
    }
    final vr = b.last.toLowerCase();
    if (!v.zvezno) {
      _vklop = vr;
    } else if (vr == '-inf') {
      _dol = true;
    } else if (RegExp(r'^[+-]=').hasMatch(vr)) {
      _relativno = true;
      _db = (double.tryParse(vr.substring(2).replaceAll(',', '.')) ?? 0) * (vr.startsWith('-') ? -1 : 1);
    } else {
      _db = double.tryParse(vr.replaceAll(',', '.')) ?? 0;
    }
  }

  List<Trak> get _mozni => switch (_vrsta) {
    VrstaXr.mute || VrstaXr.fader => Trak.vsi,
    VrstaXr.gain => [
      for (final t in Trak.vsi)
        if (t.gain != null) t,
    ],
    VrstaXr.dca => [
      for (final t in Trak.vsi)
        if (t.vrsta == VrstaTraku.dca) t,
    ],
    _ => Trak.viri,
  };

  String? get _zapis {
    final trakovi = [
      for (final t in _mozni)
        if (_trakovi.contains(t.id)) zetonTraku(t),
    ];
    if (_vrsta != VrstaXr.idca && trakovi.isEmpty) return null;
    final kdo = switch (_vrsta) {
      VrstaXr.idca => '$_idca',
      // DCA: samo številke (»XR dca 1,2 -10«).
      VrstaXr.dca => trakovi.map((z) => z.replaceFirst('dca', '')).join(','),
      _ => trakovi.join(','),
    };
    String st(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    final vrednost = !_vrsta.zvezno
        ? _vklop
        : _dol && !_relativno
        ? '-inf'
        : _relativno
        ? '${_db < 0 ? '-' : '+'}=${st(_db.abs())}'
        : st(_db);
    final aux = _vrsta == VrstaXr.send ? (_aux > 6 ? ' fx${_aux - 6}' : ' aux$_aux') : '';
    final cas = _vrsta.zvezno && _cas != null ? ' ${_cas! % 1000 == 0 ? _cas! ~/ 1000 : _cas! / 1000}s' : '';
    return 'XR ${_vrsta.ukaz} $kdo$aux $vrednost$cas';
  }

  @override
  Widget build(BuildContext context) {
    final m = Mikser.aplikacija;
    final tema = Theme.of(context);
    final skupine = m.skupine;
    final (najmanj, najvec) = switch (_vrsta) {
      VrstaXr.gain when !_relativno => (-12.0, 60.0),
      VrstaXr.idca when !_relativno => (-30.0, 10.0),
      _ when _relativno => (-30.0, 30.0),
      _ => (-60.0, 10.0),
    };
    final zapis = _zapis;
    final privzeto = Nastavitve.aplikacija.mikserPrehod;
    return AlertDialog(
      key: const ValueKey('sestavi-xr'),
      title: const Text('Ukaz za mešalko'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<VrstaXr>(
                key: const ValueKey('xr-vrsta'),
                initialValue: _vrsta,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kaj spremenim'),
                items: [for (final v in VrstaXr.values) DropdownMenuItem(value: v, child: Text(v.ime))],
                onChanged: (v) => setState(() => _vrsta = v ?? _vrsta),
              ),
              const SizedBox(height: 12),
              if (_vrsta == VrstaXr.idca)
                DropdownButtonFormField<int>(
                  key: const ValueKey('xr-idca'),
                  initialValue: _idca,
                  decoration: const InputDecoration(labelText: 'iDCA'),
                  items: [
                    for (var i = 1; i <= (skupine.length < _idca ? _idca : skupine.length).clamp(1, 32); i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          i <= skupine.length && skupine[i - 1].ime.isNotEmpty
                              ? '$i · ${skupine[i - 1].ime}'
                              : 'iDCA $i',
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _idca = v ?? 1),
                )
              else ...[
                Text('Kanali', style: tema.textTheme.labelLarge),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final t in _mozni)
                      FilterChip(
                        key: ValueKey('xr-trak-${t.id}'),
                        visualDensity: VisualDensity.compact,
                        label: Text(m.ime(t)),
                        selected: _trakovi.contains(t.id),
                        onSelected: (da) => setState(() => da ? _trakovi.add(t.id) : _trakovi.remove(t.id)),
                      ),
                  ],
                ),
              ],
              if (_vrsta == VrstaXr.send)
                DropdownButtonFormField<int>(
                  initialValue: _aux,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Na AUX ali efekt'),
                  items: [
                    for (var a = 1; a <= 6; a++) DropdownMenuItem(value: a, child: Text(m.ime(Trak.aux(a)))),
                    for (var f = 1; f <= 4; f++)
                      DropdownMenuItem(value: 6 + f, child: Text('Efekt: ${m.ime(Trak.zId('fxs$f')!)}')),
                  ],
                  onChanged: (v) => setState(() => _aux = v ?? 1),
                ),
              const SizedBox(height: 12),
              if (!_vrsta.zvezno)
                SegmentedButton<String>(
                  key: const ValueKey('xr-vklop'),
                  segments: [
                    ButtonSegment(value: 'on', label: Text(_vrsta == VrstaXr.mute ? 'Mute' : 'Vklop')),
                    ButtonSegment(value: 'off', label: Text(_vrsta == VrstaXr.mute ? 'Odmute' : 'Izklop')),
                    const ButtonSegment(value: 'preklopi', label: Text('Preklopi')),
                  ],
                  selected: {_vklop},
                  onSelectionChanged: (s) => setState(() => _vklop = s.first),
                )
              else ...[
                SegmentedButton<bool>(
                  key: const ValueKey('xr-relativno'),
                  segments: const [
                    ButtonSegment(value: false, label: Text('Nastavi na')),
                    ButtonSegment(value: true, label: Text('Spremeni za')),
                  ],
                  selected: {_relativno},
                  onSelectionChanged: (s) => setState(() {
                    _relativno = s.first;
                    _db = 0;
                  }),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        key: const ValueKey('xr-db'),
                        value: _db.clamp(najmanj, najvec),
                        min: najmanj,
                        max: najvec,
                        divisions: ((najvec - najmanj) * 2).round(),
                        onChanged: _dol && !_relativno ? null : (v) => setState(() => _db = v),
                      ),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        _dol && !_relativno ? '−∞' : '${_relativno && _db > 0 ? '+' : ''}${_db.toStringAsFixed(1)} dB',
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
                if (!_relativno && (_vrsta == VrstaXr.fader || _vrsta == VrstaXr.send))
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Čisto dol (−∞)'),
                    value: _dol,
                    onChanged: (v) => setState(() => _dol = v ?? false),
                  ),
                DropdownButtonFormField<int?>(
                  key: const ValueKey('xr-cas'),
                  initialValue: _cas,
                  decoration: const InputDecoration(labelText: 'Čas prehoda'),
                  items: [
                    DropdownMenuItem(value: null, child: Text('Privzeto (${_sekunde(privzeto)})')),
                    for (final ms in const [0, 500, 1000, 2000, 3000, 5000, 10000])
                      DropdownMenuItem(value: ms, child: Text(_sekunde(ms))),
                  ],
                  onChanged: (v) => setState(() => _cas = v),
                ),
              ],
              const SizedBox(height: 12),
              Text(zapis ?? 'Izberi vsaj en kanal.', style: tema.textTheme.bodySmall),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
        FilledButton(
          key: const ValueKey('xr-dodaj'),
          onPressed: zapis == null ? null : () => Navigator.pop(context, zapis),
          child: const Text('V redu'),
        ),
      ],
    );
  }
}

String _sekunde(int ms) =>
    ms == 0 ? 'takoj' : '${(ms / 1000).toString().replaceAll(RegExp(r'\.0$'), '').replaceAll('.', ',')} s';
