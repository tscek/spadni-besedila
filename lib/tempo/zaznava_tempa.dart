import 'dart:math' as math;

/// Zazna tempo (BPM) iz zvoka enega vira (npr. AUX s klaviaturami ali basom).
///
/// Energija zvoka po 10 ms (posebej nizki toni do ~300 Hz in ves zvok) da krivuljo udarcev; njena
/// avtokorelacija zadnjih 8 s pokaže dobo. Bas ne igra vedno na vsako dobo, zato se rezultat prepogne
/// (×2, ÷2) k tempu pesmi iz baze ([namig]) ali v razpon 80–160. Tempo se spreminja počasi: majhne
/// razlike se povprečijo, velika sprememba (prehod, fill) velja šele, ko traja nekaj sekund.
class ZaznavaTempa {
  ZaznavaTempa({this.frekvenca = 22050}) : _korak = frekvenca ~/ 100 {
    _a = 1 - math.exp(-2 * math.pi * 300 / frekvenca);
  }

  final int frekvenca;
  final int _korak;
  late final double _a;

  /// Tempo pesmi iz baze: rezultat se prepogne k njemu (bas na 1 in 3 da polovični tempo).
  double? namig;

  static const _okvirjev = 100; // na sekundo
  static const _zgodovina = 8 * _okvirjev;

  double _nizki = 0;
  double _e = 0;
  double _eNizki = 0;
  int _v = 0;
  double _prejsnja = 0;
  double _prejsnjaNizka = 0;
  final _krivulja = <double>[];
  final _glasnost = <double>[];
  int _doOcene = _okvirjev;

  final _ocene = <double>[];
  double? _bpm;
  int _drugacnih = 0;
  int _tihih = 0;

  /// Zadnji potrjeni tempo; null, dokler ga ni ali ko je vir dlje časa tiho.
  double? get bpm => _bpm;

  /// Vzorci enega kanala (−1 … 1).
  void dodaj(Iterable<double> vzorci) {
    for (final x in vzorci) {
      _nizki += _a * (x - _nizki);
      _e += x * x;
      _eNizki += _nizki * _nizki;
      if (++_v < _korak) continue;
      _okvir(_e / _korak, _eNizki / _korak);
      _e = 0;
      _eNizki = 0;
      _v = 0;
    }
  }

  void _okvir(double e, double eNizki) {
    final l = math.log(1e-9 + e);
    final ln = math.log(1e-9 + eNizki);
    // Samo naraščanje energije (začetek tona), nizki toni štejejo dvojno.
    final udarec = math.max(0.0, l - _prejsnja) + 2 * math.max(0.0, ln - _prejsnjaNizka);
    _prejsnja = l;
    _prejsnjaNizka = ln;
    _krivulja.add(udarec);
    _glasnost.add(e);
    if (_krivulja.length > _zgodovina) {
      _krivulja.removeAt(0);
      _glasnost.removeAt(0);
    }
    if (--_doOcene > 0) return;
    _doOcene = _okvirjev;
    _oceni();
  }

  void _oceni() {
    // Tišina (vir ne igra): brez ocene; po 4 s tempo pozabi (velja tempo pesmi).
    final zadnja = _glasnost.skip(math.max(0, _glasnost.length - _okvirjev));
    if (zadnja.isEmpty || zadnja.reduce(math.max) < 1e-5) {
      if (++_tihih >= 4) {
        _bpm = null;
        _ocene.clear();
      }
      return;
    }
    _tihih = 0;
    if (_krivulja.length < 4 * _okvirjev) return;
    final ocena = oceniIzKrivulje(_krivulja, _okvirjev, namig: namig);
    if (ocena == null) return;
    _ocene.add(ocena);
    if (_ocene.length > 5) _ocene.removeAt(0);
    final urejene = [..._ocene]..sort();
    final mediana = urejene[urejene.length ~/ 2];
    final b = _bpm;
    if (b == null) {
      // Prvič: vsaj 3 ocene, ki se ujemajo.
      if (_ocene.length >= 3 && urejene.where((x) => (x / mediana - 1).abs() < 0.04).length >= 3) _bpm = mediana;
      return;
    }
    if ((mediana / b - 1).abs() < 0.06) {
      _drugacnih = 0;
      _bpm = b * 0.75 + mediana * 0.25;
    } else if (++_drugacnih >= 4) {
      // Drug tempo 4 s zapored: nova pesem ali res drug tempo.
      _drugacnih = 0;
      _bpm = mediana;
    }
  }

  /// Tempo iz krivulje udarcev ([fps] okvirjev na sekundo); null, če ni jasne dobe.
  static double? oceniIzKrivulje(List<double> k, int fps, {double? namig}) {
    final n = k.length;
    final povp = k.reduce((a, b) => a + b) / n;
    final x = [for (final v in k) v - povp];
    final min = (60 * fps / 220).floor();
    final max = (60 * fps / 45).ceil();
    if (2 * max >= n) return null;
    double r(int lag) {
      var s = 0.0;
      for (var i = lag; i < n; i++) {
        s += x[i] * x[i - lag];
      }
      return s / (n - lag);
    }

    final ac = {for (var l = min; l <= 2 * max; l++) l: r(l)};
    var najboljsi = -1;
    var najvec = 0.0;
    for (var l = min; l <= max; l++) {
      // Harmonska vsota: prava doba ima vrh tudi pri dvojni dolžini.
      final v = ac[l]! + 0.5 * ac[2 * l]!;
      if (v > najvec) {
        najvec = v;
        najboljsi = l;
      }
    }
    if (najboljsi < 0 || najvec <= 0) return null;
    // Natančneje med sosednjima vzorcema (parabola).
    var lag = najboljsi.toDouble();
    if (najboljsi > min && najboljsi < max) {
      final a = ac[najboljsi - 1]!, b = ac[najboljsi]!, c = ac[najboljsi + 1]!;
      final im = a - 2 * b + c;
      if (im < 0) lag += 0.5 * (a - c) / im;
    }
    return prepogni(60 * fps / lag, namig);
  }

  /// Prepogne tempo (×2, ÷2) k [namig] ali v razpon 80–160 BPM.
  static double prepogni(double bpm, double? namig) {
    final sredina = namig ?? 113;
    while (bpm < sredina / math.sqrt2) {
      bpm *= 2;
    }
    while (bpm > sredina * math.sqrt2) {
      bpm /= 2;
    }
    return bpm;
  }
}
