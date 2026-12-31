import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spadni_besedila/glasba/datoteke.dart';
import 'package:spadni_besedila/glasba/glasba.dart';
import 'package:spadni_besedila/midi/ukazi.dart';
import 'package:spadni_besedila/nastavitve.dart';
import 'package:spadni_besedila/uvodi.dart' show IzhodZvoka;

class _Deck implements PredvajalnikGlasbe {
  String? pot;
  bool igra = false;
  double g = 1;
  final poz = StreamController<Duration>.broadcast(sync: true);
  final kon = StreamController<void>.broadcast(sync: true);
  final tis = StreamController<void>.broadcast(sync: true);

  @override
  Future<Duration?> odpri(String p) async {
    pot = p;
    return const Duration(seconds: 100);
  }

  @override
  Future<void> predvajaj() async => igra = true;
  @override
  Future<void> pavza() async => igra = false;
  @override
  Future<void> ustavi() async => igra = false;
  @override
  Future<void> glasnost(double v) async => g = v;
  @override
  Stream<Duration> get pozicija => poz.stream;
  @override
  Stream<void> get konec => kon.stream;
  @override
  Stream<void> get tisina => tis.stream;
  @override
  Stream<String> get napake => const Stream.empty();
  @override
  Future<void> nastavi({required String izhod, required bool mono, required bool izenaci}) async {}
  @override
  Future<List<IzhodZvoka>> izhodi() async => const [];
  @override
  void zapri() {}
}

Future<(Glasba, List<_Deck>)> _glasba({
  NacinPlayliste nacin = NacinPlayliste.ponavljaj,
  int? xf = 0,
  bool shuffle = false,
}) async {
  await Nastavitve.aplikacija.nastaviGlasbaPlayliste(
    jsonEncode([
      Playlista(id: 'n', ime: 'Narodne', mape: const ['/n'], shuffle: shuffle, nacin: nacin, crossfade: xf).vJson(),
      const Playlista(id: 'z', ime: 'Zabavne', mape: ['/z'], shuffle: false).vJson(),
    ]),
  );
  final decki = <_Deck>[];
  final g = Glasba()
    ..mozno = (() => true)
    ..ustvari = (() {
      final d = _Deck();
      decki.add(d);
      return d;
    })
    ..preberi = ((m) async => m.contains('/z') ? ['/z/Zabavna.mp3'] : ['/n/A.mp3', '/n/B.mp3', '/n/C.mp3'])
    ..pripravi();
  return (g, decki);
}

Future<void> _pocakaj([int ms = 20]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Nastavitve.aplikacija = Nastavitve()
      ..glasbaTu = true
      ..glasbaFade = 0;
  });

  test('razčlenitev ukazov GLASBA in opis v makru', () {
    expect(Glasba.razcleni('GLASBA predvajaj; GLASBA glasnost 0 3s pavza; GLASBA playlista Narodne pesmi'), [
      {'akcija': 'predvajaj'},
      {'akcija': 'glasnost', 'g': 0.0, 'ms': 3000, 'pavza': true},
      {'akcija': 'playlista', 'p': 'Narodne pesmi'},
    ]);
    expect(Glasba.razcleni('GLASBA glasnost +=10').single['za'], closeTo(0.1, 0.0001));
    final u = razcleniUkaz('GLASBA naslednja')!;
    expect(u.xr, 'GLASBA naslednja');
    expect(u.opis(), 'Glasba · naslednja');
  });

  test('fade: predvajaj postopno gor, pavza postopno dol, »0s« takoj; predvajaj med fade outom', () async {
    Nastavitve.aplikacija.glasbaFade = 300;
    expect(Glasba.razcleni('GLASBA pavza 0s; GLASBA predvajaj 1,5s'), [
      {'akcija': 'pavza', 'ms': 0},
      {'akcija': 'predvajaj', 'ms': 1500},
    ]);
    final (g, d) = await _glasba();
    addTearDown(g.dispose);
    g.predvajaj();
    await _pocakaj(30);
    expect(g.igra, isTrue);
    expect(d[0].g, lessThan(0.5));
    await _pocakaj(400);
    expect(d[0].g, closeTo(g.glasnost, 0.01));

    g.pavza();
    await _pocakaj(150);
    expect(d[0].igra, isTrue);
    expect(d[0].g, lessThan(g.glasnost));
    // Predvajaj med fade outom: nazaj gor, brez pavze.
    g.preklopi();
    await _pocakaj(450);
    expect(d[0].igra, isTrue);
    expect(d[0].g, closeTo(g.glasnost, 0.01));

    g.izvediZapis('GLASBA pavza 0s');
    await _pocakaj();
    expect(d[0].igra, isFalse);
    expect(g.igra, isFalse);
  });

  test('ponavljanje: po koncu naslednja, po zadnji spet od začetka', () async {
    final (g, d) = await _glasba();
    addTearDown(g.dispose);
    g.predvajaj();
    await _pocakaj();
    expect(g.igra, isTrue);
    expect(g.zdaj, 'A');
    expect(g.naslednja, 'B');
    d[0].kon.add(null);
    await _pocakaj();
    expect(g.zdaj, 'B');
    d[0].kon.add(null);
    await _pocakaj();
    d[0].kon.add(null);
    await _pocakaj();
    expect(g.zdaj, 'A');
    expect(g.igra, isTrue);
  });

  test('ena pesem: po koncu tišina; do konca: po zadnji tišina', () async {
    var (g, d) = await _glasba(nacin: NacinPlayliste.enaPesem);
    g.predvajaj();
    await _pocakaj();
    d[0].kon.add(null);
    await _pocakaj();
    expect(g.igra, isFalse);
    g.predvajaj();
    await _pocakaj();
    expect(g.zdaj, 'B');
    g.dispose();

    SharedPreferences.setMockInitialValues({});
    (g, d) = await _glasba(nacin: NacinPlayliste.enkrat);
    addTearDown(g.dispose);
    g.predvajaj();
    await _pocakaj();
    for (var i = 0; i < 3; i++) {
      d[0].kon.add(null);
      await _pocakaj();
    }
    expect(g.igra, isFalse);
    // Ročni ▶ po koncu začne playlisto znova.
    g.predvajaj();
    await _pocakaj();
    expect(g.igra, isTrue);
    expect(g.zdaj, 'A');
    // Naslednja med pavzo tudi zaigra.
    g.pavza();
    await _pocakaj();
    g.naslednjaPesem();
    await _pocakaj();
    expect(g.igra, isTrue);
    expect(g.zdaj, 'B');
  });

  test('oddaljena naprava pošlje preklopi, odloči naprava, ki predvaja', () async {
    final g = Glasba()..mozno = (() => false);
    addTearDown(g.dispose);
    final poslano = <Map<String, dynamic>>[];
    g.vodji = poslano.add;
    g.prevzemi({'igra': true});
    g.preklopi();
    expect(poslano.single['akcija'], 'preklopi');
  });

  test('crossfade: pred koncem začne naslednjo na drugem predvajalniku in staro utiša', () async {
    final (g, d) = await _glasba(xf: 1);
    addTearDown(g.dispose);
    g.predvajaj();
    await _pocakaj();
    d[0].poz.add(const Duration(seconds: 50));
    expect(d.length, 1);
    d[0].poz.add(const Duration(milliseconds: 99200));
    await _pocakaj(300);
    expect(d.length, 2);
    expect(d[1].pot, '/n/B.mp3');
    expect(d[1].igra, isTrue);
    expect(d[0].g, lessThan(0.8));
    expect(d[1].g, greaterThan(0));
    await _pocakaj(900);
    expect(d[0].igra, isFalse);
    expect(d[1].g, closeTo(0.8, 0.01));
    expect(g.zdaj, 'B');
  });

  test('makro utiša in ustavi; ročni ▶ vrne običajno glasnost; playback utiša', () async {
    final (g, d) = await _glasba();
    addTearDown(g.dispose);
    g.izvediZapis('GLASBA predvajaj');
    await _pocakaj();
    g.izvediZapis('GLASBA glasnost 0 0.3s pavza');
    await _pocakaj(450);
    expect(g.glasnost, 0);
    expect(g.igra, isFalse);
    expect(d[0].igra, isFalse);
    g.preklopi();
    await _pocakaj(2200);
    expect(g.igra, isTrue);
    expect(g.glasnost, closeTo(0.8, 0.01));
    expect(g.zdaj, 'A');

    g.utisajZaPlayback();
    await _pocakaj(2200);
    expect(g.igra, isFalse);
  });

  test('menjava playliste med igranjem preide na novo; tablica upravlja prek vodje', () async {
    final (g, d) = await _glasba();
    addTearDown(g.dispose);
    final tablica = Glasba()..mozno = (() => false);
    g.vsem = (j) => tablica.prevzemi(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
    tablica.vodji = (u) => g.odSledilca(jsonDecode(jsonEncode(u)) as Map<String, dynamic>);
    g.objavi();
    expect(tablica.vidno, isTrue);
    expect(tablica.seznamPlaylist.map((p) => p.ime), ['Narodne', 'Zabavne']);
    tablica.preklopi();
    await _pocakaj();
    expect(g.igra, isTrue);
    expect(tablica.zdaj, 'A');
    tablica.izberiPlaylisto('z');
    await _pocakaj();
    expect(g.zdaj, 'Zabavna');
    expect(tablica.playlista, 'z');
    tablica.naslednjaPesem();
    await _pocakaj();
    expect(tablica.zdaj, 'Zabavna');
    tablica.izvediZapis('GLASBA pavza');
    await _pocakaj();
    expect(g.igra, isFalse);
  });
}
