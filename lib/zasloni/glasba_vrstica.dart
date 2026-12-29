import 'package:flutter/material.dart';

import '../glasba/glasba.dart';
import '../nastavitve.dart';

/// Upravljanje glasbe med pavzami: kaj se vrti in kaj sledi, ⏮ ▶/❚❚ ⏭, glasnost in playlista.
/// Na računalniku predvaja, na drugih napravah upravlja prek vodje. Brez glasbe se ne pokaže.
class GlasbaVrstica extends StatelessWidget {
  const GlasbaVrstica({super.key, this.barva, this.odmik = EdgeInsets.zero});

  /// Barva besedila (npr. na temni nadzorni plošči).
  final Color? barva;
  final EdgeInsets odmik;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Glasba.aplikacija, Nastavitve.aplikacija]),
    builder: (context, _) {
      final g = Glasba.aplikacija;
      if (!g.vidno) return const SizedBox.shrink();
      final tema = Theme.of(context);
      final b = barva ?? tema.colorScheme.onSurface;
      final pl = g.seznamPlaylist;
      return Padding(
        key: const ValueKey('glasba-vrstica'),
        padding: odmik,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(g.igra ? Icons.music_note : Icons.music_off, color: b.withValues(alpha: 0.7), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        g.zdaj ?? (pl.isEmpty ? 'Ni playlist (Nastavitve → Glasba)' : 'Glasba ne igra'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: b, fontWeight: FontWeight.bold),
                      ),
                      if (g.napaka != null && g.tu)
                        Text(
                          g.napaka!,
                          key: const ValueKey('glasba-napaka'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                        ),
                      if (g.naslednja != null)
                        Text(
                          'Naslednja: ${g.naslednja}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: b.withValues(alpha: 0.65), fontSize: 12),
                        ),
                    ],
                  ),
                ),
                if (pl.length > 1)
                  DropdownButton<String>(
                    key: const ValueKey('glasba-playlista'),
                    value: pl.any((p) => p.id == g.playlista) ? g.playlista : null,
                    hint: const Text('Playlista'),
                    underline: const SizedBox.shrink(),
                    style: TextStyle(color: b),
                    dropdownColor: tema.colorScheme.surfaceContainerHigh,
                    items: [
                      for (final p in pl)
                        DropdownMenuItem(
                          value: p.id,
                          child: Text(p.ime, style: TextStyle(color: tema.colorScheme.onSurface)),
                        ),
                    ],
                    onChanged: (id) {
                      if (id != null) g.izberiPlaylisto(id);
                    },
                  ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Prejšnja',
                  color: b,
                  icon: const Icon(Icons.skip_previous),
                  onPressed: g.prejsnjaPesem,
                ),
                // Temen znak v krogu: zelen, ko igra, svetlo siv med pavzo (viden na vseh temah).
                IconButton.filled(
                  key: const ValueKey('glasba-predvajaj'),
                  tooltip: g.igra ? 'Igra: tap za pavzo' : 'Pavza: tap za predvajanje',
                  style: IconButton.styleFrom(
                    backgroundColor: g.igra ? const Color(0xFF66BB6A) : const Color(0xFFBDBDBD),
                    foregroundColor: const Color(0xFF1B1B1B),
                    disabledBackgroundColor: const Color(0x55BDBDBD),
                  ),
                  icon: Icon(g.igra ? Icons.pause : Icons.play_arrow),
                  onPressed: pl.isEmpty ? null : g.preklopi,
                ),
                IconButton(
                  key: const ValueKey('glasba-naslednja'),
                  tooltip: 'Naslednja',
                  color: b,
                  icon: const Icon(Icons.skip_next),
                  onPressed: pl.isEmpty ? null : g.naslednjaPesem,
                ),
                IconButton(
                  tooltip: 'Tišje',
                  color: b,
                  icon: const Icon(Icons.volume_down),
                  onPressed: () => g.nastaviGlasnost(g.glasnost - 0.1),
                ),
                Expanded(
                  child: Slider(
                    key: const ValueKey('glasba-glasnost'),
                    value: g.glasnost.clamp(0.0, 1.0),
                    onChanged: g.nastaviGlasnost,
                  ),
                ),
                IconButton(
                  tooltip: 'Glasneje',
                  color: b,
                  icon: const Icon(Icons.volume_up),
                  onPressed: () => g.nastaviGlasnost(g.glasnost + 0.1),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
