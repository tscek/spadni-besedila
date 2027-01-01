import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spadni_besedila/midi/midi.dart';
import 'package:spadni_besedila/midi/prenos.dart';
import 'package:spadni_besedila/midi/ukazi.dart';
import 'package:spadni_besedila/mikser/idca.dart';
import 'package:spadni_besedila/mikser/mikser.dart';
import 'package:spadni_besedila/mikser/osc.dart';
import 'package:spadni_besedila/mikser/pogled.dart';
import 'package:spadni_besedila/mikser/prenos.dart';
import 'package:spadni_besedila/nastavitve.dart';
import 'package:spadni_besedila/zasloni/intercom_okvir.dart';
import 'package:spadni_besedila/zasloni/mikser_nastavitve.dart';
import 'package:spadni_besedila/zasloni/mikser_okno.dart';
import 'package:spadni_besedila/zasloni/sestavi_xr.dart';

/// Simulator mešalke XR18: odgovarja na vprašanja (naslov brez argumenta), si zapomni nastavljeno.
class SimXr implements PrenosOsc {
  final stanje = <String, Object>{
    '/ch/01/config/name': 'Tomaž',
    '/ch/02/config/name': 'Matej',
    '/ch/01/config/color': 1,
    '/ch/01/config/icon': 41,
    for (final t in Trak.vsi) ...{
      t.fejder: 0.75,
      t.vklop: 1,
      if (t.jeVir) ...{t.lr: 1, t.posiljanje(1): 0.75},
    },
    '/ch/02/mix/fader': 0.5,
    '/headamp/01/gain': gainIzDb(20),
  };
  final nastavljeno = <Osc>[];

  /// Toliko prvih vprašanj ostane brez odgovora (izgubljeni paketi).
  int izgubi = 0;

  /// Miza ali omrežje je izpadlo: nič ne pride do aplikacije, dokler se vtičnica ne odpre znova.
  bool mrtva = false;
  int odprta = 0;
  final _iz = StreamController<Uint8List>.broadcast();
  String? ip;

  @override
  Stream<Uint8List> get prejeto => _iz.stream;

  @override
  Future<void> odpri(String ip, int vrata) async {
    this.ip = ip;
    odprta++;
  }

  @override
  void poslji(Uint8List bajti) {
    if (mrtva) return;
    for (final o in Osc.izBajtov(bajti)) {
      if (o.naslov == '/xremote') continue;
      if (o.naslov == '/xinfo') {
        _odgovori(const Osc('/xinfo', ['192.168.1.50', 'XR18', 'XR18', '1.18']));
      } else if (o.argumenti.isEmpty) {
        if (izgubi > 0) {
          izgubi--;
          continue;
        }
        if (stanje[o.naslov] case final v?) _odgovori(Osc(o.naslov, [v]));
      } else {
        stanje[o.naslov] = o.argumenti.first;
        nastavljeno.add(o);
      }
    }
  }

  void posljiSurovo(Uint8List b) => scheduleMicrotask(() => _iz.add(b));

  void _odgovori(Osc o) => scheduleMicrotask(() => _iz.add(o.vBajte()));

  /// Sprememba na mešalki (npr. v Mixing Stationu): /xremote jo pošlje aplikaciji.
  void spremeni(String naslov, Object v) {
    stanje[naslov] = v;
    _odgovori(Osc(naslov, [v]));
  }

  @override
  Future<void> zapri() async {}
}

class _PrenosMidi implements MidiPrenos {
  final poslano = <Uint8List>[];
  @override
  Future<List<NapravaMidi>> naprave() async => const [];
  @override
  Future<void> zacniIskanje() async {}
  @override
  void ustaviIskanje() {}
  @override
  Future<void> povezi(String id) async {}
  @override
  void prekini(String id) {}
  @override
  void poslji(Uint8List bajti, String id) => poslano.add(bajti);
  @override
  Stream<void> get spremembe => const Stream.empty();
  @override
  Stream<(String, Uint8List)> get prejeto => const Stream.empty();
}

Future<(Mikser, SimXr)> _povezan() async {
  final sim = SimXr();
  final m = Mikser()..ustvari = (() => sim);
  await Nastavitve.aplikacija.nastaviMikserIp('192.168.1.50');
  await m.preveri();
  await Future<void>.delayed(const Duration(milliseconds: 50));
  for (var i = 0; i < 100 && m.berem; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return (m, sim);
}

Map<String, dynamic> _json(Map<String, dynamic> m) => jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Nastavitve.aplikacija = Nastavitve()..mikserPrehod = 0;
    Mikser.pocakajPoKrogu = 20;
  });

  test('OSC: zapis in branje sporočila, svežnja in pretvorba dB', () {
    const o = Osc('/ch/01/mix/fader', [0.5]);
    final nazaj = Osc.izBajtov(o.vBajte()).single;
    expect(nazaj.naslov, '/ch/01/mix/fader');
    expect(nazaj.vrednost, 0.5);
    final s = Osc.izBajtov(const Osc('/ch/01/config/name', ['Vokal']).vBajte()).single;
    expect(s.vrednost, 'Vokal');
    expect(Osc.izBajtov(const Osc('/ch/01/mix/on', [0]).vBajte()).single.vrednost, 0);
    // Svežnj (#bundle) z dvema sporočiloma.
    final a = const Osc('/a', [1]).vBajte();
    final b = const Osc('/b', [2]).vBajte();
    final bb = BytesBuilder()
      ..add(const Osc('#bundle').vBajte().sublist(0, 8))
      ..add(Uint8List(8));
    for (final x in [a, b]) {
      bb
        ..add((ByteData(4)..setInt32(0, x.length)).buffer.asUint8List())
        ..add(x);
    }
    expect(Osc.izBajtov(bb.toBytes()).map((o) => o.naslov), ['/a', '/b']);

    expect(dbIzFejderja(0.75), closeTo(0, 0.01));
    expect(dbIzFejderja(0), double.negativeInfinity);
    expect(fejderIzDb(0), closeTo(0.75, 0.002));
    expect(dbIzFejderja(fejderIzDb(-10)), closeTo(-10, 0.1));
    expect(dbIzFejderja(fejderIzDb(-45)), closeTo(-45, 0.3));
    expect(dbBesedilo(double.negativeInfinity), '−∞');
  });

  test('povezava: prebere stanje, nastavi parameter in sliši spremembe z mešalke', () async {
    final (m, sim) = await _povezan();
    addTearDown(m.odklopi);
    expect(sim.ip, '192.168.1.50');
    expect(m.povezan, isTrue);
    expect(m.ime(Trak.vsi[0]), 'Tomaž');
    expect(m.ime(Trak.vsi[2]), 'Ch 3');
    expect(m.fejder('/ch/02/mix/fader'), 0.5);

    m.nastavi('/ch/01/mix/fader', 0.6);
    expect(sim.stanje['/ch/01/mix/fader'], closeTo(0.6, 0.0001));
    m.preklopi('/ch/03/mix/on');
    expect(sim.stanje['/ch/03/mix/on'], 0);

    // Fejder premaknjen v Mixing Stationu ali na mešalki: tudi v aplikaciji.
    sim.spremeni('/ch/05/mix/01/level', 0.3);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(m.fejder('/ch/05/mix/01/level'), closeTo(0.3, 0.0001));

    // Brez IP-ja se odklopi.
    await Nastavitve.aplikacija.nastaviMikserIp('');
    await m.preveri();
    expect(m.neposredno, isFalse);
    expect(m.povezan, isFalse);
  });

  test('ukazi XR: mute, mix on, fader, send, iDCA in neposreden OSC', () async {
    final (m, sim) = await _povezan();
    addTearDown(m.odklopi);
    m.izvediZapis('XR mute 1,3-4 on; XR mix 2 off; XR fader lr 0; XR send 5 aux2 -10; XR /ch/09/mix/on 0');
    expect(sim.stanje['/ch/01/mix/on'], 0);
    expect(sim.stanje['/ch/02/mix/on'], 1);
    expect(sim.stanje['/ch/03/mix/on'], 0);
    expect(sim.stanje['/ch/04/mix/on'], 0);
    expect(sim.stanje['/ch/02/mix/lr'], 0);
    expect(sim.stanje['/lr/mix/fader'] as double, closeTo(0.75, 0.002));
    expect(dbIzFejderja(sim.stanje['/ch/05/mix/02/level'] as double), closeTo(-10, 0.1));
    expect(sim.stanje['/ch/09/mix/on'], 0);
    m.izvediZapis('XR mute Matej preklopi; XR mute 1 off');
    expect(sim.stanje['/ch/02/mix/on'], 0);
    expect(sim.stanje['/ch/01/mix/on'], 1);
    // Neznani ukazi se preskočijo.
    expect(m.razcleniXr('XR karkoli 1 2; XR mute 99 on'), isEmpty);
  });

  test('iDCA: premakne trakove relativno, XR idca all 0 vrne na 0', () async {
    await Nastavitve.aplikacija.nastaviMikserSkupine([
      const Idca(ime: 'Vokala', trakovi: ['ch01', 'ch02']),
    ]);
    final (m, sim) = await _povezan();
    addTearDown(m.odklopi);
    m.izvediZapis('XR idca 1 3');
    expect(dbIzFejderja(sim.stanje['/ch/01/mix/fader'] as double), closeTo(3, 0.1));
    expect(dbIzFejderja(sim.stanje['/ch/02/mix/fader'] as double), closeTo(-7, 0.1));
    expect(m.idca[1], 3);
    // Ročni popravek med pesmijo ostane, vrne se le dvig iDCA.
    m.nastavi('/ch/02/mix/fader', fejderIzDb(-5));
    m.izvediZapis('XR idca all 0');
    expect(m.idca[1], 0);
    expect(dbIzFejderja(sim.stanje['/ch/01/mix/fader'] as double), closeTo(0, 0.15));
    expect(dbIzFejderja(sim.stanje['/ch/02/mix/fader'] as double), closeTo(-8, 0.15));
  });

  test('iDCA kot v Mixing Stationu: razmerja ob robu, −∞ in nazaj, mute vseh', () async {
    await Nastavitve.aplikacija.nastaviMikserSkupine([
      const Idca(ime: 'Vokala', trakovi: ['ch01', 'ch02']),
    ]);
    final (m, sim) = await _povezan();
    addTearDown(m.odklopi);
    double db(String n) => dbIzFejderja(sim.stanje[n] as double);
    m.nastavi('/ch/01/mix/fader', fejderIzDb(5));
    m.nastavi('/ch/02/mix/fader', fejderIzDb(-10));
    m.nastaviIdca(1, 10); // ch01 se ustavi na +10, ch02 gre na 0
    expect(db('/ch/01/mix/fader'), closeTo(10, 0.1));
    expect(db('/ch/02/mix/fader'), closeTo(0, 0.1));
    m.nastaviIdca(1, 0); // razmerje ostane: +5 in −10
    expect(db('/ch/01/mix/fader'), closeTo(5, 0.15));
    expect(db('/ch/02/mix/fader'), closeTo(-10, 0.15));
    m.nastaviIdca(1, -90);
    expect(sim.stanje['/ch/01/mix/fader'], 0.0);
    expect(sim.stanje['/ch/02/mix/fader'], 0.0);
    m.nastaviIdca(1, 0);
    expect(db('/ch/01/mix/fader'), closeTo(5, 0.15));
    expect(db('/ch/02/mix/fader'), closeTo(-10, 0.15));
    m.izvediZapis('XR idca 1 -inf');
    expect(m.idca[1], -90);
    m.nastaviIdca(1, 0);

    expect(m.idcaUtisan(1), isFalse);
    m.preklopiMuteIdca(1);
    expect(sim.stanje['/ch/01/mix/on'], 0);
    expect(sim.stanje['/ch/02/mix/on'], 0);
    expect(m.idcaUtisan(1), isTrue);
    m.preklopiMuteIdca(1);
    expect(sim.stanje['/ch/02/mix/on'], 1);
  });

  test('zavihki: privzeti iz starih nastavitev (izbrani trakovi, samo moj AUX)', () async {
    SharedPreferences.setMockInitialValues({
      'mikser_trakovi': ['ch03', 'ch01'],
      'mikser_aux': 3,
      'mikser_samo_aux': true,
      'mikser_skupine': jsonEncode([
        {
          'ime': 'V',
          'cilj': 'aux3',
          't': ['ch01'],
        },
      ]),
    });
    final n = Nastavitve();
    await n.nalozi();
    expect(n.mikserPogledi.first.id, 'aux3');
    expect(n.mikserPogledi.first.trakovi, ['idca1', 'ch03', 'ch01', 'bus3']);
    expect(n.mikserPogledi.where((p) => p.viden).map((p) => p.id), ['aux3']);
    await n.nastaviMikserPoglede([...n.mikserPogledi, const PogledMikserja(id: 'x', ime: 'Moj', aux: 3)]);
    final n2 = Nastavitve();
    await n2.nalozi();
    expect(n2.mikserPogledi.last.ime, 'Moj');
    expect(n2.mikserPogledi.last.aux, 3);
  });

  testWidgets('nastavitve: nov zavihek s trakovi, širina', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: MikserNastavitveZaslon()));
    expect(find.byKey(const ValueKey('mikser-samo-aux')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pogled-dodaj')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('pogled-ime')), 'In-ear');
    await tester.tap(find.byKey(const ValueKey('pogled-dodaj-ch02')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pogled-dodaj-ch01')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pogled-shrani')));
    await tester.pumpAndSettle();
    final p = Nastavitve.aplikacija.mikserPogledi.last;
    expect(p.ime, 'In-ear');
    expect(p.trakovi, ['ch02', 'ch01']);
    expect(find.text('In-ear'), findsOneWidget);
  });

  test('sledilec: stanje od vodje, spremembe gredo vodji; samodejni ukazi samo pri vodji', () async {
    final (vodja, sim) = await _povezan();
    addTearDown(vodja.odklopi);
    final sledilec = Mikser()..ustvari = (() => null);
    vodja.vsem = (j) => sledilec.prevzemi(_json(j));
    sledilec.vodji = (j) => vodja.odSledilca(_json(j));
    vodja.objavi();
    expect(sledilec.vidno, isTrue);
    expect(sledilec.povezan, isTrue);
    expect(sledilec.ime(Trak.vsi[1]), 'Matej');

    sledilec.nastavi('/ch/02/mix/03/level', 0.4);
    expect(sim.stanje['/ch/02/mix/03/level'], closeTo(0.4, 0.0001));
    sledilec.izvediZapis('XR mute 6 on', samodejno: true);
    expect(sim.stanje['/ch/06/mix/on'], 1);
    sledilec.izvediZapis('XR mute 6 on');
    expect(sim.stanje['/ch/06/mix/on'], 0);

    // Sprememba na mešalki pride do sledilca (zbrano v ~60 ms).
    sim.spremeni('/ch/07/mix/fader', 0.2);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(sledilec.fejder('/ch/07/mix/fader'), closeTo(0.2, 0.0001));

    sledilec.pozabi();
    expect(sledilec.vidno, isFalse);
    expect(sledilec.stanje, isEmpty);
  });

  test('MIDI makro z ukazom XR gre mešalki, ne na MIDI', () async {
    final klici = <(String, bool)>[];
    final midi = Midi(_PrenosMidi())..xr = (z, s) => klici.add((z, s));
    final k = KnjiznicaMidi(
      makri: [
        Makro(ime: 'Intercom', koraki: ['XR mix 1-4 off', 'CC 1 7 100']),
      ],
    );
    final ukazi = k.razsiri('Intercom');
    expect(ukazi.map((u) => u.ukaz.zapis), ['XR mix 1-4 off', 'CC 1 7 100']);
    expect(ukazi.first.ukaz.opis(), 'Mešalka · XR mix 1-4 off');
    await midi.poslji(ukazi, knjiznica: k);
    await midi.poslji(k.razsiri('XR mute 2 on'), samodejno: true);
    expect(klici, [('XR mix 1-4 off', false), ('XR mute 2 on', true)]);
  });

  testWidgets('okno mešalke: imena, mute, mix on, zavihek AUX, svoj zavihek in fit', (tester) async {
    late Mikser m;
    late SimXr sim;
    await tester.runAsync(() async => (m, sim) = await _povezan());
    final prej = Mikser.aplikacija;
    Mikser.aplikacija = m;
    addTearDown(() => Mikser.aplikacija = prej);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox(height: 420, child: MikserOkno())),
      ),
    );
    expect(find.text('Tomaž'), findsOneWidget);
    expect(find.byKey(const ValueKey('mikser-ni-povezave')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mute-ch01')));
    await tester.tap(find.byKey(const ValueKey('lr-ch01')));
    expect(sim.stanje['/ch/01/mix/on'], 0);
    expect(sim.stanje['/ch/01/mix/lr'], 0);

    // Vlečenje fejderja premakne pošiljanje na izbrani AUX (dotik sam ne).
    // Mix on je zgoraj, mute spodaj.
    expect(
      tester.getCenter(find.byKey(const ValueKey('lr-ch01'))).dy,
      lessThan(tester.getCenter(find.byKey(const ValueKey('mute-ch01'))).dy - 100),
    );
    await tester.tap(find.byKey(const ValueKey('mikser-pogled-aux2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('fejder-ch01')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(sim.nastavljeno.where((o) => o.naslov == '/ch/01/mix/02/level'), isEmpty);
    await tester.drag(find.byKey(const ValueKey('fejder-ch01')), const Offset(0, -60));
    await tester.pump();
    expect(sim.nastavljeno.where((o) => o.naslov == '/ch/01/mix/02/level'), isNotEmpty);
    expect(find.byKey(const ValueKey('lr-ch01')), findsNothing);

    // Svoj zavihek: trakovi v izbranem vrstnem redu (tudi FX send in master), drugi zavihki skriti, fit.
    await tester.runAsync(() async {
      final n = Nastavitve.aplikacija;
      await n.nastaviMikserPoglede([
        for (final p in n.mikserPogledi) p.kopija(viden: false),
        const PogledMikserja(id: 'urg', ime: 'Urgentno', trakovi: ['ch05', 'fx1', 'fxs1', 'lr']),
      ]);
      await n.nastaviMikserSirino(-1);
    });
    await tester.pump();
    expect(find.text('Urgentno'), findsOneWidget);
    expect(find.byKey(const ValueKey('mikser-pogled-lr')), findsNothing);
    final x = [
      for (final id in ['ch05', 'fx1', 'fxs1', 'lr']) tester.getCenter(find.byKey(ValueKey('trak-$id'))).dx,
    ];
    expect(x, orderedEquals([...x]..sort()));
    expect(find.byKey(const ValueKey('trak-ch01')), findsNothing);
    // Fit: vsi štirje trakovi so na zaslonu (800 px).
    expect(x.last, lessThan(800));
    expect(tester.getSize(find.byKey(const ValueKey('trak-ch05'))).width, greaterThan(150));
    expect(find.byKey(const ValueKey('lr-fxs1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mute-fxs1')));
    expect(sim.stanje['/fxsend/1/mix/on'], 0);
    await tester.runAsync(m.odklopi);
    await tester.pump(const Duration(seconds: 1));
    MikserPrikaz.pogled.value = null;
  });

  test('prehodi: fejder v 1 s, 0s takoj, relativni fader in gain', () async {
    final (m, sim) = await _povezan();
    addTearDown(m.odklopi);
    Nastavitve.aplikacija.mikserPrehod = 1000;
    m.izvediZapis('XR fader 1 -20');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final vmes = dbIzFejderja(sim.stanje['/ch/01/mix/fader'] as double);
    expect(vmes, lessThan(-1));
    expect(vmes, greaterThan(-19));
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(dbIzFejderja(sim.stanje['/ch/01/mix/fader'] as double), closeTo(-20, 0.2));

    m.izvediZapis('XR fader 3 -inf 0s; XR fader 4 -=6 0s; XR gain 1 +=5 0s');
    expect(sim.stanje['/ch/03/mix/fader'], 0.0);
    expect(dbIzFejderja(sim.stanje['/ch/04/mix/fader'] as double), closeTo(-6, 0.2));
    expect(dbIzGaina(sim.stanje['/headamp/01/gain'] as double), closeTo(25, 0.01));

    // Ročni premik ustavi prehod.
    m.izvediZapis('XR fader 5 -30 2s');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    m.nastavi('/ch/05/mix/fader', 0.6);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(sim.stanje['/ch/05/mix/fader'], closeTo(0.6, 0.0001));
  });

  test('branje mize: izgubljeni odgovori se preberejo znova; gain brez vrednosti se najprej prebere', () async {
    final sim = SimXr()..izgubi = 60;
    final m = Mikser()..ustvari = (() => sim);
    addTearDown(m.odklopi);
    await Nastavitve.aplikacija.nastaviMikserIp('192.168.1.50');
    await m.preveri();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(m.povezan, isTrue);
    for (var i = 0; i < 250 && m.berem; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(m.berem, isFalse);
    expect(m.ime(Trak.vsi[0]), 'Tomaž');
    expect(m.ikona(Trak.vsi[0]), 41);
    expect(m.fejder('/ch/02/mix/fader'), 0.5);
    for (final t in Trak.vsi) {
      expect(m.stanje[t.fejder], isNotNull, reason: t.fejder);
    }

    // Gain, ki ga aplikacija nima: najprej ga vpraša, nato prišteje.
    m.stanje.remove('/headamp/01/gain');
    m.izvediZapis('XR gain 1 +=5 0s');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(dbIzGaina(sim.stanje['/headamp/01/gain'] as double), closeTo(25, 0.01));
  });

  testWidgets('okno mešalke: + doda zavihek, dolg pritisk ga uredi', (tester) async {
    late Mikser m;
    await tester.runAsync(() async => (m, _) = await _povezan());
    final prej = Mikser.aplikacija;
    Mikser.aplikacija = m;
    addTearDown(() => Mikser.aplikacija = prej);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox(height: 420, child: MikserOkno())),
      ),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('mikser-nov-pogled')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mikser-nov-pogled')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pogled-shrani')));
    await tester.pumpAndSettle();
    final nov = Nastavitve.aplikacija.mikserPogledi.last;
    expect(nov.ime, 'Nov zavihek');
    expect(MikserPrikaz.pogled.value, nov.id);
    expect(find.byKey(ValueKey('mikser-pogled-${nov.id}')), findsOneWidget);

    await tester.ensureVisible(find.byKey(ValueKey('mikser-pogled-${nov.id}')));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(ValueKey('mikser-pogled-${nov.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pogled-izbrisi')));
    await tester.pumpAndSettle();
    expect(Nastavitve.aplikacija.mikserPogledi.any((p) => p.id == nov.id), isFalse);
    await tester.runAsync(m.odklopi);
  });

  test('izpad mize: po tišini se vtičnica odpre znova in povezava se vrne', () async {
    Mikser.utripPo = const Duration(milliseconds: 40);
    Mikser.tisinaPo = const Duration(milliseconds: 120);
    Mikser.ponovnoPo = const Duration(milliseconds: 100);
    addTearDown(() {
      Mikser.utripPo = const Duration(seconds: 4);
      Mikser.tisinaPo = const Duration(seconds: 10);
      Mikser.ponovnoPo = const Duration(seconds: 8);
    });
    final (m, sim) = await _povezan();
    addTearDown(m.odklopi);
    expect(m.povezan, isTrue);
    final prej = sim.odprta;
    sim.mrtva = true;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(m.povezan, isFalse);
    expect(sim.odprta, greaterThan(prej));
    sim.mrtva = false;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(m.povezan, isTrue);
  });

  test('DCA mize in pošiljanje na efekt', () async {
    final (m, sim) = await _povezan();
    addTearDown(m.odklopi);
    expect(m.razcleniXr('XR dca 1,2 -10').map((k) => k.naslov), ['/dca/1/fader', '/dca/2/fader']);
    expect(m.razcleniXr('XR send 11 fx1 -inf').single.naslov, '/ch/11/mix/07/level');
    expect(m.razcleniXr('XR send 11 fx4 -=10').single.naslov, '/ch/11/mix/10/level');
    expect(m.razcleniXr('XR send 11 fx5 -10'), isEmpty);
    expect(m.razcleniXr('XR send 11 aux7 -10'), isEmpty);
    m.izvediZapis('XR dca 1 -10 0s; XR dca 2 mute on; XR send 3 fx2 -inf 0s');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(dbIzFejderja(sim.stanje['/dca/1/fader'] as double), closeTo(-10, 0.2));
    expect(sim.stanje['/dca/2/on'], 0);
    expect(sim.stanje['/ch/03/mix/08/level'], 0.0);
    // Sestavljalnik: zapis se prebere in sestavi nazaj.
    expect(zetonTraku(Trak.zId('dca3')!), 'dca3');
  });

  test('tonski tehnik: brez dovoljenja vodja zavrne spremembe; administrator dovoli za 24 ur', () async {
    final (vodja, sim) = await _povezan();
    addTearDown(vodja.odklopi);
    final tehnik = Mikser()
      ..ustvari = (() => null)
      ..jeTehnik = () => true;
    vodja.vsem = (j) => tehnik.prevzemi(_json(j));
    tehnik.vodji = (j) => vodja.odSledilca(_json(j));
    vodja.objavi();
    expect(tehnik.zaklenjenTehniku, isTrue);
    expect(tehnik.pripravljen, isFalse);
    tehnik.nastavi('/ch/05/mix/on', 0);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sim.stanje['/ch/05/mix/on'], isNot(0));
    // Administrator (na vodji) dovoli: tehnik to izve in sme urejati.
    vodja.dovoliTehniku(true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(tehnik.tehnikSme, isTrue);
    expect(tehnik.zaklenjenTehniku, isFalse);
    tehnik.nastavi('/ch/05/mix/on', 0);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sim.stanje['/ch/05/mix/on'], 0);
    expect(
      Nastavitve.aplikacija.mikserTehnikDo,
      greaterThan(DateTime.now().add(const Duration(hours: 23)).millisecondsSinceEpoch),
    );
    // Tehnik si dovoljenja ne more dati sam.
    vodja.dovoliTehniku(false);
    tehnik.dovoliTehniku(true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(vodja.tehnikSme, isFalse);
  });

  test('seznam kanalov s presledki za vejico', () {
    final m = Mikser();
    expect(m.razcleniXr('XR mix 1, 2, 4 off').map((k) => k.naslov), [
      '/ch/01/mix/lr',
      '/ch/02/mix/lr',
      '/ch/04/mix/lr',
    ]);
    expect(m.razcleniXr('XR fader 3, 5 -=10').map((k) => k.za), [-10, -10]);
  });

  test('intercom: zapomni vrednosti, izvede ukaze, ob izklopu ali ŠPILEJ vrne; prek vodje', () async {
    final (vodja, sim) = await _povezan();
    addTearDown(vodja.odklopi);
    vodja.mojeIme = () => 'Tomaž';
    await Nastavitve.aplikacija.nastaviIntercomUkazi('XR mix 1 off; XR gain 1 +=5; XR send 3 aux1 -=10');
    vodja.intercom();
    expect(vodja.govorijo, ['Tomaž']);
    expect(vodja.mojIntercom, isTrue);
    expect(sim.stanje['/ch/01/mix/lr'], 0);
    expect(dbIzGaina(sim.stanje['/headamp/01/gain'] as double), closeTo(25, 0.01));
    expect(dbIzFejderja(sim.stanje['/ch/03/mix/01/level'] as double), closeTo(-10, 0.2));
    vodja.intercom();
    expect(vodja.govorijo, isEmpty);
    expect(sim.stanje['/ch/01/mix/lr'], 1);
    expect(dbIzGaina(sim.stanje['/headamp/01/gain'] as double), closeTo(20, 0.01));
    expect(sim.stanje['/ch/03/mix/01/level'], closeTo(0.75, 0.001));

    // Izklop vrne z istim časom prehoda kot vklop: 0s = takoj, tudi ko je privzeti prehod 1 s.
    Nastavitve.aplikacija.mikserPrehod = 1000;
    await Nastavitve.aplikacija.nastaviIntercomUkazi('XR send 3 aux1 -inf 0s');
    vodja.intercom();
    expect(sim.stanje['/ch/03/mix/01/level'], 0.0);
    vodja.intercom();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(sim.stanje['/ch/03/mix/01/level'], closeTo(0.75, 0.001));
    Nastavitve.aplikacija.mikserPrehod = 0;

    // Sledilec pošlje svoje ukaze vodji, okvir vidijo vsi.
    final sledilec = Mikser()
      ..ustvari = (() => null)
      ..mojeIme = () => 'Matej';
    vodja.vsem = (j) => sledilec.prevzemi(_json(j));
    sledilec.vodji = (j) => vodja.odSledilca(_json(j));
    vodja.objavi();
    await Nastavitve.aplikacija.nastaviIntercomUkazi('XR mix 2 off');
    sledilec.intercom();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(vodja.govorijo, ['Matej']);
    expect(sledilec.govorijo, ['Matej']);
    expect(sledilec.mojIntercom, isTrue);
    expect(sim.stanje['/ch/02/mix/lr'], 0);
    vodja.izklopiIntercome();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(sim.stanje['/ch/02/mix/lr'], 1);
    expect(sledilec.govorijo, isEmpty);
  });

  testWidgets('brez mešalke: okno sivo z vsemi trakovi, nič se ne pošlje; okvir intercoma', (tester) async {
    final m = Mikser()..ustvari = (() => null);
    final prej = Mikser.aplikacija;
    Mikser.aplikacija = m;
    addTearDown(() => Mikser.aplikacija = prej);
    final poslano = <Map<String, dynamic>>[];
    m.vodji = poslano.add;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              SizedBox(height: 420, child: MikserOkno()),
              Positioned.fill(child: IntercomOkvir()),
            ],
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('mikser-ni-povezave')), findsOneWidget);
    expect(find.byKey(const ValueKey('trak-ch01')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mute-ch01')));
    await tester.drag(find.byKey(const ValueKey('fejder-ch01')), const Offset(0, -60));
    await tester.pump();
    expect(poslano, isEmpty);
    expect(find.byKey(const ValueKey('intercom-okvir')), findsNothing);

    m.prevzemi({
      'intercom': ['Tomaž'],
    });
    await tester.pump();
    expect(find.text('Intercom: Tomaž'), findsOneWidget);
  });

  test('efekt FX v makru ni MIDI', () {
    final u = razcleniUkaz('FX Aplavz')!;
    expect(u.xr, 'FX Aplavz');
    expect(u.opis(), 'Efekt FX · Aplavz');
  });

  testWidgets('urejevalnik ukaza za mešalko: vrsta, kanali, vrednost, čas prehoda', (tester) async {
    String? rezultat;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => rezultat = await sestaviXr(c, zacetni: 'XR fader 1,3 -=6 2s'),
            child: const Text('odpri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('odpri'));
    await tester.pumpAndSettle();
    // Prebere obstoječ zapis.
    expect(find.text('XR fader 1,3 -=6 2s'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('xr-trak-ch02')));
    await tester.pump();
    expect(find.text('XR fader 1,2,3 -=6 2s'), findsOneWidget);
    // Mute: brez časa prehoda.
    await tester.tap(find.byKey(const ValueKey('xr-vrsta')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mute').last);
    await tester.pumpAndSettle();
    expect(find.text('XR mute 1,2,3 off'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('xr-dodaj')));
    await tester.pumpAndSettle();
    expect(rezultat, 'XR mute 1,2,3 off');
    expect(Mikser().razcleniXr(rezultat!).length, 3);
  });

  test('merilniki: /meters/1 samo z odprtim oknom, sledilcu prek vodje', () async {
    final (vodja, sim) = await _povezan();
    addTearDown(vodja.odklopi);
    final sledilec = Mikser()..ustvari = (() => null);
    vodja.vsem = (j) => sledilec.prevzemi(_json(j));
    sledilec.vodji = (j) => vodja.odSledilca(_json(j));
    expect(sim.prejeto.isBroadcast, isTrue);
    sledilec.merilniki(true);
    addTearDown(() => sledilec.merilniki(false));
    // Paket /meters/1: blob z int32 številom vrednosti in int16 (dB × 256), little-endian.
    final vrednosti = ByteData(4 + 40 * 2)..setInt32(0, 40, Endian.little);
    for (var i = 0; i < 40; i++) {
      vrednosti.setInt16(4 + i * 2, -60 * 256, Endian.little);
    }
    vrednosti.setInt16(4, -6 * 256, Endian.little); // kanal 1: −6 dB
    final blob = vrednosti.buffer.asUint8List();
    final b = BytesBuilder()
      ..add(const Osc('/meters/1').vBajte().sublist(0, 12))
      ..add(utf8.encode(',b'))
      ..add([0, 0])
      ..add((ByteData(4)..setInt32(0, blob.length)).buffer.asUint8List())
      ..add(blob);
    sim.posljiSurovo(b.toBytes());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(vodja.meritve.value['ch01'], closeTo(0.9, 0.01));
    expect(sledilec.meritve.value['ch01'], closeTo(0.9, 0.01));
    expect(vodja.meritve.value['ch02'] ?? 0, 0);
  });
}
