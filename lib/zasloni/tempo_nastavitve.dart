import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../nastavitve.dart';
import '../tempo/poslusanje_tempa.dart';
import 'utrip_tempa.dart';
import 'vrstica_nastavitve.dart';

/// Vir tempa za takt: tempo pesmi (Tempo (BPM)) ali zaznan iz zvoka (AUX na mizi → USB → ta računalnik).
class VirTempa extends StatefulWidget {
  const VirTempa({super.key});

  @override
  State<VirTempa> createState() => _VirTempaState();
}

class _VirTempaState extends State<VirTempa> {
  Future<List<InputDevice>>? _naprave;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Nastavitve.aplikacija, PoslusanjeTempa.aplikacija]),
    builder: (context, _) {
      final n = Nastavitve.aplikacija;
      final p = PoslusanjeTempa.aplikacija;
      if (!PoslusanjeTempa.mogoce) return const SizedBox.shrink();
      if (n.tempoIzZvoka) _naprave ??= p.naprave();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VrsticaNastavitve(
            title: const Text('Vir tempa'),
            subtitle: Text(
              n.tempoIzZvoka
                  ? 'Iz zvoka: aplikacija posluša vhod in računa tempo (povprečje, prehodi ga ne premaknejo takoj). '
                        'Dokler tempa ne zazna, velja tempo pesmi.'
                  : 'Iz pesmi (Tempo (BPM))',
            ),
            trailing: SegmentedButton<bool>(
              key: const ValueKey('tempo-vir'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Pesem')),
                ButtonSegment(value: true, label: Text('Zvok')),
              ],
              selected: {n.tempoIzZvoka},
              onSelectionChanged: (s) async {
                await n.nastaviTempoIzZvoka(s.first);
                await p.uskladi();
              },
            ),
          ),
          if (n.tempoIzZvoka) ...[
            FutureBuilder(
              future: _naprave,
              builder: (context, s) {
                final naprave = s.data ?? const <InputDevice>[];
                return ListTile(
                  title: const Text('Zvočni vhod'),
                  subtitle: DropdownButton<String>(
                    key: const ValueKey('tempo-vhod'),
                    isExpanded: true,
                    value: naprave.any((d) => d.id == n.tempoVhod) ? n.tempoVhod : '',
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Privzeti')),
                      for (final d in naprave)
                        DropdownMenuItem(
                          value: d.id,
                          child: Text(d.label, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) async {
                      final d = naprave.where((d) => d.id == v).firstOrNull;
                      await n.nastaviTempoVhod(v ?? '', d?.label ?? '', n.tempoKanal);
                      await p.uskladi();
                    },
                  ),
                );
              },
            ),
            VrsticaNastavitve(
              title: const Text('Kanal'),
              trailing: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('Levi')),
                  ButtonSegment(value: 1, label: Text('Desni')),
                  ButtonSegment(value: 2, label: Text('Oba')),
                ],
                selected: {n.tempoKanal},
                onSelectionChanged: (s) async {
                  await n.nastaviTempoVhod(n.tempoVhod, n.tempoVhodIme, s.first);
                  await p.uskladi();
                },
              ),
            ),
            ListTile(
              key: const ValueKey('tempo-nivo'),
              title: const Text('Signal'),
              subtitle: ValueListenableBuilder<double>(
                valueListenable: p.nivo,
                builder: (context, v, _) {
                  // dB od -60 do 0 na trak; rdeče pri prenasičenju, oranžno pretih.
                  final db = v <= 0 ? -60.0 : (20 * math.log(v) / math.ln10).clamp(-60.0, 0.0);
                  final delez = (db + 60) / 60;
                  final barva = db > -1 ? Colors.red : (db < -40 ? Colors.orange : Colors.green);
                  return Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(value: delez, minHeight: 10, color: barva),
                        ),
                      ),
                      SizedBox(
                        width: 64,
                        child: Text(
                          p.tece ? (v <= 0 ? 'tišina' : '${db.round()} dB') : 'ne posluša',
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            ListTile(
              key: const ValueKey('tempo-zaznan'),
              leading: p.bpm == null ? const Icon(Icons.hearing) : UtripTempa(bpm: p.bpm!, velikost: 16),
              title: Text(p.bpm == null ? 'Tempo še ni zaznan' : 'Zaznan tempo: ${p.bpm!.toStringAsFixed(1)} BPM'),
              subtitle: Text(
                p.napaka ??
                    'Na mizi v Routing → USB Sends pošlji prosti AUX (npr. klaviature ali bas) na USB par, '
                        'ki ga izbereš zgoraj. Najbolje deluje kontrabas, bas ali boben.',
              ),
            ),
          ],
        ],
      );
    },
  );
}
