import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/luci/obraz_gobo.dart';
import 'package:spadni_besedila/midi/luci.dart';
import 'package:spadni_besedila/midi/ukazi.dart';
import 'package:spadni_besedila/midi/xy.dart';
import 'package:spadni_besedila/zasloni/obraz_gobo_zaslon.dart';
import 'package:spadni_besedila/zvok_spila.dart';

void main() {
  test('smer glave: sredina ob vklopu, razpon, glajenje, obrni', () {
    final s = SledenjeGlave(glajenje: 1);
    for (var i = 0; i < 4; i++) {
      expect(s.obdelaj(10, -5), isNull); // umerjanje
    }
    expect(s.obdelaj(10, -5), (64, 64)); // sredina
    expect(s.obdelaj(10, -5), isNull); // brez spremembe nič
    expect(s.obdelaj(35, 10), (127, 127)); // +25° in +15° = rob
    expect(s.obdelaj(-40, -30), (0, 0));
    final o = SledenjeGlave(obrniX: true, glajenje: 1);
    for (var i = 0; i < 5; i++) {
      o.obdelaj(0, 0);
    }
    expect(o.obdelaj(25, 0)!.$1, 0);
    // Glajenje: en skok se pozna le deloma.
    final g = SledenjeGlave();
    for (var i = 0; i < 5; i++) {
      g.obdelaj(0, 0);
    }
    expect(g.obdelaj(25, 0)!.$1, inInclusiveRange(70, 90));
    // Občutljivost: razpon 10° pomeni rob že pri 10°; gor-dol 60 % (6°).
    final r = SledenjeGlave(glajenje: 1, razpon: 10);
    for (var i = 0; i < 5; i++) {
      r.obdelaj(0, 0);
    }
    expect(r.obdelaj(10, 6), (127, 127));
    // Sredina znova: naslednjih 5 sličic določi novo sredino.
    r.ponastavi();
    expect(r.umerjeno, isFalse);
    for (var i = 0; i < 4; i++) {
      expect(r.obdelaj(10, 6), isNull);
    }
    expect(r.obdelaj(10, 6), (64, 64));
  });

  test('skupina XY pada za levi in desni gobo', () {
    const s = [
      SkupinaXy('Center L', 'Luči CENTER L X', 'Luči CENTER L Y'),
      SkupinaXy('Levi gobo', 'Luči GOBO L X', 'Luči GOBO L Y'),
      SkupinaXy('Desni gobo', 'Luči GOBO D X', 'Luči GOBO D Y'),
    ];
    expect(skupinaGoba(s, 'L')!.x, 'Luči GOBO L X');
    expect(skupinaGoba(s, 'D')!.y, 'Luči GOBO D Y');
    expect(skupinaGoba(s.take(1).toList(), 'L'), isNull);
  });

  test('ukaz za obraz gre na špil; preset luči je prepoznan', () {
    final z = ZvokSpila();
    final tu = <String>[];
    final vsem = <Map<String, dynamic>>[];
    z
      ..obrazTu = tu.add
      ..vsem = vsem.add;
    z.obraz('L');
    expect(tu, ['L']);
    expect(vsem.single, {'vrsta': 'zvokUkaz', 'akcija': 'obraz', 'kaj': 'L'});
    expect(z.obrazVklopljen, isTrue);
    z.odVodje({'vrsta': 'zvokUkaz', 'akcija': 'obraz', 'kaj': 'stop'});
    expect(tu, ['L', 'stop']);
    expect(z.obrazVklopljen, isFalse);

    PoslaniUkaz cc(int st, int v, [int kanal = ShranjeneLuci.kanal]) =>
        PoslaniUkaz(MidiUkaz(vrsta: VrstaUkaza.cc, kanal: kanal, stevilka: st, vrednost: v), '');
    expect(ShranjeneLuci.jePreset(cc(75, 127)), isTrue);
    expect(ShranjeneLuci.jePreset(cc(54, 100)), isFalse); // pad GOBO L
    expect(ShranjeneLuci.jePreset(cc(75, 0)), isFalse);
    expect(ShranjeneLuci.jePreset(cc(75, 127, 5)), isFalse);
  });

  testWidgets('preizkus pokaže stanje, pad in vrednosti X Y', (t) async {
    final o = ObrazGobo.aplikacija = ObrazGobo();
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: PreizkusObrazGobo())));
    expect(find.text('Ne teče'), findsOneWidget);
    o
      ..stran = 'L'
      ..obrazNajden = true
      ..zadnje = (100, 20)
      ..notifyListeners();
    await t.pump();
    expect(find.text('X 100   Y 20'), findsOneWidget);
    expect(find.byKey(const ValueKey('gobo-pad')), findsOneWidget);
    expect(find.text('Zaganjam kamero …'), findsOneWidget);
  });
}
