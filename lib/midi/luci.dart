import 'dart:convert';

import 'ukazi.dart';

/// Shranjeni položaji luči QLC+ (10 mest): aplikacija si zapomni zadnje poslane vrednosti XY padov
/// in ročnih barv na kanalu luči ter jih ob klicu pošlje znova.
///
/// Ukaza za makre in gumbe: »LUCI shrani 3« in »LUCI poklici 3«.
class ShranjeneLuci {
  /// MIDI kanal luči QLC+.
  static const kanal = 6;
  static const mest = 10;

  /// CC XY padov (CENTER L/D, GOBO L/D, WASHI, SPOTI).
  static bool jePad(int cc) => cc >= 50 && cc <= 61;

  /// Ročni gumbi (note) po skupinah; v vsaki skupini sveti največ eden.
  static const _skupine = [(10, 17), (18, 25), (26, 33), (34, 39)];

  /// CC »Ročno ugasni« (ugasne vse ročne barve in vzorce).
  static const ccUgasniRocno = 27;

  static int? _skupina(int nota) {
    for (final (i, (od, doo)) in _skupine.indexed) {
      if (nota >= od && nota <= doo) return i;
    }
    return null;
  }

  /// Ukaz, ki zažene preset luči (ali ustavi vse).
  static bool jePreset(PoslaniUkaz p) =>
      p.ukaz.xr == null &&
      p.ukaz.kanal == kanal &&
      p.ukaz.vrsta == VrstaUkaza.cc &&
      p.ukaz.vrednost > 0 &&
      _ugasneRocno(p.ukaz.stevilka);

  /// CC, ki zažene preset ali ustavi vse (ročne barve se takrat ugasnejo).
  static bool _ugasneRocno(int cc) =>
      cc == 1 || cc == ccUgasniRocno || (cc >= 30 && cc <= 41) || (cc >= 70 && cc <= 117);

  /// Zadnje vrednosti padov v vrstnem redu pošiljanja (zadnji premaknjeni je zadnji).
  final _padi = <int, (int, String)>{};

  /// Prižgana nota v vsaki skupini ročnih gumbov.
  final _rocno = <int, int>{};
  String _izhodRocno = '';

  /// Shranjena mesta: številka 1–10 → JSON.
  final Map<int, Map<String, dynamic>> mesta = {};

  bool get imaStanje => _padi.isNotEmpty || _rocno.isNotEmpty;

  /// Zabeleži poslan ukaz (kliče se za vsak ukaz, ki ga ta naprava pošlje).
  void zabelezi(PoslaniUkaz p) {
    final u = p.ukaz;
    if (u.xr != null || u.kanal != kanal) return;
    if (u.vrsta == VrstaUkaza.cc) {
      if (jePad(u.stevilka)) {
        _padi.remove(u.stevilka);
        _padi[u.stevilka] = (u.vrednost, p.izhod);
      } else if (u.vrednost > 0 && _ugasneRocno(u.stevilka)) {
        _rocno.clear();
      }
    } else if (u.vrsta == VrstaUkaza.nota && u.vrednost > 0) {
      final s = _skupina(u.stevilka);
      if (s == null) return;
      // Gumb v QLC+ preklaplja: ponoven pritisk iste barve jo ugasne.
      if (_rocno[s] == u.stevilka) {
        _rocno.remove(s);
      } else {
        _rocno[s] = u.stevilka;
      }
      _izhodRocno = p.izhod;
    }
  }

  void shrani(int mesto) {
    mesta[mesto] = {
      'p': [
        for (final e in _padi.entries) [e.key, e.value.$1, e.value.$2],
      ],
      'r': [for (final n in _rocno.values) n],
      'i': _izhodRocno,
    };
  }

  /// Ukazi, ki obnovijo shranjeno mesto (prazno, če mesto ni shranjeno).
  List<PoslaniUkaz> ukaziZa(int mesto) {
    final m = mesta[mesto];
    if (m == null) return const [];
    final izhod = m['i']?.toString() ?? '';
    MidiUkaz ukaz(VrstaUkaza v, int st, int vr) =>
        MidiUkaz(ime: 'Luči shranjeno $mesto', vrsta: v, kanal: kanal, stevilka: st, vrednost: vr);
    return [
      // Najprej ugasni ročne barve, ker gumbi v QLC+ preklapljajo.
      PoslaniUkaz(ukaz(VrstaUkaza.cc, ccUgasniRocno, 127), izhod),
      for (final n in (m['r'] as List? ?? const []))
        if (n is int) PoslaniUkaz(ukaz(VrstaUkaza.nota, n, 127), izhod),
      for (final p in (m['p'] as List? ?? const []))
        if (p is List && p.length >= 2 && p[0] is int && p[1] is int) ...[
          // QLC+ pad piše samo ob spremembi, zato najprej sosednja vrednost.
          PoslaniUkaz(ukaz(VrstaUkaza.cc, p[0] as int, (p[1] as int) ^ 1), p.length > 2 ? p[2].toString() : izhod),
          PoslaniUkaz(ukaz(VrstaUkaza.cc, p[0] as int, p[1] as int), p.length > 2 ? p[2].toString() : izhod),
        ],
    ];
  }

  String vJson() => jsonEncode({for (final e in mesta.entries) '${e.key}': e.value});

  void izJson(String? s) {
    mesta.clear();
    if (s == null || s.isEmpty) return;
    try {
      final j = jsonDecode(s);
      if (j is! Map) return;
      for (final e in j.entries) {
        final k = int.tryParse(e.key.toString());
        if (k != null && e.value is Map) mesta[k] = (e.value as Map).cast<String, dynamic>();
      }
    } catch (_) {}
  }

  /// Razčleni »LUCI shrani 3« ali »LUCI poklici 3«: (shrani?, mesto) ali null.
  static (bool, int)? razcleni(String zapis) {
    final d = zapis.trim().split(RegExp(r'\s+'));
    if (d.length != 3 || d[0].toUpperCase() != 'LUCI') return null;
    final st = int.tryParse(d[2]);
    if (st == null || st < 1 || st > mest) return null;
    return switch (d[1].toLowerCase()) {
      'shrani' => (true, st),
      'poklici' || 'pokliči' => (false, st),
      _ => null,
    };
  }
}
