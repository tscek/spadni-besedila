import 'package:flutter/material.dart';

import '../luci/obraz_gobo.dart';
import '../nastavitve.dart';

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
              'Ko pride ukaz z nožnega stikala ali makra »LUCI obraz L« / »LUCI obraz D«, sprednja kamera te '
              'naprave spremlja tvojo glavo in premika levi ali desni gobo. Kamor gledaš ob vklopu, je sredina. '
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
            ListTile(
              title: Text(
                o.stran == null
                    ? (o.napaka ?? 'Ne teče')
                    : 'Teče: ${o.stran == 'L' ? 'levi' : 'desni'} gobo${o.zadnje == null ? '' : ' · X ${o.zadnje!.$1} Y ${o.zadnje!.$2}'}',
              ),
              trailing: Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(onPressed: () => o.ukaz('L'), child: const Text('Preizkusi L')),
                  OutlinedButton(onPressed: () => o.ukaz('D'), child: const Text('D')),
                  if (o.stran != null) FilledButton(onPressed: o.ustavi, child: const Text('Ustavi')),
                ],
              ),
            ),
          ],
        ],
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
                    'Gobo ${o.stran} z obrazom',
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
