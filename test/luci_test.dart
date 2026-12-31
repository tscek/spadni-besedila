import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spadni_besedila/midi/luci.dart';
import 'package:spadni_besedila/midi/midi.dart';
import 'package:spadni_besedila/midi/prenos.dart';
import 'package:spadni_besedila/midi/ukazi.dart';

class _Prenos implements MidiPrenos {
  final poslano = <String>[];
  @override
  Future<List<NapravaMidi>> naprave() async => const [NapravaMidi('a', 'LoopBe', 'USB', true)];
  @override
  Future<void> zacniIskanje() async {}
  @override
  void ustaviIskanje() {}
  @override
  Future<void> povezi(String id) async {}
  @override
  void prekini(String id) {}
  @override
  void poslji(Uint8List bajti, String id) => poslano.add(bajti.join(' '));
  @override
  Stream<void> get spremembe => const Stream.empty();
  @override
  Stream<(String, Uint8List)> get prejeto => const Stream.empty();
}

List<PoslaniUkaz> _u(String z) => [PoslaniUkaz(razcleniUkaz(z)!, '')];

void main() {
  test('razčlenitev ukazov LUCI', () {
    expect(ShranjeneLuci.razcleni('LUCI shrani 3'), (true, 3));
    expect(ShranjeneLuci.razcleni('luci Pokliči 10'), (false, 10));
    expect(ShranjeneLuci.razcleni('LUCI shrani 11'), isNull);
    expect(razcleniUkaz('LUCI poklici 2')!.xr, 'LUCI poklici 2');
  });

  test('shrani in pokliči: ročne barve, padi v vrstnem redu in sosednja vrednost', () async {
    SharedPreferences.setMockInitialValues({'midi_vklop': true});
    final prenos = _Prenos();
    final midi = Midi(prenos);
    await midi.nalozi();
    await midi.osveziNaprave();
    await midi.poslji(_u('CC 6 50 40'));
    await midi.poslji(_u('Nota 6 12 127')); // washi zelena
    await midi.poslji(_u('Nota 6 13 127')); // washi bela (zamenja zeleno)
    await midi.poslji(_u('Nota 6 29 127')); // gobo bela
    await midi.poslji(_u('Nota 6 29 127')); // gobo bela izklop
    await midi.poslji(_u('CC 6 58 90')); // WASHI X
    await midi.poslji(_u('CC 6 50 41')); // CENTER L X znova: gre na konec
    await midi.poslji(_u('LUCI shrani 2'));
    // Preset ugasne ročne barve, padi ostanejo.
    await midi.poslji(_u('CC 6 70 127'));
    await midi.poslji(_u('LUCI shrani 3'));
    prenos.poslano.clear();
    await midi.poslji(_u('LUCI poklici 2'));
    expect(prenos.poslano.where((p) => !p.startsWith('133')).toList(), [
      '181 27 127', // Ročno ugasni
      '149 13 127', // washi bela
      '181 58 91', '181 58 90',
      '181 50 40', '181 50 41',
    ]);
    prenos.poslano.clear();
    await midi.poslji(_u('LUCI poklici 3'));
    expect(prenos.poslano.first, '181 27 127');
    expect(prenos.poslano.where((p) => p.startsWith('149')), isEmpty);
    // Mesta ostanejo shranjena na napravi.
    final p = await SharedPreferences.getInstance();
    final nova = ShranjeneLuci()..izJson(p.getString('midi_luci_shranjeni'));
    expect(nova.mesta.keys, containsAll([2, 3]));
  });
}
