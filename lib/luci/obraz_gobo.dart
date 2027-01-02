import 'dart:async';
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation, PlatformException;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../midi/luci.dart';
import '../midi/midi.dart';
import '../midi/ukazi.dart';
import '../midi/xy.dart';
import '../nastavitve.dart';
import '../zasloni/drsnik.dart' show ukazDrsnika;
import '../zvok_spila.dart';

/// Smer glave → XY gobo luči (0–127). Prvih nekaj sličic določi sredino (kamor gledaš ob vklopu = sredina
/// pada), nato glajenje, da se luč ne trese. Levo-desno ±[razpon]°, gor-dol 60 % tega pokrije ves pad.
class SledenjeGlave {
  SledenjeGlave({this.obrniX = false, this.glajenje = 0.3, this.razpon = 25});

  bool obrniX;
  double glajenje;
  double razpon;

  static const _umeri = 5;

  final _zacetek = <(double, double)>[];
  double? _sx, _sy;
  double? _x, _y;
  int? _zadnjiX, _zadnjiY;

  /// Znova določi sredino (kamor gledaš v naslednjih sličicah).
  void ponastavi() {
    _zacetek.clear();
    _sx = _sy = null;
    _x = _y = null;
    _zadnjiX = _zadnjiY = null;
  }

  /// Nova lega glave (stopinje: [levoDesno] kot headEulerAngleY, [gorDol] kot headEulerAngleX).
  /// Vrne novi vrednosti pada, ko se spremenita, sicer null.
  (int, int)? obdelaj(double levoDesno, double gorDol) {
    if (_sx == null) {
      _zacetek.add((levoDesno, gorDol));
      if (_zacetek.length < _umeri) return null;
      _sx = _zacetek.map((e) => e.$1).reduce((a, b) => a + b) / _zacetek.length;
      _sy = _zacetek.map((e) => e.$2).reduce((a, b) => a + b) / _zacetek.length;
    }
    final dx = ((levoDesno - _sx!) / razpon).clamp(-1.0, 1.0) * (obrniX ? -1 : 1);
    final dy = ((gorDol - _sy!) / (razpon * 0.6)).clamp(-1.0, 1.0);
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

  bool get umerjeno => _sx != null;
}

/// Skupina XY pada za levi ('L') ali desni ('D') gobo: ime vsebuje »gobo« in »lev« oz. »des«.
SkupinaXy? skupinaGoba(List<SkupinaXy> skupine, String stran) {
  final kljuc = stran == 'D' ? 'des' : 'lev';
  return skupine.where((s) {
    final i = s.ime.toLowerCase();
    return i.contains('gobo') && i.contains(kljuc);
  }).firstOrNull;
}

/// Gobo luč vodi obraz pred kamero te naprave (Android). Vklop z nožnim stikalom ali makrom
/// »LUCI obraz L|D|stop« (na špilu ga dobi naprava s kljukico »Kamera za gobo«); izklopi se ob naslednjem
/// presetu luči. Ukaza gresta na skupino XY pada »Levi gobo« / »Desni gobo« (kot pad), brez nje pa na
/// GOBO L (CC 54/55) ali GOBO D (CC 56/57) na kanalu luči.
class ObrazGobo extends ChangeNotifier {
  static ObrazGobo aplikacija = ObrazGobo();

  static bool get mogoce => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 'L', 'D' ali 'V' (vse luči), ko teče.
  String? stran;
  String? napaka;

  /// Zadnja napaka zaznave obraza (za preizkus).
  String? napakaZaznave;
  (int, int)? zadnje;

  /// Ali je na zadnji sličici obraz (za preizkus v nastavitvah).
  bool obrazNajden = false;

  /// Kamera, ko teče (predogled v nastavitvah).
  CameraController? get kamera => _kamera;

  /// Ali je sredina že določena (prvih 5 sličic z obrazom).
  bool get umerjeno => _sledenje?.umerjeno ?? false;

  CameraController? _kamera;
  Timer? _zamujeno;
  FaceDetector? _zaznava;
  SledenjeGlave? _sledenje;
  bool _delam = false;
  DateTime _poslano = DateTime(0);

  /// Knjižnica (za izhod ukazov GOBO); nastavi main.
  KnjiznicaMidi Function()? knjiznica;

  /// Ukaz z druge naprave ali nožnega stikala.
  Future<void> ukaz(String kaj) async {
    var k = kaj.trim().toUpperCase();
    if (k == 'VSE') k = 'V';
    if (k == 'L' || k == 'D' || k == 'V') {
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
      final n = Nastavitve.aplikacija;
      _sledenje = SledenjeGlave(obrniX: n.goboObrniX, glajenje: n.goboGlajenje, razpon: n.goboRazpon);
      notifyListeners();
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
      final obrat = _obrat(opis);
      List<Face> obrazi;
      if (_prekoBitmape) {
        obrazi = await _zaznava!.processImage(_sivaBitmapa(slika, obrat));
      } else {
        final vhod = InputImage.fromBytes(
          bytes: slika.planes.first.bytes,
          metadata: InputImageMetadata(
            size: Size(slika.width.toDouble(), slika.height.toDouble()),
            rotation: InputImageRotationValue.fromRawValue(obrat) ?? InputImageRotation.rotation270deg,
            format: InputImageFormat.nv21,
            bytesPerRow: slika.planes.first.bytesPerRow,
          ),
        );
        try {
          obrazi = await _zaznava!.processImage(vhod);
        } on PlatformException catch (e) {
          // Na nekaterih napravah ML Kit ne sprejme NV21 bajtov: odslej siva slika (samo svetlost).
          if (e.code != 'InputImageConverterError') rethrow;
          _prekoBitmape = true;
          return;
        }
      }
      napakaZaznave = null;
      final o = obrazi.isEmpty ? null : obrazi.reduce((a, b) => a.boundingBox.width >= b.boundingBox.width ? a : b);
      final yaw = o?.headEulerAngleY, pitch = o?.headEulerAngleX;
      final najden = yaw != null && pitch != null;
      if (najden != obrazNajden) {
        obrazNajden = najden;
        notifyListeners();
      }
      if (!najden) return;
      final t = _sledenje;
      if (t == null) return;
      final n = Nastavitve.aplikacija;
      t
        ..obrniX = n.goboObrniX
        ..glajenje = n.goboGlajenje
        ..razpon = n.goboRazpon;
      final bilo = t.umerjeno;
      final xy = t.obdelaj(yaw, pitch);
      if (t.umerjeno != bilo) notifyListeners();
      if (xy == null) return;
      zadnje = xy;
      notifyListeners();
      // Največ ~15 sporočil na sekundo (špil, MIDI); zadnja lega gre vedno ven.
      final zdaj = DateTime.now();
      final cakaj = 66 - zdaj.difference(_poslano).inMilliseconds;
      if (cakaj > 0) {
        _zamujeno ??= Timer(Duration(milliseconds: cakaj), () {
          _zamujeno = null;
          if (stran != null && zadnje != null) {
            _poslano = DateTime.now();
            _poslji(zadnje!);
          }
        });
        return;
      }
      _poslano = zdaj;
      _poslji(xy);
    } catch (e) {
      // Posamezna sličica brez obraza ali napaka zaznave: naslednja.
      napakaZaznave = '$e';
    } finally {
      _delam = false;
    }
  }

  /// Rezerva: svetlost (Y) iz NV21 kot siva RGBA slika.
  static InputImage _sivaBitmapa(CameraImage slika, int obrat) {
    final y = slika.planes.first.bytes;
    final w = slika.width, h = slika.height;
    final vrsta = slika.planes.first.bytesPerRow;
    final rgba = Uint8List(w * h * 4);
    var j = 0;
    for (var r = 0; r < h; r++) {
      final o = r * vrsta;
      for (var c = 0; c < w; c++) {
        final v = y[o + c];
        rgba[j++] = v;
        rgba[j++] = v;
        rgba[j++] = v;
        rgba[j++] = 255;
      }
    }
    return InputImage.fromBitmap(bitmap: rgba, width: w, height: h, rotation: obrat);
  }

  bool _prekoBitmape = false;

  /// Obrat slike za ML Kit: sprednja kamera + lega naprave (tablica ležeče).
  int _obrat(CameraDescription opis) {
    final lega = switch (_kamera?.value.deviceOrientation) {
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
      _ => 0,
    };
    return opis.lensDirection == CameraLensDirection.front
        ? (opis.sensorOrientation + lega) % 360
        : (opis.sensorOrientation - lega + 360) % 360;
  }

  /// Sredina = kamor gledaš zdaj.
  void sredina() {
    _sledenje?.ponastavi();
    notifyListeners();
  }

  void _poslji((int, int) xy) {
    final k = knjiznica?.call();
    final s = stran;
    if (s == 'V') {
      // Vse gibljive luči skupaj (med presetom prek centra); izvede naprava, ki pošilja MIDI.
      ZvokSpila.aplikacija.posljiMidi([PoslaniUkaz(MidiUkaz.xr('LUCI vse ${xy.$1} ${xy.$2}'), '')], surovo: true);
      return;
    }
    if (k != null && s != null) {
      if (skupinaGoba(Midi.aplikacija.xy.skupine, s) case final sk?) {
        final ux = ukazDrsnika(k, sk.x, xy.$1), uy = ukazDrsnika(k, sk.y, xy.$2);
        if (ux != null && uy != null) {
          ZvokSpila.aplikacija.posljiMidi([ux, uy], surovo: true);
          return;
        }
      }
    }
    final ccX = stran == 'D' ? 56 : 54;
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
    _zamujeno?.cancel();
    _zamujeno = null;
    obrazNajden = false;
    napakaZaznave = null;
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
