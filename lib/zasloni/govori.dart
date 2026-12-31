import 'package:flutter/material.dart';

import '../govor/govor.dart';
import '../nastavitve.dart';

/// Gumba Govori (mikrofon v in-ear) in Poslušaj (zvok z mize v slušalke). Na središču (vodja ob mešalki) ju ni.
class GovoriGumb extends StatelessWidget {
  const GovoriGumb({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Govor.aplikacija,
    builder: (context, _) {
      final g = Govor.aplikacija;
      if (g.jeSredisce) {
        // Središče: kdo govori.
        if (g.govorijo.isEmpty) return const SizedBox.shrink();
        return Tooltip(
          message: 'Govori: ${g.govorijo.join(', ')}',
          child: const Padding(
            padding: EdgeInsets.all(8),
            child: Icon(Icons.record_voice_over, color: Colors.red),
          ),
        );
      }
      Widget gumb(VrstaGovora v, IconData ikona, String ime) {
        final tece = g.aktivno == v;
        return IconButton(
          key: ValueKey('govor-${v.name}'),
          tooltip: !g.mogoce
              ? '$ime: vodja nima zvoka za govor (Windows z mešalko)'
              : tece
              ? '$ime (vklopljeno, dotik izklopi)'
              : ime,
          isSelected: tece,
          onPressed: () async {
            await g.preklopi(v);
            if (g.napaka case final n? when context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(n)));
            }
          },
          icon: tece && g.povezujem
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(ikona, color: tece ? Colors.red : (g.mogoce ? null : Theme.of(context).disabledColor)),
        );
      }

      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          gumb(VrstaGovora.govori, Icons.mic, 'Govori v in-ear'),
          gumb(VrstaGovora.poslusaj, Icons.headphones, 'Poslušaj mizo'),
        ],
      );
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
