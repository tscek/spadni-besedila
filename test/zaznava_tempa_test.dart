import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/tempo/zaznava_tempa.dart';

/// Basovski toni (80 Hz, 150 ms, upadajo) ob časih [udarci] v sekundah.
List<double> _bas(List<double> udarci, double sekund, {int fs = 22050, double sum = 0.01}) {
  final out = List<double>.filled((sekund * fs).round(), 0);
  final rnd = math.Random(1);
  for (var i = 0; i < out.length; i++) {
    out[i] = (rnd.nextDouble() - 0.5) * sum;
  }
  for (final t in udarci) {
    final z = (t * fs).round();
    for (var i = 0; i < 0.15 * fs && z + i < out.length; i++) {
      out[z + i] += 0.6 * math.exp(-i / (0.05 * fs)) * math.sin(2 * math.pi * 80 * i / fs);
    }
  }
  return out;
}

List<double> _dobe(double bpm, double od, double sekund, {int vsaka = 1}) {
  final doba = 60 / bpm;
  return [for (var t = od; t < sekund; t += doba * vsaka) t];
}

double? _zaznaj(List<double> zvok, {double? namig}) {
  final z = ZaznavaTempa()..namig = namig;
  for (var i = 0; i < zvok.length; i += 2205) {
    z.dodaj(zvok.sublist(i, math.min(zvok.length, i + 2205)));
  }
  return z.bpm;
}

void main() {
  test('tempo iz basa na vsako dobo', () {
    expect(_zaznaj(_bas(_dobe(128, 0.1, 14), 14)), closeTo(128, 1.5));
    expect(_zaznaj(_bas(_dobe(96, 0.1, 14), 14)), closeTo(96, 1.5));
  });

  test('bas na 1 in 3 (vsaka druga doba): prepogne k tempu pesmi', () {
    final zvok = _bas(_dobe(124, 0.1, 14, vsaka: 2), 14);
    expect(_zaznaj(zvok, namig: 124), closeTo(124, 2));
  });

  test('polka: bas na 1 in 3, spremljava vmes, brez tempa pesmi', () {
    final bas = _bas(_dobe(110, 0.1, 14, vsaka: 2), 14);
    final spremljava = _bas(_dobe(110, 0.1 + 60 / 110, 14, vsaka: 2), 14, sum: 0);
    final zvok = [for (var i = 0; i < bas.length; i++) bas[i] + 0.5 * spremljava[i]];
    expect(_zaznaj(zvok), closeTo(110, 2));
    // Počasen valček 3/4: bas na 1, akordi na 2 in 3.
    final valcek = _bas(_dobe(150, 0.1, 14), 14);
    expect(_zaznaj(valcek), closeTo(150, 2));
  });

  test('prehod (fill) ne spremeni tempa takoj; tišina ga pozabi', () {
    final z = ZaznavaTempa()..namig = 120;
    void dodaj(List<double> zvok) {
      for (var i = 0; i < zvok.length; i += 2205) {
        z.dodaj(zvok.sublist(i, math.min(zvok.length, i + 2205)));
      }
    }

    dodaj(_bas(_dobe(120, 0.1, 12), 12));
    expect(z.bpm, closeTo(120, 1.5));
    // 1,5 s hitrih not (fill), nato spet 120.
    dodaj(_bas([for (var t = 0.0; t < 1.5; t += 0.125) t], 1.5));
    expect(z.bpm, closeTo(120, 3));
    dodaj(_bas(_dobe(120, 0.0, 4), 4));
    expect(z.bpm, closeTo(120, 2));
    dodaj(List<double>.filled(22050 * 6, 0));
    expect(z.bpm, isNull);
  });
}
