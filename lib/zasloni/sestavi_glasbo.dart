import 'package:flutter/material.dart';

import '../glasba/glasba.dart';

/// Sestavi ukaz za glasbo brez tipkanja; vrne zapis »GLASBA …«.
Future<String?> sestaviGlasbo(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const _SestaviGlasbo());

class _SestaviGlasbo extends StatefulWidget {
  const _SestaviGlasbo();

  @override
  State<_SestaviGlasbo> createState() => _SestaviGlasboState();
}

class _SestaviGlasboState extends State<_SestaviGlasbo> {
  String _akcija = 'glasnost';
  double _glasnost = 0;
  int _ms = 3000;
  bool _pavza = true;
  String? _playlista;

  static const _akcije = {
    'glasnost': 'Glasnost (postopno)',
    'predvajaj': 'Predvajaj',
    'pavza': 'Pavza',
    'naslednja': 'Naslednja pesem',
    'stop': 'Ustavi',
    'playlista': 'Izberi playlisto',
  };

  String? get _zapis => switch (_akcija) {
    'glasnost' =>
      'GLASBA glasnost ${(_glasnost * 100).round()}${_ms > 0 ? ' ${_ms % 1000 == 0 ? _ms ~/ 1000 : _ms / 1000}s' : ''}'
          '${_pavza && _glasnost == 0 ? ' pavza' : ''}',
    'playlista' => _playlista == null ? null : 'GLASBA playlista $_playlista',
    final a => 'GLASBA $a',
  };

  @override
  Widget build(BuildContext context) {
    final pl = Glasba.aplikacija.seznamPlaylist;
    final zapis = _zapis;
    return AlertDialog(
      key: const ValueKey('sestavi-glasbo'),
      title: const Text('Ukaz za glasbo'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              key: const ValueKey('glasba-akcija'),
              initialValue: _akcija,
              decoration: const InputDecoration(labelText: 'Kaj naredim'),
              items: [for (final e in _akcije.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _akcija = v ?? _akcija),
            ),
            if (_akcija == 'glasnost') ...[
              Row(
                children: [
                  Expanded(
                    child: Slider(value: _glasnost, divisions: 20, onChanged: (v) => setState(() => _glasnost = v)),
                  ),
                  SizedBox(width: 48, child: Text('${(_glasnost * 100).round()} %', textAlign: TextAlign.end)),
                ],
              ),
              DropdownButtonFormField<int>(
                initialValue: _ms,
                decoration: const InputDecoration(labelText: 'V času'),
                items: [
                  for (final ms in const [0, 1000, 2000, 3000, 5000, 8000, 10000])
                    DropdownMenuItem(value: ms, child: Text(ms == 0 ? 'Takoj' : '${ms ~/ 1000} s')),
                ],
                onChanged: (v) => setState(() => _ms = v ?? 0),
              ),
              if (_glasnost == 0)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ko je na 0, pavza'),
                  value: _pavza,
                  onChanged: (v) => setState(() => _pavza = v ?? false),
                ),
            ],
            if (_akcija == 'playlista')
              DropdownButtonFormField<String>(
                initialValue: _playlista,
                decoration: const InputDecoration(labelText: 'Playlista'),
                items: [for (final p in pl) DropdownMenuItem(value: p.ime, child: Text(p.ime))],
                onChanged: (v) => setState(() => _playlista = v),
              ),
            const SizedBox(height: 12),
            Text(zapis ?? 'Izberi playlisto.', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Prekliči')),
        FilledButton(
          key: const ValueKey('glasba-dodaj-ukaz'),
          onPressed: zapis == null ? null : () => Navigator.pop(context, zapis),
          child: const Text('V redu'),
        ),
      ],
    );
  }
}
