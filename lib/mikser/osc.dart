import 'dart:convert';
import 'dart:typed_data';

/// Sporočilo OSC (Open Sound Control): naslov in argumenti (int, double, String).
/// Mešalka Behringer XR18 (X Air) ga sprejema prek UDP na vratih 10024.
class Osc {
  const Osc(this.naslov, [this.argumenti = const []]);

  final String naslov;
  final List<Object> argumenti;

  /// Prvi argument (vrednost parametra v odgovoru mešalke) ali null, če ga ni.
  Object? get vrednost => argumenti.isEmpty ? null : argumenti.first;

  Uint8List vBajte() {
    final b = BytesBuilder();
    _niz(b, naslov);
    _niz(b, ',${argumenti.map(_oznaka).join()}');
    for (final a in argumenti) {
      final p = ByteData(4);
      switch (a) {
        case int i:
          p.setInt32(0, i);
          b.add(p.buffer.asUint8List());
        case double d:
          p.setFloat32(0, d);
          b.add(p.buffer.asUint8List());
        case String s:
          _niz(b, s);
        default:
          throw ArgumentError('OSC ne podpira $a');
      }
    }
    return b.toBytes();
  }

  static String _oznaka(Object a) => switch (a) {
    int _ => 'i',
    double _ => 'f',
    String _ => 's',
    _ => throw ArgumentError('OSC ne podpira $a'),
  };

  static void _niz(BytesBuilder b, String s) {
    final z = utf8.encode(s);
    b.add(z);
    // Ničla na koncu in poravnava na 4 bajte.
    b.add(List.filled(4 - z.length % 4, 0));
  }

  /// Razčleni sporočilo ali svežnj (#bundle); vrne vsa sporočila v njem. Napačni podatki vrnejo prazen seznam.
  static List<Osc> izBajtov(Uint8List bajti) {
    try {
      final d = ByteData.sublistView(bajti);
      var i = 0;
      String niz() {
        var konec = i;
        while (konec < bajti.length && bajti[konec] != 0) {
          konec++;
        }
        final s = utf8.decode(bajti.sublist(i, konec), allowMalformed: true);
        i = (konec ~/ 4 + 1) * 4;
        return s;
      }

      final naslov = niz();
      if (naslov == '#bundle') {
        i += 8; // časovna oznaka
        final out = <Osc>[];
        while (i + 4 <= bajti.length) {
          final n = d.getInt32(i);
          i += 4;
          if (n <= 0 || i + n > bajti.length) break;
          out.addAll(izBajtov(Uint8List.sublistView(bajti, i, i + n)));
          i += n;
        }
        return out;
      }
      if (!naslov.startsWith('/')) return const [];
      if (i >= bajti.length) return [Osc(naslov)];
      final oznake = niz();
      final argumenti = <Object>[];
      for (final o in oznake.replaceFirst(',', '').split('')) {
        switch (o) {
          case 'i':
            argumenti.add(d.getInt32(i));
            i += 4;
          case 'f':
            argumenti.add(d.getFloat32(i));
            i += 4;
          case 's':
            argumenti.add(niz());
          case 'b':
            final n = d.getInt32(i);
            argumenti.add(Uint8List.sublistView(bajti, i + 4, i + 4 + n));
            i += 4 + (n + 3) ~/ 4 * 4;
          default:
            return [Osc(naslov, argumenti)];
        }
      }
      return [Osc(naslov, argumenti)];
    } catch (_) {
      return const [];
    }
  }

  @override
  String toString() => '$naslov ${argumenti.join(' ')}'.trim();
}

/// Položaj fejderja (0–1, kot ga pošilja mešalka X Air) v dB; 0 je −∞.
double dbIzFejderja(double f) {
  if (f <= 0) return double.negativeInfinity;
  if (f >= 0.5) return f * 40 - 30;
  if (f >= 0.25) return f * 80 - 50;
  if (f >= 0.0625) return f * 160 - 70;
  return f * 480 - 90;
}

/// dB v položaj fejderja (0–1); od −90 dB navzdol je fejder na dnu, nad +10 dB na vrhu.
double fejderIzDb(double db) {
  if (db.isNaN || db <= -90) return 0;
  if (db >= 10) return 1;
  final double f;
  if (db >= -10) {
    f = (db + 30) / 40;
  } else if (db >= -30) {
    f = (db + 50) / 80;
  } else if (db >= -60) {
    f = (db + 70) / 160;
  } else {
    f = (db + 90) / 480;
  }
  // Mešalka ima 1024 korakov.
  return (f * 1023).round() / 1023;
}

/// »-5.0 dB«, »+2.5 dB« ali »−∞«.
String dbBesedilo(double db) {
  if (db.isInfinite || db <= -90) return '−∞';
  final z = db > 0.05 ? '+' : '';
  return '$z${db.toStringAsFixed(1)} dB';
}
