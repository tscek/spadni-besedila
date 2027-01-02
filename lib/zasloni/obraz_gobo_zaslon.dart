import 'package:camera/camera.dart' show CameraPreview;
import 'package:flutter/material.dart';

import '../luci/obraz_gobo.dart';
import '../midi/midi.dart';
import '../nastavitve.dart';
import 'xy_pad.dart' show XySlikar;
import 'vrstica_nastavitve.dart';

/// Nastavitve gobo z obrazom (naprava s kamero, Android).
class NastavitveObrazGobo extends StatelessWidget {
  const NastavitveObrazGobo({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Nastavitve.aplikacija, ObrazGobo.aplikacija]),
    builder: (context, _) {
      final n = Nastavitve.aplikacija;
      final o = ObrazGobo.aplikacija;
      return Column(
        children: [
          SwitchListTile(
            key: const ValueKey('kamera-gobo'),
            secondary: const Icon(Icons.face_retouching_natural),
            title: const Text('Kamera za gobo (obraz)'),
            subtitle: const Text(
              'Ko pride ukaz z nožnega stikala ali makra »LUCI obraz L« / »D« / »vse«, sprednja kamera te '
              'naprave spremlja tvojo glavo in premika levi ali desni gobo ali vse luči. Kamor gledaš ob vklopu, je sredina. '
              'Izklopi se z naslednjim presetom luči ali »LUCI obraz stop«.',
            ),
            value: n.kameraGobo,
            onChanged: (v) {
              n.nastaviKameroGobo(v);
              if (!v) o.ustavi();
            },
          ),
          if (n.kameraGobo) ...[
            SwitchListTile(title: const Text('Obrni levo-desno'), value: n.goboObrniX, onChanged: n.nastaviGoboObrniX),
            VrsticaNastavitve(
              title: const Text('Občutljivost'),
              subtitle: Text('Za ${n.goboRazpon.round()}° obrata glave do roba (manj = bolj občutljivo)'),
              trailing: SizedBox(
                width: 180,
                child: Slider(
                  key: const ValueKey('gobo-razpon'),
                  min: 8,
                  max: 45,
                  value: n.goboRazpon,
                  onChanged: (v) => n.nastaviGoboRazpon(v.roundToDouble()),
                ),
              ),
            ),
            VrsticaNastavitve(
              title: const Text('Glajenje'),
              subtitle: Text(
                n.goboGlajenje >= 0.95
                    ? 'Brez glajenja'
                    : n.goboGlajenje <= 0.15
                    ? 'Zelo mehko'
                    : 'Srednje',
              ),
              trailing: SizedBox(
                width: 180,
                child: Slider(
                  key: const ValueKey('gobo-glajenje'),
                  min: 0.05,
                  max: 1,
                  // Drsnik v desno = bolj mehko.
                  value: 1.05 - n.goboGlajenje,
                  onChanged: (v) => n.nastaviGoboGlajenje(((1.05 - v) * 100).round() / 100),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const ValueKey('gobo-preizkusi-l'),
                    onPressed: () => o.ukaz('L'),
                    child: const Text('Preizkusi levi'),
                  ),
                  OutlinedButton(
                    key: const ValueKey('gobo-preizkusi-d'),
                    onPressed: () => o.ukaz('D'),
                    child: const Text('Preizkusi desni'),
                  ),
                  OutlinedButton(
                    key: const ValueKey('gobo-preizkusi-v'),
                    onPressed: () => o.ukaz('V'),
                    child: const Text('Vse luči'),
                  ),
                  if (o.stran != null) ...[
                    OutlinedButton.icon(
                      key: const ValueKey('gobo-sredina'),
                      onPressed: o.sredina,
                      icon: const Icon(Icons.center_focus_strong),
                      label: const Text('Sredina'),
                    ),
                    FilledButton(onPressed: o.ustavi, child: const Text('Ustavi')),
                  ],
                ],
              ),
            ),
            if (o.stran != null || o.napaka != null) const PreizkusObrazGobo(),
          ],
        ],
      );
    },
  );
}

/// Preizkus: predogled kamere, ali je obraz najden, in pad s piko ter vrednostmi X in Y.
class PreizkusObrazGobo extends StatelessWidget {
  const PreizkusObrazGobo({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ObrazGobo.aplikacija,
    builder: (context, _) {
      final o = ObrazGobo.aplikacija;
      final tema = Theme.of(context);
      final xy = o.zadnje;
      final kamera = o.kamera;
      final stanje = o.stran == null
          ? (o.napaka ?? 'Ne teče')
          : kamera == null || !kamera.value.isInitialized
          ? 'Zaganjam kamero …'
          : !o.obrazNajden
          ? 'Ni obraza: poglej v sprednjo kamero'
          : !o.umerjeno
          ? 'Obraz najden, določam sredino …'
          : 'Obraz najden · ${switch (o.stran) {
              'L' => 'levi gobo',
              'D' => 'desni gobo',
              _ => 'vse luči',
            }}';
      final skupina = o.stran == null || o.stran == 'V' ? null : skupinaGoba(Midi.aplikacija.xy.skupine, o.stran!);
      return Padding(
        key: const ValueKey('gobo-preizkus'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  o.obrazNajden ? Icons.face : Icons.face_retouching_off,
                  color: o.obrazNajden ? Colors.green : tema.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(stanje, key: const ValueKey('gobo-stanje'))),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 120,
                  height: 160,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: kamera != null && kamera.value.isInitialized
                        ? FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: 120,
                              height: 120 * kamera.value.aspectRatio,
                              child: CameraPreview(kamera),
                            ),
                          )
                        : ColoredBox(
                            color: tema.colorScheme.surfaceContainerHighest,
                            child: const Center(child: Icon(Icons.videocam_off)),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 160,
                  height: 160,
                  child: CustomPaint(
                    key: const ValueKey('gobo-pad'),
                    painter: XySlikar(
                      xy == null ? const Offset(0.5, 0.5) : Offset(xy.$1 / 127, 1 - xy.$2 / 127),
                      xy == null ? tema.colorScheme.outline : tema.colorScheme.primary,
                      tema.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              xy == null ? 'X –   Y –' : 'X ${xy.$1}   Y ${xy.$2}',
              key: const ValueKey('gobo-vrednosti'),
              style: tema.textTheme.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Text(
              o.stran == 'V'
                  ? 'Pošilja na vse luči (med presetom premika center, ki se ob naslednjem presetu vrne)'
                  : skupina == null
                  ? 'Pošilja na GOBO ${o.stran ?? ''} (kanal 6). Za svoje osi dodaj v XY pad skupino »Levi gobo« / »Desni gobo«.'
                  : 'Pošilja na XY pad »${skupina.ime}«: ${skupina.x} / ${skupina.y}',
              style: tema.textTheme.bodySmall,
            ),
            if (o.napakaZaznave != null)
              Text('Zaznava: ${o.napakaZaznave}', style: TextStyle(color: tema.colorScheme.error, fontSize: 12)),
          ],
        ),
      );
    },
  );
}

/// Čez vse zaslone, ko gobo vodi obraz: majhna vrstica z gumbom za izklop.
class ObrazGoboVrstica extends StatelessWidget {
  const ObrazGoboVrstica({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ObrazGobo.aplikacija,
    builder: (context, _) {
      final o = ObrazGobo.aplikacija;
      if (o.stran == null) return const SizedBox.shrink();
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 70),
          child: Material(
            color: Colors.deepPurple,
            shape: const StadiumBorder(),
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.face, color: Colors.white, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    o.stran == 'V' ? 'Luči z obrazom' : 'Gobo ${o.stran} z obrazom',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    key: const ValueKey('obraz-ustavi'),
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: o.ustavi,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
