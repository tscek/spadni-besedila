import 'dart:async';
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../midi/luci.dart';
import '../midi/ukazi.dart';
import '../nastavitve.dart';
import '../zvok_spila.dart';

/// Smer glave → XY gobo luči (0–127). Prvih nekaj sličic določi sredino (kamor gledaš ob vklopu = sredina
/// pada), nato glajenje, da se luč ne trese. Levo-desno ±25°, gor-dol ±15° pokrije ves pad.
class SledenjeGlave {
  SledenjeGlave({this.obrniX = false, this.glajenje = 0.3});

  final bool obrniX;
  final double glajenje;

  static const _umeri = 5;
  static const _razponX = 25.0;
  static const _razponY = 15.0;

  final _zacetek = <(double, double)>[];
  double? _sx, _sy;
  double? _x, _y;
  int? _zadnjiX, _zadnjiY;

  /// Nova lega glave (stopinje: [levoDesno] kot headEulerAngleY, [gorDol] kot headEulerAngleX).
  /// Vrne novi vrednosti pada, ko se spremenita, sicer null.
  (int, int)? obdelaj(double levoDesno, double gorDol) {
    if (_sx == null) {
      _zacetek.add((levoDesno, gorDol));
      if (_zacetek.length < _umeri) return null;
      _sx = _zacetek.map((e) => e.$1).reduce((a, b) => a + b) / _zacetek.length;
      _sy = _zacetek.map((e) => e.$2).reduce((a, b) => a + b) / _zacetek.length;
    }
    final dx = ((levoDesno - _sx!) / _razponX).clamp(-1.0, 1.0) * (obrniX ? -1 : 1);
    final dy = ((gorDol - _sy!) / _razponY).clamp(-1.0, 1.0);
    final cx = 63.5 + 63.5 * dx;
    final cy = 63.5 + 63.5 * dy;
    _x = _x == null ? cx : _x! + glajenje * (cx - _x!);
    _y = _y == null ? cy : _y! + glajenje * (cy - _y!);
    final x = _x!.round().clamp(0, 127);
    final y = _y!.round().clamp(0, 127);
    if (x == _zadnjiX && y == _zadnjiY) return null;
    _zadnjiX = x;
    _zadnjiY = y;
    return (x, y);
  }
}

/// Gobo luč vodi obraz pred kamero te naprave (Android). Vklop z nožnim stikalom ali makrom
/// »LUCI obraz L|D|stop« (na špilu ga dobi naprava s kljukico »Kamera za gobo«); izklopi se ob naslednjem
/// presetu luči. Ukaza gresta na pad GOBO L (CC 54/55) ali GOBO D (CC 56/57) na kanalu luči.
class ObrazGobo extends ChangeNotifier {
  static ObrazGobo aplikacija = ObrazGobo();

  static bool get mogoce => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 'L' ali 'D', ko teče.
  String? stran;
  String? napaka;
  (int, int)? zadnje;

  CameraController? _kamera;
  FaceDetector? _zaznava;
  SledenjeGlave? _sledenje;
  bool _delam = false;
  DateTime _poslano = DateTime(0);

  /// Knjižnica (za izhod ukazov GOBO); nastavi main.
  KnjiznicaMidi Function()? knjiznica;

  /// Ukaz z druge naprave ali nožnega stikala.
  Future<void> ukaz(String kaj) async {
    final k = kaj.trim().toUpperCase();
    if (k == 'L' || k == 'D') {
      if (!Nastavitve.aplikacija.kameraGobo || !mogoce) return;
      if (stran == k) return;
      await ustavi();
      await _zazeni(k);
    } else {
      await ustavi();
    }
  }

  Future<void> _zazeni(String s) async {
    stran = s;
    napaka = null;
    notifyListeners();
    try {
      final kamere = await availableCameras();
      final spredaj = kamere.where((c) => c.lensDirection == CameraLensDirection.front).firstOrNull ?? kamere.first;
      final c = CameraController(
        spredaj,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      _kamera = c;
      await c.initialize();
      _zaznava = FaceDetector(options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast));
      _sledenje = SledenjeGlave(obrniX: Nastavitve.aplikacija.goboObrniX);
      await c.startImageStream((slika) => _slika(slika, spredaj));
    } catch (e) {
      napaka = 'Kamera ne dela: $e';
      await ustavi(obdrziNapako: true);
    }
  }

  Future<void> _slika(CameraImage slika, CameraDescription opis) async {
    if (_delam || _zaznava == null || slika.planes.isEmpty) return;
    _delam = true;
    try {
      final vhod = InputImage.fromBytes(
        bytes: slika.planes.first.bytes,
        metadata: InputImageMetadata(
          size: Size(slika.width.toDouble(), slika.height.toDouble()),
          rotation: InputImageRotationValue.fromRawValue(opis.sensorOrientation) ?? InputImageRotation.rotation270deg,
          format: InputImageFormat.nv21,
          bytesPerRow: slika.planes.first.bytesPerRow,
        ),
      );
      final obrazi = await _zaznava!.processImage(vhod);
      final o = obrazi.isEmpty ? null : obrazi.reduce((a, b) => a.boundingBox.width >= b.boundingBox.width ? a : b);
      final yaw = o?.headEulerAngleY, pitch = o?.headEulerAngleX;
      if (yaw == null || pitch == null) return;
      final xy = _sledenje?.obdelaj(yaw, pitch);
      if (xy == null) return;
      zadnje = xy;
      // Največ ~15 sporočil na sekundo (špil, MIDI).
      final zdaj = DateTime.now();
      if (zdaj.difference(_poslano).inMilliseconds < 66) return;
      _poslano = zdaj;
      _poslji(xy);
      notifyListeners();
    } catch (_) {
      // Posamezna sličica brez obraza ali napaka zaznave: naslednja.
    } finally {
      _delam = false;
    }
  }

  void _poslji((int, int) xy) {
    final ccX = stran == 'D' ? 56 : 54;
    final k = knjiznica?.call();
    String izhod(int cc) =>
        k?.ukazi
            .where((u) => u.kanal == ShranjeneLuci.kanal && u.vrsta == VrstaUkaza.cc && u.stevilka == cc)
            .map((u) => u.izhod)
            .where((i) => i.isNotEmpty)
            .firstOrNull ??
        privzetiIzhod;
    ZvokSpila.aplikacija.posljiMidi([
      PoslaniUkaz(
        MidiUkaz(vrsta: VrstaUkaza.cc, kanal: ShranjeneLuci.kanal, stevilka: ccX, vrednost: xy.$1),
        izhod(ccX),
      ),
      PoslaniUkaz(
        MidiUkaz(vrsta: VrstaUkaza.cc, kanal: ShranjeneLuci.kanal, stevilka: ccX + 1, vrednost: xy.$2),
        izhod(ccX + 1),
      ),
    ], surovo: true);
  }

  Future<void> ustavi({bool obdrziNapako = false}) async {
    final c = _kamera;
    _kamera = null;
    final z = _zaznava;
    _zaznava = null;
    _sledenje = null;
    final bil = stran != null;
    stran = null;
    zadnje = null;
    if (!obdrziNapako) napaka = null;
    try {
      if (c != null && c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c?.dispose();
    await z?.close();
    if (bil || obdrziNapako) notifyListeners();
  }
}
