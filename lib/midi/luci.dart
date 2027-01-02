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

  /// Osnovne barve ročnih gumbov po vrsti not v skupini (washi 10–17, spoti 18–25, gobo 26–33).
  static const barve = ['rdeča', 'modra', 'zelena', 'bela', 'vijolična', 'cian', 'rumena', 'roza'];

  /// Skupina ročnih barv: 0 washi, 1 spoti, 2 gobo.
  static int nota(int skupina, int barva) => _skupine[skupina].$1 + barva;

  /// Skupina ročnih barv za skupino XY pada po imenu (null: brez barv, npr. center).
  static List<int> barvneSkupine(String imeSkupineXy) {
    final i = imeSkupineXy.toLowerCase();
    if (i.contains('vse')) return const [0, 1, 2];
    if (i.contains('gobo')) return const [2];
    if (i.contains('wash')) return const [0];
    if (i.contains('spot')) return const [1];
    return const [];
  }

  /// Prižgana barva (0–7) v skupini ali null.
  int? barva(int skupina) {
    final n = _rocno[skupina];
    return n == null ? null : n - _skupine[skupina].$1;
  }

  /// Teče preset (ukaz preseta z te naprave); ročni gumbi, »STOP vse« ali klic shranjenega ga ustavijo.
  bool presetTece = false;

  /// Center plesišča (CENTER L/D, CC 50–53), kot si ga nastavil na padu; gumb Vse ga med presetom le začasno
  /// premakne, naslednji preset ali »Sredina« ga vrne.
  final center = <int, int>{};
  bool centerPremaknjen = false;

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
        if (u.stevilka <= 53) {
          center[u.stevilka] = u.vrednost;
          centerPremaknjen = false;
        }
      } else if (u.vrednost > 0 && _ugasneRocno(u.stevilka)) {
        _rocno.clear();
        if (u.stevilka == 1) {
          presetTece = false;
        } else if (u.stevilka != ccUgasniRocno) {
          presetTece = true;
        }
      }
    } else if (u.vrsta == VrstaUkaza.nota && u.vrednost > 0) {
      final s = _skupina(u.stevilka);
      if (s == null) return;
      presetTece = false;
      // Gumb v QLC+ preklaplja: ponoven pritisk iste barve jo ugasne.
      if (_rocno[s] == u.stevilka) {
        _rocno.remove(s);
      } else {
        _rocno[s] = u.stevilka;
      }
      _izhodRocno = p.izhod;
    }
  }

  /// Shrani trenutno stanje na mesto. Z [cc] in [skupine] samo te pade in skupine ročnih barv, ostalo na
  /// mestu ostane (levi gobo in desni gobo gresta tako v isti preset).
  void shrani(int mesto, {Set<int>? cc, Set<int>? skupine}) {
    if (cc == null && skupine == null) {
      mesta[mesto] = {
        'p': [
          for (final e in _padi.entries) [e.key, e.value.$1, e.value.$2],
        ],
        'r': [for (final n in _rocno.values) n],
        'i': _izhodRocno,
      };
      return;
    }
    final staro = mesta[mesto] ?? const {};
    final padi = [
      for (final p in (staro['p'] as List? ?? const []))
        if (p is List && p.isNotEmpty && !(cc?.contains(p[0]) ?? false)) p,
      for (final e in _padi.entries)
        if (cc?.contains(e.key) ?? false) [e.key, e.value.$1, e.value.$2],
    ];
    final rocno = [
      for (final n in (staro['r'] as List? ?? const []))
        if (n is int && !(skupine?.contains(_skupina(n)) ?? false)) n,
      for (final e in _rocno.entries)
        if (skupine?.contains(e.key) ?? false) e.value,
    ];
    mesta[mesto] = {'p': padi, 'r': rocno, 'i': _izhodRocno.isEmpty ? (staro['i'] ?? '') : _izhodRocno};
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

  String vJson() => jsonEncode({
    for (final e in mesta.entries) '${e.key}': e.value,
    if (center.isNotEmpty) 'center': {for (final e in center.entries) '${e.key}': e.value},
  });

  void izJson(String? s) {
    mesta.clear();
    if (s == null || s.isEmpty) return;
    try {
      final j = jsonDecode(s);
      if (j is! Map) return;
      for (final e in j.entries) {
        if (e.key == 'center' && e.value is Map) {
          center.clear();
          for (final c in (e.value as Map).entries) {
            final k = int.tryParse(c.key.toString());
            if (k != null && c.value is int) center[k] = c.value as int;
          }
          continue;
        }
        final k = int.tryParse(e.key.toString());
        if (k != null && e.value is Map) mesta[k] = (e.value as Map).cast<String, dynamic>();
      }
    } catch (_) {}
  }

  /// »LUCI vse X Y«: vse gibljive luči na isto mesto. Med presetom premakne center (začasno), sicer
  /// ročne pade GOBO L/D, WASHI in SPOTI.
  List<PoslaniUkaz> ukaziVse(int x, int y, String Function(int cc) izhod) {
    MidiUkaz ukaz(int st, int vr) =>
        MidiUkaz(ime: 'Luči vse', vrsta: VrstaUkaza.cc, kanal: kanal, stevilka: st, vrednost: vr.clamp(0, 127));
    final cc = presetTece ? const [50, 52] : const [54, 56, 58, 60];
    if (presetTece) centerPremaknjen = true;
    return [
      for (final c in cc) ...[PoslaniUkaz(ukaz(c, x), izhod(c)), PoslaniUkaz(ukaz(c + 1, y), izhod(c + 1))],
    ];
  }

  /// Vrne center, če ga je gumb Vse premaknil (prazno sicer).
  List<PoslaniUkaz> ukaziSredina(String Function(int cc) izhod, {bool vedno = false}) {
    if (!centerPremaknjen && !vedno) return const [];
    centerPremaknjen = false;
    return [
      for (final e in center.entries)
        PoslaniUkaz(
          MidiUkaz(ime: 'Luči center', vrsta: VrstaUkaza.cc, kanal: kanal, stevilka: e.key, vrednost: e.value),
          izhod(e.key),
        ),
    ];
  }

  /// Razčleni »LUCI shrani 3« ali »LUCI poklici 3«: (shrani?, mesto) ali null.
  static (bool, int)? razcleni(String zapis) {
    final d = zapis.trim().split(RegExp(r'\s+'));
    if (d.length < 3 || d[0].toUpperCase() != 'LUCI') return null;
    if (d.length > 3 && d[1].toLowerCase() != 'shrani') return null;
    final st = int.tryParse(d[2]);
    if (st == null || st < 1 || st > mest) return null;
    return switch (d[1].toLowerCase()) {
      'shrani' => (true, st),
      'poklici' || 'pokliči' || 'preset' => (false, st),
      _ => null,
    };
  }

  /// Del shranjevanja iz »LUCI shrani 3 cc=54,55 r=2«: samo ti padi in skupine barv (null: vse).
  static ({Set<int>? cc, Set<int>? skupine}) delShranjevanja(String zapis) {
    Set<int>? cc, sk;
    for (final t in zapis.trim().split(RegExp(r'\s+')).skip(3)) {
      final v = t.split('=');
      if (v.length != 2) continue;
      final st = v[1].split(',').map(int.tryParse).whereType<int>().toSet();
      if (v[0] == 'cc') cc = st;
      if (v[0] == 'r') sk = st;
    }
    if (cc != null || sk != null) return (cc: cc ?? {}, skupine: sk ?? {});
    return (cc: null, skupine: null);
  }
}
