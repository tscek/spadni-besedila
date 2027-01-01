import 'package:flutter/material.dart';

import '../govor/govor.dart';
import '../nastavitve.dart';

/// Gumba Govori (mikrofon v in-ear) in Poslušaj (zvok z mize v slušalke). Na središču (vodja ob mešalki) ju ni.
class GovoriGumb extends StatefulWidget {
  const GovoriGumb({super.key, this.velik = false, this.navpicno = false});

  /// Velika gumba z napisom (pogled tonskega tehnika); [navpicno] eden pod drugim.
  final bool velik;
  final bool navpicno;

  @override
  State<GovoriGumb> createState() => _GovoriGumbState();
}

class _GovoriGumbState extends State<GovoriGumb> {
  String? _prikazana;

  @override
  void initState() {
    super.initState();
    Govor.aplikacija.addListener(_napaka);
  }

  @override
  void dispose() {
    Govor.aplikacija.removeListener(_napaka);
    super.dispose();
  }

  /// Napaka lahko pride kasneje (zveza se ne vzpostavi): pokaže se enkrat.
  void _napaka() {
    final n = Govor.aplikacija.napaka;
    if (n == null || n == _prikazana || !mounted) return;
    _prikazana = n;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(n)));
  }

  Future<void> _podrobnosti() async {
    final g = Govor.aplikacija;
    final opis = g.jeSredisce ? (await g.opisSej()).join('\n') : await g.opisMoje();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Zvočna zveza'),
        content: Text(opis.isEmpty ? 'Ni aktivne zveze.' : opis),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Zapri'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Govor.aplikacija,
    builder: (context, _) {
      final g = Govor.aplikacija;
      if (g.jeSredisce) {
        // Središče: kdo govori.
        if (g.govorijo.isEmpty) return const SizedBox.shrink();
        return IconButton(
          key: const ValueKey('govor-sredisce-ikona'),
          tooltip: 'Govori: ${g.govorijo.join(', ')} (dotik: podrobnosti zveze)',
          onPressed: _podrobnosti,
          icon: const Icon(Icons.record_voice_over, color: Colors.red),
        );
      }
      Widget gumb(VrstaGovora v, IconData ikona, String ime) {
        final tece = g.aktivno == v;
        if (widget.velik) {
          final barva = tece ? (g.zveza == 'povezano' ? Colors.red : Colors.orange) : null;
          return SizedBox(
            height: 56,
            child: FilledButton.tonalIcon(
              key: ValueKey('govor-${v.name}'),
              style: FilledButton.styleFrom(
                backgroundColor: barva,
                foregroundColor: barva == null ? null : Colors.white,
                textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              onPressed: () {
                _prikazana = null;
                g.preklopi(v);
              },
              onLongPress: _podrobnosti,
              icon: tece && g.povezujem
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(ikona, size: 26),
              label: Text(v == VrstaGovora.govori ? 'Govori' : 'Poslušaj'),
            ),
          );
        }
        return IconButton(
          key: ValueKey('govor-${v.name}'),
          tooltip: !g.mogoce
              ? '$ime: vodja nima zvoka za govor (Windows z mešalko)'
              : tece
              ? '$ime (${g.zveza.isEmpty ? 'vklopljeno' : g.zveza}, dotik izklopi)'
              : ime,
          isSelected: tece,
          onPressed: () {
            _prikazana = null;
            g.preklopi(v);
          },
          onLongPress: _podrobnosti,
          icon: tece && g.povezujem
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(
                  ikona,
                  color: tece
                      ? (g.zveza == 'povezano' ? Colors.red : Colors.orange)
                      : (g.mogoce ? null : Theme.of(context).disabledColor),
                ),
        );
      }

      final govori = gumb(VrstaGovora.govori, Icons.mic, 'Govori v in-ear');
      final poslusaj = gumb(VrstaGovora.poslusaj, Icons.headphones, 'Poslušaj mizo');
      if (widget.velik && widget.navpicno) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [govori, const SizedBox(height: 8), poslusaj],
        );
      }
      if (widget.velik) {
        return Row(
          children: [
            Expanded(child: govori),
            const SizedBox(width: 8),
            Expanded(child: poslusaj),
          ],
        );
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [govori, poslusaj]);
    },
  );
}

/// Nastavitve zvoka za Govori in Poslušaj (na Windows tudi izhod in vir središča).
class NastavitveGovora extends StatefulWidget {
  const NastavitveGovora({super.key});

  @override
  State<NastavitveGovora> createState() => _NastavitveGovoraState();
}

class _NastavitveGovoraState extends State<NastavitveGovora> {
  Future<(List<({String id, String ime})>, List<({String id, String ime})>)>? _naprave;

  Future<(List<({String id, String ime})>, List<({String id, String ime})>)> _nalozi() async {
    final p = Govor.aplikacija.prenos;
    return Nastavitve.aplikacija.varnoZvok(() async => (await p.naprave('audioinput'), await p.naprave('audiooutput')));
  }

  Widget _izbira(
    String naslov,
    String vrednost,
    List<({String id, String ime})> moznosti,
    void Function(String) izberi,
  ) => ListTile(
    title: Text(naslov),
    subtitle: DropdownButton<String>(
      isExpanded: true,
      value: moznosti.any((m) => m.id == vrednost) ? vrednost : '',
      items: [
        const DropdownMenuItem(value: '', child: Text('Privzeta naprava')),
        for (final m in moznosti)
          DropdownMenuItem(
            value: m.id,
            child: Text(m.ime, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => izberi(v ?? ''),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Nastavitve.aplikacija,
    builder: (context, _) {
      final n = Nastavitve.aplikacija;
      return ExpansionTile(
        key: const ValueKey('govor-nastavitve'),
        leading: const Icon(Icons.record_voice_over_outlined),
        title: const Text('Govori in Poslušaj'),
        subtitle: const Text('Mikrofon in slušalke; na Windows ob mešalki še izhod v in-ear in vir za poslušanje'),
        onExpansionChanged: (o) {
          if (o && _naprave == null) setState(() => _naprave = _nalozi());
        },
        children: [
          FutureBuilder(
            future: _naprave,
            builder: (context, s) {
              if (s.hasError) return ListTile(title: Text('Zvočnih naprav ni mogoče prebrati: ${s.error}'));
              if (!s.hasData) return const ListTile(title: LinearProgressIndicator());
              final (vhodi, izhodi) = s.data!;
              return Column(
                children: [
                  if (n.govorSeJeSesul)
                    const ListTile(
                      key: ValueKey('govor-sesul'),
                      leading: Icon(Icons.warning_amber),
                      title: Text('Zadnjič se je zvočna naprava ob nastavljanju zataknila'),
                      subtitle: Text(
                        'Govor prek te naprave in izhod sta zato izklopljena. Posodobi gonilnik zvočne kartice '
                        '(za XR18: Behringer X-AIR USB) ali izberi drug izhod.',
                      ),
                    ),
                  _izbira('Mikrofon za Govori', n.govorMikrofon, vhodi, n.nastaviGovorMikrofon),
                  if (Govor.sredisceMozno) ...[
                    SwitchListTile(
                      key: const ValueKey('govor-sredisce'),
                      title: const Text('Govor in poslušanje prek te naprave'),
                      subtitle: const Text(
                        'Ko ta računalnik vodi špil: govor članov gre na izbrani izhod, poslušajo izbrani vhod. '
                        'Na XR18: kanal 17/18 (Aux In) nastavi na vir USB in ga dodaj v in-ear mikse.',
                      ),
                      value: n.govorSredisce,
                      onChanged: n.nastaviGovorSredisce,
                    ),
                    if (n.govorSredisce) ...[
                      _izbira('Izhod za govor (npr. XR18 USB)', n.govorIzhod, izhodi, (id) {
                        n.nastaviGovorIzhod(id);
                        if (id.isNotEmpty) {
                          n.varnoZvok(() => Govor.aplikacija.prenos.izberiIzhod(id)).catchError((_) {});
                        }
                      }),
                      _izbira('Vir za Poslušaj (npr. XR18 USB)', n.govorVir, vhodi, n.nastaviGovorVir),
                    ],
                  ],
                ],
              );
            },
          ),
        ],
      );
    },
  );
}
