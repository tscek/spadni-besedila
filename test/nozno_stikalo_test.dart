import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/midi/luci.dart';
import 'package:spadni_besedila/midi/ukazi.dart';
import 'package:spadni_besedila/stikalo/nozno_stikalo.dart';
import 'package:spadni_besedila/zasloni/stikalo_zaslon.dart';

const _cc = [20, 21, 22, 23];

ProfilStikala _chocolate() => ProfilStikala.chocolate().kopija(
  signali: [
    for (final c in _cc)
      SignalGumba(dol: 'B0 ${c.toRadixString(16).toUpperCase()} 7F', gor: 'B0 ${c.toRadixString(16).toUpperCase()} 00'),
  ],
);

(NoznaStikala, List<String>) _stikala([ProfilStikala? p]) {
  final s = NoznaStikala(shrani: false)..profili = [p ?? _chocolate()];
  final izvedeno = <String>[];
  s.izvedi = izvedeno.add;
  return (s, izvedeno);
}

bool _dol(NoznaStikala s, int i) => s.prejmi([0xB0, _cc[i], 127], 'M-VAVE Chocolate Plus');
bool _gor(NoznaStikala s, int i) => s.prejmi([0xB0, _cc[i], 0], 'M-VAVE Chocolate Plus');

void main() {
  testWidgets('kratek in dolg pritisk, preklop, držanje, brez zamika brez para', (t) async {
    final (s, iz) = _stikala();
    // Gumb 4: kratek = naslednja luč, dolg ob spustu = naslednja pesem in Med komadi.
    expect(_dol(s, 3), isTrue);
    await t.pump(const Duration(milliseconds: 100));
    _gor(s, 3);
    expect(iz, ['Luči Ples naprej']);
    _dol(s, 3);
    await t.pump(const Duration(milliseconds: 700));
    expect(iz.length, 1);
    _gor(s, 3);
    expect(iz.last, 'DEJANJE naslednja; Luči Med komadi naprej');
    // Gumb 3: klik vklopi, klik izklopi; držanje drži strobo do spusta.
    iz.clear();
    for (var i = 0; i < 2; i++) {
      _dol(s, 2);
      await t.pump(const Duration(milliseconds: 80));
      _gor(s, 2);
    }
    expect(iz, ['Luči Strobo vse ON', 'Luči Strobo vse OFF']);
    iz.clear();
    _dol(s, 2);
    await t.pump(const Duration(milliseconds: 600));
    expect(iz, ['Luči Strobo vse ON']);
    _gor(s, 2);
    expect(iz, ['Luči Strobo vse ON', 'Luči Strobo vse OFF']);
    // Gumb 2: intercom med držanjem (par 1+2 in 2+3: čaka ~60 ms na soseda).
    iz.clear();
    _dol(s, 1);
    expect(iz, isEmpty);
    await t.pump(const Duration(milliseconds: 70));
    expect(iz, ['DEJANJE intercomVklop']);
    await t.pump(const Duration(seconds: 2));
    _gor(s, 1);
    expect(iz.last, 'DEJANJE intercomIzklop');
    // Neznan signal gre naprej (stara stikala).
    expect(s.prejmi([0x90, 60, 100], 'Chocolate'), isFalse);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('para gumbov odpreta meni, varovalka vrne domov, samodejno domov', (t) async {
    final (s, iz) = _stikala();
    final p = s.profili.single;
    expect(s.meniZa(p)!.id, 'domov');
    _dol(s, 0);
    await t.pump(const Duration(milliseconds: 20));
    _dol(s, 1);
    await t.pump(const Duration(milliseconds: 100));
    _gor(s, 0);
    _gor(s, 1);
    expect(s.meniZa(p)!.id, 'luci');
    expect(iz, isEmpty); // posamezna gumba se nista sprožila
    // V meniju Luči: 3+4 drži = domov (varovalka).
    _dol(s, 2);
    _dol(s, 3);
    await t.pump(const Duration(milliseconds: 600));
    _gor(s, 3);
    _gor(s, 2);
    expect(s.meniZa(p)!.id, 'domov');
    // Samodejno domov po nastavljenem času.
    s.profili = [p.kopija(samodejnoDomov: true, domovSek: 3)];
    final q = s.profili.single;
    s.pojdiNa(q, 'miza');
    expect(s.doDomov, isNotNull);
    await t.pump(const Duration(seconds: 4));
    expect(s.meniZa(q)!.id, 'domov');
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('dvojni pritisk čaka le na gumbu z dvojnim; ponavljanje med držanjem', (t) async {
    final p = ProfilStikala(
      id: 'x',
      ime: 'X',
      signali: const [
        SignalGumba(dol: 'B0 14 7F', gor: 'B0 14 00'),
        SignalGumba(dol: 'B0 15 7F', gor: 'B0 15 00'),
      ],
      stolpcev: 2,
      meniji: const [
        MeniStikala(
          id: 'm',
          ime: 'M',
          gumbi: {
            '0': FunkcijaGumba(akcije: {DogodekGumba.klik: 'ena', DogodekGumba.dvojni: 'dva'}),
            '1': FunkcijaGumba(akcije: {DogodekGumba.klik: 'klik', DogodekGumba.ponavljaj: 'še'}),
          },
        ),
      ],
    );
    final (s, iz) = _stikala(p);
    _dol(s, 0);
    _gor(s, 0);
    expect(iz, isEmpty);
    await t.pump(const Duration(milliseconds: 350));
    expect(iz, ['ena']);
    _dol(s, 0);
    _gor(s, 0);
    await t.pump(const Duration(milliseconds: 100));
    _dol(s, 0);
    _gor(s, 0);
    expect(iz, ['ena', 'dva']);
    iz.clear();
    _dol(s, 1);
    await t.pump(const Duration(milliseconds: 1050));
    _gor(s, 1);
    expect(iz.where((x) => x == 'še').length, greaterThanOrEqualTo(2));
    expect(iz, isNot(contains('klik')));
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('učenje gumba: pritisk in spust', (t) async {
    final (s, _) = _stikala(ProfilStikala.chocolate());
    s.uci('chocolate', 2);
    expect(s.prejmi([0xC0, 5], 'karkoli'), isTrue);
    expect(s.prejmi([0xB0, 9, 0], 'karkoli'), isTrue);
    expect(s.profili.single.signal(2).dol, 'C0 05');
    expect(s.profili.single.signal(2).gor, 'B0 09 00');
    expect(s.ucim, isNull);
    // Stikalo brez sporočila ob spustu: po 1,5 s konec učenja.
    s.uci('chocolate', 0);
    s.prejmi([0xB0, 1, 127], 'x');
    await t.pump(const Duration(seconds: 2));
    expect(s.ucim, isNull);
    expect(s.profili.single.signal(0).gor, '');
    final j = NoznaStikala(shrani: false)..izJson(s.vJson());
    expect(j.profili.single.meniji.length, 4);
    expect(j.profili.single.signal(2).dol, 'C0 05');
  });

  testWidgets('pogled stikala: polja, mostički parov, dotik sproži funkcijo', (t) async {
    final (s, iz) = _stikala();
    NoznaStikala.aplikacija = s;
    s.prikazan.value = true;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: PogledStikala(nastavitve: () {}),
          ),
        ),
      ),
    );
    expect(find.text('Domov'), findsWidgets);
    expect(find.text('Naslednja luč'), findsOneWidget);
    expect(find.text('⏱ naslednja pesem'), findsOneWidget);
    expect(find.byKey(const ValueKey('stikalo-polje-0+1')), findsOneWidget);
    // Most para je nad režo med gumboma.
    final most = t.getCenter(find.byKey(const ValueKey('stikalo-polje-0+1'))).dx;
    final g1 = t.getRect(find.byKey(const ValueKey('stikalo-polje-0')));
    final g2 = t.getRect(find.byKey(const ValueKey('stikalo-polje-1')));
    expect(most, closeTo((g1.right + g2.left) / 2, 2));
    await t.tap(find.byKey(const ValueKey('stikalo-polje-3')));
    await t.pump();
    expect(iz, ['Luči Ples naprej']);
    await t.tap(find.byKey(const ValueKey('stikalo-polje-1+2')));
    await t.pump();
    expect(find.text('Mešalka'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    NoznaStikala.aplikacija = NoznaStikala();
  });

  test('luči: shrani samo skupino v isti preset, vse luči med presetom prek centra', () {
    final l = ShranjeneLuci();
    PoslaniUkaz cc(int st, int v) =>
        PoslaniUkaz(MidiUkaz(vrsta: VrstaUkaza.cc, kanal: ShranjeneLuci.kanal, stevilka: st, vrednost: v), '');
    PoslaniUkaz nota(int st) =>
        PoslaniUkaz(MidiUkaz(vrsta: VrstaUkaza.nota, kanal: ShranjeneLuci.kanal, stevilka: st, vrednost: 127), '');
    l
      ..zabelezi(cc(54, 10))
      ..zabelezi(cc(55, 20))
      ..zabelezi(nota(ShranjeneLuci.nota(2, 0))) // gobo rdeča
      ..shrani(1, cc: {54, 55}, skupine: {2})
      ..zabelezi(cc(56, 100))
      ..zabelezi(cc(57, 110))
      ..zabelezi(cc(54, 99)) // levi se premakne, a shranjen je že
      ..shrani(1, cc: {56, 57}, skupine: {2});
    final p = {for (final x in l.mesta[1]!['p'] as List) (x as List)[0]: x[1]};
    expect(p, {54: 10, 55: 20, 56: 100, 57: 110});
    expect(l.mesta[1]!['r'], [26]);
    final del = ShranjeneLuci.delShranjevanja('LUCI shrani 3 cc=54,55 r=2');
    expect(del.cc, {54, 55});
    expect(del.skupine, {2});
    expect(ShranjeneLuci.razcleni('LUCI shrani 3 cc=54,55 r=2'), (true, 3));
    expect(ShranjeneLuci.barvneSkupine('Desni gobo'), [2]);
    // Ročno (brez preseta): vse gre na GOBO L/D, WASHI, SPOTI.
    expect(l.ukaziVse(64, 80, (_) => '').map((u) => u.ukaz.stevilka), [54, 55, 56, 57, 58, 59, 60, 61]);
    // Med presetom: center (začasno), naslednji preset ga vrne.
    l
      ..zabelezi(cc(50, 30))
      ..zabelezi(cc(51, 40))
      ..zabelezi(cc(75, 127));
    expect(l.presetTece, isTrue);
    expect(l.ukaziVse(64, 80, (_) => '').map((u) => (u.ukaz.stevilka, u.ukaz.vrednost)), [
      (50, 64),
      (51, 80),
      (52, 64),
      (53, 80),
    ]);
    expect(l.centerPremaknjen, isTrue);
    expect(l.ukaziSredina((_) => '').map((u) => (u.ukaz.stevilka, u.ukaz.vrednost)), [(50, 30), (51, 40)]);
    expect(l.centerPremaknjen, isFalse);
    final j = ShranjeneLuci()..izJson(l.vJson());
    expect(j.center, {50: 30, 51: 40});
    l.zabelezi(cc(1, 127));
    expect(l.presetTece, isFalse);
  });
}
