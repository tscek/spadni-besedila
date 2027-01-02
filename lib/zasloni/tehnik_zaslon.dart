import 'package:flutter/material.dart';

import '../baza.dart';
import '../nastavitve.dart';
import '../prijava.dart';
import '../runda.dart';
import '../spil/spil.dart';
import 'govori.dart';
import 'mikser_okno.dart';
import 'orodja.dart' show CasRunde, VrsticaOrodij;
import 'spil_zaslon.dart' show SledilecZaslon, SpilGumb;
import 'vrstica_nastavitve.dart';

/// Tonski tehnik: mešalka čez cel zaslon; zgoraj čas runde (samo ogled), trenutna pesem, čakalna vrsta,
/// besedilo trenutne pesmi, Govori in omejene nastavitve.
class TehnikZaslon extends StatefulWidget {
  const TehnikZaslon({super.key, required this.baza, required this.prijava, required this.spil});

  final Baza baza;
  final Prijava prijava;
  final Spil spil;

  /// Odprti pogledi tehnika: medtem se besedilo ne odpira samo (samo z gumbom Besedilo).
  static int odprtih = 0;

  @override
  State<TehnikZaslon> createState() => _TehnikZaslonState();
}

class _TehnikZaslonState extends State<TehnikZaslon> {
  @override
  void initState() {
    super.initState();
    widget.spil.prezriPomik++;
    TehnikZaslon.odprtih++;
    // Tehnik vedno sledi vodji (sam ne vodi).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.spil.vloga == VlogaSpila.nic && !widget.spil.izklopljen) widget.spil.samodejnoSledi();
    });
  }

  @override
  void dispose() {
    widget.spil.prezriPomik--;
    TehnikZaslon.odprtih--;
    super.dispose();
  }

  String get _trenutna {
    final id = widget.spil.stanje?.pesem;
    if (id == null || id.isEmpty) return '';
    return widget.baza.pesem(id)?.naslov ?? '';
  }

  void _vrsta() => showModalBottomSheet<void>(
    context: context,
    builder: (c) => ListenableBuilder(
      listenable: widget.spil,
      builder: (c, _) {
        final vrsta = widget.spil.naslednje;
        return SafeArea(
          child: ListView(
            key: const ValueKey('tehnik-vrsta'),
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('Čakalna vrsta', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              if (vrsta.isEmpty) const ListTile(title: Text('V vrsti ni pesmi.')),
              for (final (i, n) in vrsta.indexed)
                ListTile(
                  dense: true,
                  leading: Text('${i + 1}.'),
                  title: Text(widget.baza.pesem(n.pesem)?.naslov ?? n.pesem),
                  subtitle: n.kdo.isEmpty ? null : Text(n.kdo),
                ),
            ],
          ),
        );
      },
    ),
  );

  void _besedilo() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SledilecZaslon(spil: widget.spil, baza: widget.baza, prijava: widget.prijava),
    ),
  );

  void _nastavitve() =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => TehnikNastavitveZaslon(prijava: widget.prijava)));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.spil, widget.baza, Runda.aplikacija]),
    builder: (context, _) {
      final r = Runda.aplikacija;
      final n = Nastavitve.aplikacija;
      final pesem = _trenutna;
      final runda = r.pavza == null
          ? const Icon(Icons.timer_outlined)
          : Container(
              key: const ValueKey('tehnik-runda'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: ShapeDecoration(
                color: Color(r.pavza! ? n.pavza.barva : n.igranje.barva),
                shape: const StadiumBorder(),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(r.pavza! ? Icons.pause : Icons.music_note, size: 18, color: Colors.white),
                  const SizedBox(width: 4),
                  const CasRunde(barva: Colors.white),
                ],
              ),
            );
      final naslov = Text(
        pesem.isEmpty ? (widget.spil.povezan ? 'Ni odprte pesmi' : 'Iščem vodjo …') : pesem,
        key: const ValueKey('tehnik-pesem'),
        overflow: TextOverflow.ellipsis,
        maxLines: 2,
      );
      final orodja = <Widget>[
        IconButton(
          key: const ValueKey('tehnik-vrsta-gumb'),
          tooltip: 'Čakalna vrsta',
          icon: Badge.count(
            count: widget.spil.naslednje.length,
            isLabelVisible: widget.spil.naslednje.isNotEmpty,
            child: const Icon(Icons.queue_music),
          ),
          onPressed: _vrsta,
        ),
        IconButton(
          key: const ValueKey('tehnik-besedilo'),
          tooltip: 'Besedilo trenutne pesmi',
          icon: const Icon(Icons.notes),
          onPressed: _besedilo,
        ),
        IconButton(
          key: const ValueKey('tehnik-nastavitve'),
          tooltip: 'Nastavitve',
          icon: const Icon(Icons.settings_outlined),
          onPressed: _nastavitve,
        ),
        SpilGumb(spil: widget.spil, baza: widget.baza, prijava: widget.prijava),
      ];
      final nazaj = Navigator.of(context).canPop();
      final lezece = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
      if (lezece) {
        // Ležeče: vse vrstice v stolpcu levo, da imajo fejderji vso višino.
        return Scaffold(
          body: SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 168,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
                    child: Column(
                      key: const ValueKey('tehnik-stolpec'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            if (nazaj) const BackButton(),
                            Flexible(
                              child: FittedBox(fit: BoxFit.scaleDown, child: runda),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        DefaultTextStyle.merge(style: Theme.of(context).textTheme.titleMedium, child: naslov),
                        const SizedBox(height: 4),
                        Wrap(children: orodja),
                        const Spacer(),
                        const GovoriGumb(velik: true, navpicno: true),
                      ],
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                const Expanded(child: MikserOkno(zapri: false)),
              ],
            ),
          ),
        );
      }
      // Pokončno: orodna vrstica zgoraj, pod njo velika gumba Govori in Poslušaj, nato mešalka.
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 12,
          title: Row(
            children: [
              runda,
              const SizedBox(width: 12),
              Flexible(child: naslov),
            ],
          ),
          actions: [VrsticaOrodij(kljuc: 'orodja-tehnik', rezerva: 200, gumbi: orodja)],
        ),
        body: Column(
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(8, 4, 8, 6), child: GovoriGumb(velik: true)),
            const Expanded(child: MikserOkno(zapri: false)),
          ],
        ),
      );
    },
  );
}

/// Nastavitve tonskega tehnika: samo prikaz, mikrofon in slušalke za Govori ter odjava.
class TehnikNastavitveZaslon extends StatelessWidget {
  const TehnikNastavitveZaslon({super.key, required this.prijava});

  final Prijava prijava;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Nastavitve.aplikacija,
    builder: (context, _) {
      final n = Nastavitve.aplikacija;
      return Scaffold(
        appBar: AppBar(title: const Text('Nastavitve')),
        body: ListView(
          children: [
            VrsticaNastavitve(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('Videz'),
              trailing: DropdownButton<TemaAplikacije>(
                key: const ValueKey('tehnik-tema'),
                value: n.tema,
                items: [for (final t in TemaAplikacije.values) DropdownMenuItem(value: t, child: Text(t.ime))],
                onChanged: (t) => t == null ? null : n.nastaviTemo(t),
              ),
            ),
            const Divider(),
            const NastavitveGovora(),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout),
              title: Text(prijava.email ?? 'Ni prijave'),
              trailing: prijava.email == null
                  ? null
                  : TextButton(onPressed: prijava.odjavi, child: const Text('Odjava')),
            ),
          ],
        ),
      );
    },
  );
}
