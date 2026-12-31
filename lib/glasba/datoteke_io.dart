import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart' as mk;

import '../uvodi.dart' show IzhodZvoka;
import 'datoteke.dart';

/// Glasbo iz map predvaja računalnik (Windows, media_kit).
final glasbaMozna = Platform.isWindows;

PredvajalnikGlasbe? ustvariPredvajalnikGlasbe() => glasbaMozna ? PredvajalnikGlasbeMediaKit() : null;

/// Vse zvočne datoteke v mapah (tudi v podmapah), po abecedi.
Future<List<String>> preberiMape(List<String> mape) async {
  final out = <String>{};
  for (final m in mape) {
    final d = Directory(m);
    if (!await d.exists()) continue;
    try {
      await for (final f in d.list(recursive: true, followLinks: false)) {
        if (f is! File) continue;
        final p = f.path;
        final i = p.lastIndexOf('.');
        if (i > 0 && koncniceGlasbe.contains(p.substring(i + 1).toLowerCase())) out.add(p);
      }
    } catch (_) {
      // Mapa brez dostopa: preskoči.
    }
  }
  return out.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// media_kit (libmpv): izhod, mono (levi + desni v oba kanala), izenačena glasnost in zaznava tišine.
class PredvajalnikGlasbeMediaKit implements PredvajalnikGlasbe {
  static bool _pripravljen = false;

  late final mk.Player _p = () {
    if (!_pripravljen) {
      mk.MediaKit.ensureInitialized();
      _pripravljen = true;
    }
    final p = mk.Player(configuration: const mk.PlayerConfiguration(logLevel: mk.MPVLogLevel.info));
    _log = p.stream.log.listen((l) {
      if (l.text.contains('silence_start')) _tisina.add(null);
      final pomembno =
          l.level == 'error' ||
          l.level == 'fatal' ||
          (l.level == 'warn' && RegExp(r'^(ao|af|lavfi)').hasMatch(l.prefix));
      if (!pomembno) return;
      _napake.add('${l.prefix}: ${l.text.trim()}');
      // Če filtri (mono, izenačenje) v tej različici mpv ne delujejo, raje predvajaj brez njih kot tiho.
      final filter = l.prefix.startsWith('af') || l.prefix.startsWith('lavfi') || l.text.contains('filter');
      if (filter && !_brezFiltrov) {
        _brezFiltrov = true;
        final pl = p.platform;
        if (pl is mk.NativePlayer) {
          pl.setProperty('af', '').then((_) {
            _napake.add('Filtri mono in izenačene glasnosti tu ne delujejo; glasba gre brez njih (${l.text.trim()}).');
          }).ignore();
        }
      }
    });
    _napaka = p.stream.error.listen(_napake.add);
    return p;
  }();

  final _tisina = StreamController<void>.broadcast();
  final _napake = StreamController<String>.broadcast();
  bool _brezFiltrov = false;
  StreamSubscription<mk.PlayerLog>? _log;
  StreamSubscription<String>? _napaka;

  @override
  Future<Duration?> odpri(String pot) async {
    final p = _p;
    await p.open(mk.Media(pot), play: false);
    if (p.state.duration > Duration.zero) return p.state.duration;
    try {
      return await p.stream.duration.firstWhere((d) => d > Duration.zero).timeout(const Duration(seconds: 5));
    } on TimeoutException {
      return null;
    }
  }

  @override
  Future<void> predvajaj() => _p.play();

  @override
  Future<void> pavza() => _p.pause();

  @override
  Future<void> ustavi() => _p.stop();

  @override
  Future<void> glasnost(double g) => _p.setVolume((g * 100).clamp(0.0, 100.0));

  @override
  Stream<Duration> get pozicija => _p.stream.position;

  @override
  Stream<void> get konec => _p.stream.completed.where((c) => c);

  @override
  Stream<void> get tisina => _tisina.stream;

  @override
  Stream<String> get napake => _napake.stream;

  @override
  Future<void> nastavi({required String izhod, required bool mono, required bool izenaci}) async {
    final p = _p;
    // Seznam naprav v novem predvajalniku še ni prebran, zato izhod nastavi kar po imenu (sicer bi šel na privzetega).
    await p.setAudioDevice(izhod.isEmpty ? mk.AudioDevice.auto() : mk.AudioDevice(izhod, ''));
    // Lokalne datoteke ne rabijo medpomnilnika na disku (sicer »Failed to create file cache«).
    final np = p.platform;
    if (np is mk.NativePlayer) await np.setProperty('cache-on-disk', 'no').catchError((_) {});
    // Knjižnica mpv v media_kit nima filtrov FFmpeg (pan, dynaudnorm, silencedetect: preverjeno v DLL za
    // Windows 31. 12. 2026), zato brez »af«: mono naredi mpv sam (audio-channels), glasnost izenači po
    // oznakah ReplayGain v datotekah.
    if (np is mk.NativePlayer) {
      await np.setProperty('af', '').catchError((_) {});
      await np.setProperty('audio-channels', mono ? 'mono' : 'auto-safe').catchError((_) {});
      await np.setProperty('replaygain', izenaci ? 'track' : 'no').catchError((_) {});
    }
  }

  @override
  Future<List<IzhodZvoka>> izhodi() async {
    final p = _p;
    var naprave = p.state.audioDevices;
    if (naprave.length <= 1) {
      try {
        naprave = await p.stream.audioDevices.firstWhere((l) => l.length > 1).timeout(const Duration(seconds: 2));
      } on TimeoutException {
        // samo samodejni izhod
      }
    }
    return [
      for (final n in naprave)
        if (n.name != 'auto') (id: n.name, ime: n.description.isEmpty ? n.name : n.description),
    ];
  }

  @override
  void zapri() {
    _log?.cancel();
    _napaka?.cancel();
    _p.dispose();
  }
}
