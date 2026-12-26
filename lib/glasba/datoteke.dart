import '../uvodi.dart' show IzhodZvoka;

export 'datoteke_stub.dart' if (dart.library.io) 'datoteke_io.dart';

/// En predvajalnik glasbe (za crossfade sta dva); v testih ponaredek.
abstract class PredvajalnikGlasbe {
  /// Odpre datoteko; vrne trajanje (null, če ga ni bilo mogoče prebrati).
  Future<Duration?> odpri(String pot);
  Future<void> predvajaj();
  Future<void> pavza();
  Future<void> ustavi();

  /// Glasnost 0–1.
  Future<void> glasnost(double g);
  Stream<Duration> get pozicija;
  Stream<void> get konec;

  /// Tišina (vsaj 1 s) med predvajanjem: na koncu pesmi se crossfade začne prej.
  Stream<void> get tisina;

  /// Napake predvajalnika (izhod, datoteka, filtri) v berljivi obliki.
  Stream<String> get napake;

  Future<void> nastavi({required String izhod, required bool mono, required bool izenaci});
  Future<List<IzhodZvoka>> izhodi();
  void zapri();
}

/// Končnice zvočnih datotek, ki jih predvajalnik prebere iz map.
const koncniceGlasbe = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'wma'};
