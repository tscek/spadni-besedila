import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'config.dart';
import 'midi/midi.dart';
import 'midi/ukazi.dart';
import 'models.dart';
import 'uvodi.dart';

/// Ukaz ali makro na časovnici pesmi ([ms] od začetka playbacka ali štarta časovnice).
@immutable
class DogodekCasovnice {
  const DogodekCasovnice(this.ms, this.zapis);

  final int ms;
  final String zapis;

  DogodekCasovnice kopija({int? ms, String? zapis}) => DogodekCasovnice(ms ?? this.ms, zapis ?? this.zapis);

  @override
  bool operator ==(Object other) => other is DogodekCasovnice && other.ms == ms && other.zapis == zapis;

  @override
  int get hashCode => Object.hash(ms, zapis);
}

/// Časovnica pesmi (stolpec »Časovnica«): ukazi in makri ob določenih časih, urejeni po času.
class Casovnica {
  Casovnica(List<DogodekCasovnice> d) : dogodki = [...d]..sort((a, b) => a.ms.compareTo(b.ms));

  factory Casovnica.izBesedila(String s) {
    if (s.trim().isEmpty) return Casovnica(const []);
    try {
      return Casovnica([
        for (final e in jsonDecode(s) as List)
          if (e is List && e.length >= 2 && e[0] is num) DogodekCasovnice((e[0] as num).toInt(), '${e[1]}'),
      ]);
    } catch (_) {
      return Casovnica(const []);
    }
  }

  final List<DogodekCasovnice> dogodki;

  bool get prazna => dogodki.isEmpty;

  String vBesedilo() => prazna
      ? ''
      : jsonEncode([
          for (final d in dogodki) [d.ms, d.zapis],
        ]);

  /// Dogodki v (od, do] milisekund.
  Iterable<DogodekCasovnice> med(int od, int doo) => dogodki.where((d) => d.ms > od && d.ms <= doo);
}

extension CasovnicaPesmi on Pesem {
  Casovnica get casovnica => Casovnica.izBesedila(besedilo(vrstica['Časovnica']));
}

/// Izvaja časovnico pesmi med igranjem: ob playbacku (naprava, ki ga predvaja) ali ob štartu z nožnim
/// stikalom (»Časovnica ▶/■«, brez playbacka). Pomik nazaj (ponovni začetek) ukaze izvede znova.
class IzvajanjeCasovnice extends ChangeNotifier {
  static IzvajanjeCasovnice aplikacija = IzvajanjeCasovnice();

  /// Pesem po ID (nastavi main).
  Pesem? Function(String id)? pesem;
  KnjiznicaMidi Function()? knjiznica;

  /// Med urejanjem časovnice izvaja urejevalnik sam (neshranjene spremembe).
  int zaustavljeno = 0;

  int _zadnjiMs = -1;
  String? _pesemPlaybacka;
  bool _poslusam = false;

  /// Štart brez playbacka.
  String? rocnaPesem;
  Stopwatch? _ura;
  Timer? _tik;
  int _rocnoZadnji = -1;

  bool get rocnoTece => _ura != null;
  Duration get rocniCas => _ura?.elapsed ?? Duration.zero;

  void povezi() {
    if (_poslusam) return;
    _poslusam = true;
    Predvajanje.playback.pozicija.addListener(_obPlaybacku);
  }

  void _obPlaybacku() {
    final pl = Predvajanje.playback;
    final id = pl.igra;
    final ms = pl.pozicija.value.inMilliseconds;
    if (id == null) {
      _pesemPlaybacka = null;
      _zadnjiMs = -1;
      return;
    }
    if (id != _pesemPlaybacka) {
      _pesemPlaybacka = id;
      _zadnjiMs = -1;
    }
    // Pomik nazaj (npr. znova od začetka): od tam naprej znova.
    if (ms < _zadnjiMs - 1500) _zadnjiMs = ms - 1;
    final od = _zadnjiMs;
    _zadnjiMs = ms;
    _izvedi(id, od, ms);
  }

  void _izvedi(String id, int od, int doo) {
    if (zaustavljeno > 0 || Config.prekoVodje || doo <= od) return;
    final p = pesem?.call(id);
    final k = knjiznica?.call();
    if (p == null || k == null) return;
    for (final d in p.casovnica.med(od, doo)) {
      Midi.aplikacija.poslji(k.razsiri(d.zapis), knjiznica: k, samodejno: true).ignore();
    }
  }

  /// Nožno stikalo »Časovnica ▶/■«: štart ali ustavitev ure za [id] (brez playbacka).
  void preklopiRocno(String? id) {
    if (rocnoTece || id == null) {
      _tik?.cancel();
      _tik = null;
      _ura = null;
      rocnaPesem = null;
    } else {
      rocnaPesem = id;
      _ura = Stopwatch()..start();
      _rocnoZadnji = -1;
      _tik = Timer.periodic(const Duration(milliseconds: 20), (_) {
        final ms = _ura?.elapsedMilliseconds ?? 0;
        final od = _rocnoZadnji;
        _rocnoZadnji = ms;
        _izvedi(id, od, ms);
      });
    }
    notifyListeners();
  }

  /// Ob zaprtju pesmi se ročna ura ustavi.
  void obZaprtju(String id) {
    if (rocnaPesem == id) preklopiRocno(null);
  }
}
