import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../nastavitve.dart';
import 'prenos_webrtc.dart';

/// Govori: mikrofon te naprave gre na izhod središča (Windows ob mešalki, npr. USB v XR18 → in-ear).
/// Poslušaj: ta naprava sliši vhod središča (npr. USB izhod XR18).
enum VrstaGovora { govori, poslusaj }

/// Ena zvočna povezava (WebRTC) med napravo in središčem.
abstract class PovezavaGovora {
  Future<void> zapri();

  /// Stanje zveze: '' (še ni), 'povezujem', 'povezano', 'ni zveze'.
  ValueListenable<String> get zveza => ValueNotifier('');

  /// Za iskanje napak: stanje in koliko zvoka je šlo prek zveze.
  Future<String> opis() async => zveza.value;
}

/// Zvočni prenos (v aplikaciji WebRTC, v testih ponaredek).
abstract class PrenosGovora {
  /// Naprava: ponudba za povezavo s središčem (SDP z vsemi kandidati).
  Future<(PovezavaGovora, String)> ponudi(VrstaGovora vrsta, {String mikrofon = ''});

  Future<void> odgovor(PovezavaGovora p, String sdp);

  /// Središče: sprejme ponudbo; pri poslušanju pošilja zvok z [vir].
  Future<(PovezavaGovora, String)> sprejmi(VrstaGovora vrsta, String ponudba, {String vir = ''});

  /// Središče: kam gre govor (vse predvajanje WebRTC na tej napravi).
  Future<void> izberiIzhod(String id);

  /// Zvočne naprave: 'audioinput' ali 'audiooutput'.
  Future<List<({String id, String ime})>> naprave(String vrsta);
}

/// Govor in poslušanje prek špila: signalizacija gre po isti poti kot ostala sporočila (WiFi ali internet).
class Govor extends ChangeNotifier {
  Govor({PrenosGovora? prenos, Random? nakljucno})
    // ignore: prefer_initializing_formals
    : _prenos = prenos,
      id = List.generate(10, (_) => (nakljucno ?? Random()).nextInt(36).toRadixString(36)).join();

  static Govor aplikacija = Govor();

  PrenosGovora? _prenos;
  PrenosGovora get prenos => _prenos ??= PrenosWebRtc();

  /// Ta naprava (za odgovore središča).
  final String id;

  /// Ime člana (za seznam, kdo govori); nastavi main.
  String Function() mojeIme = () => '';

  /// Vodja: pošlje vsem sledilcem. Sledilec: pošlje vodji.
  void Function(Map<String, dynamic>)? vsem;
  void Function(Map<String, dynamic>)? vodji;

  /// Na tej platformi je lahko središče (WebRTC z izbiro izhoda): Windows.
  static bool sredisceMozno = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// Ta naprava je središče: vodi špil in je v nastavitvah izbrana za govor.
  bool get jeSredisce => vsem != null && sredisceMozno && Nastavitve.aplikacija.govorSredisce;

  /// Sledilec: vodja ima središče (Govori in Poslušaj delujeta).
  bool vodjaIma = false;

  /// Kdo govori (imena), za oznako na vseh napravah.
  List<String> govorijo = const [];

  VrstaGovora? aktivno;
  bool povezujem = false;
  String? napaka;
  PovezavaGovora? _moja;
  Timer? _cas;

  static Duration cakanje = const Duration(seconds: 12);

  /// Govori/Poslušaj na tej napravi sta mogoča.
  bool get mogoce => vodji != null && vodjaIma;

  Future<void> preklopi(VrstaGovora v) async {
    if (aktivno == v) return ustavi();
    await ustavi();
    await _zacni(v);
  }

  Future<void> _zacni(VrstaGovora v) async {
    if (!mogoce) {
      napaka = vodji == null ? 'Ni povezave z vodjo.' : 'Vodja nima zvoka za govor (Windows z mešalko).';
      notifyListeners();
      return;
    }
    aktivno = v;
    povezujem = true;
    napaka = null;
    notifyListeners();
    try {
      final (p, sdp) = await prenos.ponudi(v, mikrofon: Nastavitve.aplikacija.govorMikrofon);
      if (aktivno != v) {
        await p.zapri();
        return;
      }
      _moja = p;
      vodji?.call({'akcija': 'ponudba', 'id': id, 'v': v.name, 'sdp': sdp, 'ime': mojeIme()});
      _cas = Timer(cakanje, () {
        if (!povezujem) return;
        napaka = 'Vodja ni odgovoril.';
        ustavi();
      });
    } catch (e) {
      napaka = 'Zvok ne deluje: $e';
      aktivno = null;
      povezujem = false;
      notifyListeners();
    }
  }

  Future<void> ustavi() async {
    _cas?.cancel();
    zveza = '';
    final p = _moja;
    final bilo = aktivno;
    _moja = null;
    aktivno = null;
    povezujem = false;
    notifyListeners();
    await p?.zapri();
    if (bilo != null) vodji?.call({'akcija': 'konec', 'id': id});
  }

  /// Sledilec: sporočilo vodje (stanje ali odgovor na mojo ponudbo).
  Future<void> odVodje(Map<String, dynamic> j) async {
    if (j.containsKey('sredisce')) {
      vodjaIma = j['sredisce'] == true;
      govorijo = [for (final x in (j['govorijo'] as List?) ?? const []) '$x'];
      notifyListeners();
    }
    if (j['za'] != id) return;
    if (j['napaka'] case final String n) {
      napaka = n;
      await ustavi();
      return;
    }
    final p = _moja;
    if (p == null || j['sdp'] is! String || !povezujem) return;
    try {
      await prenos.odgovor(p, j['sdp'] as String);
      povezujem = false;
      _cas?.cancel();
      _spremljaj(p);
    } catch (e) {
      napaka = 'Zvok ne deluje: $e';
      await ustavi();
    }
    notifyListeners();
  }

  /// Stanje zvočne zveze moje povezave (za gumb).
  String zveza = '';

  void _spremljaj(PovezavaGovora p) {
    void spremeni() {
      if (_moja != p) return;
      zveza = p.zveza.value;
      if (zveza == 'ni zveze') {
        napaka = 'Zvočna zveza z vodjo ni vzpostavljena (požarni zid na PC-ju ali omrežje).';
        ustavi();
      }
      notifyListeners();
    }

    p.zveza.addListener(spremeni);
    spremeni();
    // Če se v 10 s ne poveže, je zveza neuspešna.
    Timer(const Duration(seconds: 10), () {
      if (_moja == p && zveza != 'povezano') {
        napaka = 'Zvočna zveza z vodjo se ni vzpostavila v 10 s (požarni zid na PC-ju ali omrežje).';
        ustavi();
      }
    });
  }

  /// Opis moje zveze (dolg pritisk na gumb).
  Future<String> opisMoje() async => (await _moja?.opis()) ?? '';

  /// Središče: opis vseh povezav (za nastavitve, iskanje napak).
  Future<List<String>> opisSej() async => [
    for (final s in _seje.values)
      '${s.ime.isEmpty ? '?' : s.ime} (${s.v == VrstaGovora.govori ? 'govori' : 'posluša'}): ${await s.p.opis()}',
  ];

  // ---------- Središče ----------

  final Map<String, ({PovezavaGovora p, VrstaGovora v, String ime})> _seje = {};

  /// Vodja je začel: objavi, ali ima središče, in nastavi izhod za govor.
  /// Izhod se nastavi šele ob prvem govoru (ne ob zagonu), da gonilnik ne more ustaviti zagona.
  void zacniSredisce() {
    _izhodNastavljen = false;
    objavi();
  }

  bool _izhodNastavljen = false;

  void objavi() => vsem?.call({
    'vrsta': 'govor',
    'sredisce': jeSredisce,
    'govorijo': [
      for (final s in _seje.values)
        if (s.v == VrstaGovora.govori) s.ime,
    ],
  });

  Future<void> odSledilca(Map<String, dynamic> u) async {
    final od = u['id']?.toString() ?? '';
    if (od.isEmpty) return;
    switch (u['akcija']) {
      case 'ponudba':
        await _seje.remove(od)?.p.zapri();
        if (!jeSredisce) {
          vsem?.call({'vrsta': 'govorOdgovor', 'za': od, 'napaka': 'Vodja nima zvoka za govor (Windows z mešalko).'});
          return;
        }
        final v = VrstaGovora.values.where((x) => x.name == u['v']).firstOrNull ?? VrstaGovora.govori;
        try {
          final n = Nastavitve.aplikacija;
          final (p, odg) = await n.varnoZvok(() async {
            if (!_izhodNastavljen && n.govorIzhod.isNotEmpty) {
              await prenos.izberiIzhod(n.govorIzhod).catchError((_) {});
              _izhodNastavljen = true;
            }
            return prenos.sprejmi(v, u['sdp']?.toString() ?? '', vir: n.govorVir);
          });
          _seje[od] = (p: p, v: v, ime: u['ime']?.toString() ?? '');
          vsem?.call({'vrsta': 'govorOdgovor', 'za': od, 'sdp': odg});
          objavi();
          notifyListeners();
        } catch (e) {
          vsem?.call({'vrsta': 'govorOdgovor', 'za': od, 'napaka': 'Vodja: $e'});
        }
      case 'konec':
        await _seje.remove(od)?.p.zapri();
        objavi();
        notifyListeners();
    }
  }

  /// Konec špila ali povezave: vse zvočne povezave se zaprejo.
  Future<void> pozabi() async {
    await ustavi();
    for (final s in _seje.values) {
      await s.p.zapri();
    }
    _seje.clear();
    vodjaIma = false;
    govorijo = const [];
    vsem = null;
    vodji = null;
    notifyListeners();
  }
}
