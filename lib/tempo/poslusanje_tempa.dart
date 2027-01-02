import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../nastavitve.dart';
import 'zaznava_tempa.dart';

/// Posluša izbrani zvočni vhod (npr. XR18 USB, kamor gre AUX s klaviaturami ali basom) in zaznava tempo.
/// Teče le, ko je v nastavitvah izbran tempo iz zvoka (Windows, Android).
class PoslusanjeTempa extends ChangeNotifier {
  static PoslusanjeTempa aplikacija = PoslusanjeTempa();

  static bool get mogoce =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.android);

  static const _frekvenca = 22050;

  AudioRecorder? _snemalnik;
  StreamSubscription<Uint8List>? _narocnina;
  ZaznavaTempa? _zaznava;
  String? _vhod;
  int _kanal = 0;
  double? _objavljen;
  String? napaka;

  /// Vrh signala izbranega kanala v zadnjem kosu (0–1), za merilnik v nastavitvah.
  final nivo = ValueNotifier<double>(0);

  bool get tece => _narocnina != null;

  /// Zaznani tempo (null: ni še zaznan ali vir molči).
  double? get bpm => _zaznava?.bpm;

  /// Tempo pesmi iz baze: zaznani tempo se prepogne k njemu (bas na 1 in 3).
  set namig(num? v) => _zaznava?.namig = v?.toDouble();

  Future<List<InputDevice>> naprave() async {
    final r = AudioRecorder();
    try {
      return await r.listInputDevices();
    } finally {
      unawaited(r.dispose());
    }
  }

  /// Zažene ali ustavi poslušanje po nastavitvah (ob spremembi nastavitev).
  Future<void> uskladi() async {
    final n = Nastavitve.aplikacija;
    final hoce = mogoce && n.tempoIzZvoka;
    if (!hoce) return ustavi();
    if (tece && _vhod == n.tempoVhod && _kanal == n.tempoKanal) return;
    await ustavi();
    _vhod = n.tempoVhod;
    _kanal = n.tempoKanal;
    final r = AudioRecorder();
    _snemalnik = r;
    _zaznava = ZaznavaTempa(frekvenca: _frekvenca);
    try {
      final tok = await r.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _frekvenca,
          numChannels: 2,
          device: n.tempoVhod.isEmpty ? null : InputDevice(id: n.tempoVhod, label: n.tempoVhodIme),
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
        ),
      );
      napaka = null;
      _narocnina = tok.listen(_podatki, onError: (Object e) => _napaka('$e'));
    } catch (e) {
      _napaka('$e');
    }
    notifyListeners();
  }

  void _napaka(String e) {
    napaka = 'Zvočni vhod za tempo ne dela: $e';
    ustavi();
    notifyListeners();
  }

  void _podatki(Uint8List b) {
    final z = _zaznava;
    if (z == null) return;
    final v = ByteData.sublistView(b);
    final vzorcev = b.lengthInBytes ~/ 4;
    final mono = Float64List(vzorcev);
    var vrh = 0.0;
    for (var i = 0; i < vzorcev; i++) {
      final l = v.getInt16(i * 4, Endian.little) / 32768;
      final d = v.getInt16(i * 4 + 2, Endian.little) / 32768;
      mono[i] = switch (_kanal) {
        0 => l,
        1 => d,
        _ => (l + d) / 2,
      };
      final a = mono[i].abs();
      if (a > vrh) vrh = a;
    }
    // Hitro gor, počasi dol.
    nivo.value = vrh >= nivo.value ? vrh : nivo.value * 0.85 + vrh * 0.15;
    z.dodaj(mono);
    final t = z.bpm;
    if ((t == null) != (_objavljen == null) || (t != null && (t - _objavljen!).abs() >= 0.3)) {
      _objavljen = t;
      notifyListeners();
    }
  }

  Future<void> ustavi() async {
    await _narocnina?.cancel();
    _narocnina = null;
    final r = _snemalnik;
    _snemalnik = null;
    _zaznava = null;
    _objavljen = null;
    nivo.value = 0;
    if (r != null) {
      try {
        await r.stop();
      } catch (_) {}
      unawaited(r.dispose());
    }
  }
}
