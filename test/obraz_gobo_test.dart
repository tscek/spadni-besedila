import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/luci/obraz_gobo.dart';
import 'package:spadni_besedila/midi/luci.dart';
import 'package:spadni_besedila/midi/ukazi.dart';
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
}
