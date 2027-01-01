import 'dart:async';

import 'package:flutter/foundation.dart';

import '../nastavitve.dart';
import 'idca.dart';
import 'osc.dart';
import 'prenos.dart';

enum VrstaTraku { kanal, vhod, fx, aux, lr, fxSend, dca }

/// Trak na mešalki XR18: kanal 1–16, AUX vhod, FX povratek, AUX (bus, npr. in-ear) ali glavni izhod (LR).
class Trak {
  const Trak(this.id, this.osnova, this.privzetoIme, this.vrsta, [this.st = 0]);

  final String id;
  final String osnova;
  final String privzetoIme;
  final VrstaTraku vrsta;
  final int st;

  /// Trak, ki gre v glavni mix in na AUX-e (kanal, AUX vhod, FX povratek).
  bool get jeVir => vrsta == VrstaTraku.kanal || vrsta == VrstaTraku.vhod || vrsta == VrstaTraku.fx;

  // DCA mize (/dca/1 …) ima fejder in mute neposredno, brez »mix«.
  String get fejder => vrsta == VrstaTraku.dca ? '$osnova/fader' : '$osnova/mix/fader';

  /// 1 = vklopljen, 0 = mute.
  String get vklop => vrsta == VrstaTraku.dca ? '$osnova/on' : '$osnova/mix/on';

  /// »Mix on«: ali gre trak v glavni mix (ozvočenje).
  String get lr => '$osnova/mix/lr';

  /// Pošiljanje na AUX 1–6 ali na efekt (7–10 = FX 1–4).
  String posiljanje(int aux) => '$osnova/mix/${aux.toString().padLeft(2, '0')}/level';
  String get naslovImena => '$osnova/config/name';
  String get naslovBarve => '$osnova/config/color';

  /// Številka ikone traku na mizi (kot v X Air Edit in Mixing Stationu); samo kanali 1–16.
  String? get naslovIkone => vrsta == VrstaTraku.kanal ? '$osnova/config/icon' : null;

  /// Gain predojačevalca (samo kanali 1–16): 0–1 = −12 … +60 dB.
  String? get gain => vrsta == VrstaTraku.kanal ? '/headamp/${_dv(st)}/gain' : null;

  /// Fejder tega traku za pogled: glavni (0) ali pošiljanje na AUX [aux].
  String fejderZa(int aux) => aux == 0 || !jeVir ? fejder : posiljanje(aux);

  static String _dv(int i) => i.toString().padLeft(2, '0');

  static final vsi = <Trak>[
    for (var i = 1; i <= 16; i++) Trak('ch${_dv(i)}', '/ch/${_dv(i)}', 'Ch $i', VrstaTraku.kanal, i),
    const Trak('aux', '/rtn/aux', 'Aux in', VrstaTraku.vhod),
    for (var i = 1; i <= 4; i++) Trak('fx$i', '/rtn/$i', 'FX $i', VrstaTraku.fx, i),
    for (var i = 1; i <= 6; i++) Trak('bus$i', '/bus/$i', 'AUX $i', VrstaTraku.aux, i),
    for (var i = 1; i <= 4; i++) Trak('fxs$i', '/fxsend/$i', 'FX $i send', VrstaTraku.fxSend, i),
    for (var i = 1; i <= 4; i++) Trak('dca$i', '/dca/$i', 'DCA $i', VrstaTraku.dca, i),
    const Trak('lr', '/lr', 'LR', VrstaTraku.lr),
  ];

  static final viri = [
    for (final t in vsi)
      if (t.jeVir) t,
  ];

  static Trak? zId(String id) => vsi.where((t) => t.id == id).firstOrNull;
  static Trak aux(int n) => vsi.firstWhere((t) => t.vrsta == VrstaTraku.aux && t.st == n);
  static Trak get glavni => vsi.firstWhere((t) => t.vrsta == VrstaTraku.lr);
}

/// En korak ukaza XR: nastavi [naslov] na [vrednost] ali ga preklopi (0/1), oziroma premakni iDCA.
class KorakXr {
  const KorakXr.nastavi(this.naslov, this.vrednost, {this.cas})
    : preklop = false,
      idca = 0,
      db = 0,
      za = null,
      gain = false;
  const KorakXr.preklopi(this.naslov)
    : vrednost = null,
      preklop = true,
      idca = 0,
      db = 0,
      cas = 0,
      za = null,
      gain = false;
  const KorakXr.idca(this.idca, this.db, {this.cas, this.za})
    : naslov = '',
      vrednost = null,
      preklop = false,
      gain = false;

  /// Relativni premik fejderja ali gaina za [za] dB (»XR fader 3 -=10«, »XR gain 1 +=5«).
  const KorakXr.za(this.naslov, double this.za, {this.cas, this.gain = false})
    : vrednost = null,
      preklop = false,
      idca = 0,
      db = 0;

  final String naslov;
  final Object? vrednost;
  final bool preklop;
  final int idca;
  final double db;

  /// Relativna sprememba v dB (null = absolutna vrednost).
  final double? za;

  /// [naslov] je gain (−12 … +60 dB), ne fejder.
  final bool gain;

  /// Čas prehoda v ms (null = iz nastavitev, 0 = takoj).
  final int? cas;

  /// Ali se vrednost spreminja postopno (fejder, pošiljanje, gain, iDCA); mute in mix on sta takojšnja.
  bool get zvezno => idca > 0 || za != null || (vrednost is double && !preklop);
}

/// Gain v dB iz vrednosti 0–1 in nazaj (XR18: −12 … +60 dB).
double dbIzGaina(double v) => -12 + v.clamp(0.0, 1.0) * 72;
double gainIzDb(double db) => ((db + 12) / 72).clamp(0.0, 1.0);

/// Mešalka Behringer XR18 prek OSC. Povezana je naprava vodje (ali naprava z »Mešalka iz te naprave«),
/// druge naprave dobijo stanje od vodje in mu pošiljajo spremembe.
class Mikser extends ChangeNotifier {
  static Mikser aplikacija = Mikser();

  static const vrata = 10024;

  /// Ustvari povezavo UDP (v testih simulator); null, če naprava UDP ne zmore (brskalnik).
  PrenosOsc? Function() ustvari = ustvariPrenosOsc;

  /// Ali se ta naprava sme sama povezati z mešalko (vodja ali »Mešalka iz te naprave«); nastavi main.
  bool Function() smeNeposredno = () => true;

  /// Vodja: pošlje sporočilo vsem sledilcem.
  void Function(Map<String, dynamic>)? vsem;

  /// Sledilec: pošlje ukaz vodji.
  void Function(Map<String, dynamic>)? vodji;

  /// Vrednosti parametrov po naslovih OSC (npr. /ch/01/mix/fader → 0.75).
  final Map<String, Object> stanje = {};

  PrenosOsc? _prenos;
  StreamSubscription<Uint8List>? _narocnina;
  String? _ip;
  Timer? _utrip;
  DateTime? _zadnjic;

  /// Mešalka odgovarja (neposredno ali pri vodji).
  bool povezan = false;
  String? napaka;

  /// Sledilec: stanje mešalke je prišlo od vodje.
  bool odVodje = false;

  /// Ta naprava je sama povezana z mešalko.
  bool get neposredno => _prenos != null;

  /// Okno mešalke ima smisel: naprava je povezana ali ima stanje od vodje.
  bool get vidno => neposredno || odVodje;

  /// Virtualni DCA-ji: neposredno iz nastavitev te naprave, pri sledilcu od vodje.
  List<Idca> _skupineOdVodje = const [];
  List<Idca> get skupine => neposredno || !odVodje ? Nastavitve.aplikacija.mikserSkupine : _skupineOdVodje;

  /// Trenutni dvig vsakega iDCA (po številki od 1) v dB.
  final Map<int, double> idca = {};

  // ---------- Merilniki ----------

  /// Raven signala po trakovih (0–1), samo ko je okno mešalke kje odprto.
  final meritve = ValueNotifier<Map<String, double>>(const {});

  bool _meriTu = false;
  DateTime? _meriDrugiDo;
  Timer? _meriUtrip;
  DateTime _zadnjaObjavaMeritev = DateTime(0);

  bool get _merilnikiPotrebni => _meriTu || (_meriDrugiDo != null && DateTime.now().isBefore(_meriDrugiDo!));

  /// Okno mešalke na tej napravi odprto ali zaprto.
  void merilniki(bool odprto) {
    _meriTu = odprto;
    _meriUtrip?.cancel();
    _meriUtrip = null;
    if (!odprto) {
      if (!_merilnikiPotrebni) meritve.value = const {};
      return;
    }
    void zahtevaj() {
      if (neposredno) {
        _narociMeritve();
      } else {
        vodji?.call({'akcija': 'meri'});
      }
    }

    zahtevaj();
    _meriUtrip = Timer.periodic(const Duration(seconds: 4), (_) => zahtevaj());
  }

  /// /meters/1: mešalka 10 s pošilja ravni vseh vhodov in izhodov.
  void _narociMeritve() {
    if (_merilnikiPotrebni) _poslji(const Osc('/meters', ['/meters/1']));
  }

  /// Indeksi v /meters/1 (X Air): 0–15 kanali, 16–17 AUX vhod, 18–25 FX povratki, 26–31 AUX, 36–37 LR.
  static final Map<int, String> _indeksMerilnika = {
    for (var i = 0; i < 16; i++) i: Trak.vsi[i].id,
    16: 'aux',
    17: 'aux',
    for (var i = 0; i < 8; i++) 18 + i: 'fx${i ~/ 2 + 1}',
    for (var i = 0; i < 6; i++) 26 + i: 'bus${i + 1}',
    for (var i = 0; i < 4; i++) 32 + i: 'fxs${i + 1}',
    36: 'lr',
    37: 'lr',
  };

  void _prejmiMeritve(Uint8List b) {
    if (b.length < 4) return;
    final d = ByteData.sublistView(b);
    final n = d.getInt32(0, Endian.little);
    final out = <String, double>{};
    for (var i = 0; i < n && 4 + i * 2 + 1 < b.length; i++) {
      final id = _indeksMerilnika[i];
      if (id == null) continue;
      final db = d.getInt16(4 + i * 2, Endian.little) / 256;
      final v = ((db + 60) / 60).clamp(0.0, 1.0);
      if (v > (out[id] ?? 0)) out[id] = v;
    }
    meritve.value = out;
    // Sledilcem z odprtim oknom največ 10-krat na sekundo.
    if (_meriDrugiDo != null && DateTime.now().isBefore(_meriDrugiDo!)) {
      final zdaj = DateTime.now();
      if (zdaj.difference(_zadnjaObjavaMeritev) >= const Duration(milliseconds: 100)) {
        _zadnjaObjavaMeritev = zdaj;
        vsem?.call({
          'vrsta': 'mikser',
          'm': {for (final e in out.entries) e.key: (e.value * 100).round()},
        });
      }
    }
  }

  // ---------- Povezava ----------

  /// Poveže ali odklopi mešalko glede na nastavitve (naslov IP) in vlogo na špilu.
  Future<void> preveri() async {
    if (_preverjam) {
      _znova = true;
      return;
    }
    _preverjam = true;
    try {
      do {
        _znova = false;
        final ip = Nastavitve.aplikacija.mikserIp.trim();
        final zelim = ip.isNotEmpty && smeNeposredno();
        if (zelim && (ip != _ip || _prenos == null)) {
          await _povezi(ip);
        } else if (!zelim && _prenos != null) {
          await odklopi();
        }
      } while (_znova);
    } finally {
      _preverjam = false;
    }
  }

  bool _preverjam = false;
  bool _znova = false;

  Future<void> _povezi(String ip) async {
    await odklopi();
    final p = ustvari();
    if (p == null) return;
    try {
      await p.odpri(ip, vrata);
    } catch (e) {
      napaka = 'Mešalke na $ip ni mogoče odpreti: $e';
      notifyListeners();
      return;
    }
    _prenos = p;
    _ip = ip;
    _zadnjiPoskus = DateTime.now();
    napaka = null;
    _narocnina = p.prejeto.listen(_prejmi);
    _utrip = Timer.periodic(utripPo, (_) => _utripni());
    _utripni();
    // Branje vseh vrednosti se začne, ko mešalka prvič odgovori (_prejmi).
    _objaviVse();
    notifyListeners();
  }

  Future<void> odklopi() async {
    _ustaviPrehode();
    meritve.value = const {};
    _utrip?.cancel();
    _utrip = null;
    for (final t in _potrditve.values) {
      t.cancel();
    }
    _potrditve.clear();
    await _narocnina?.cancel();
    _narocnina = null;
    await _prenos?.zapri();
    final bil = _prenos != null;
    _prenos = null;
    _ip = null;
    _branje++;
    beremVseh = 0;
    if (bil) {
      povezan = false;
      stanje.clear();
      _intercomi.clear();
      _casiIntercomov.clear();
      govorijo = const [];
      _objaviVse();
      notifyListeners();
    }
  }

  void _poslji(Osc o) => _prenos?.poslji(o.vBajte());

  /// Kako pogosto se ob izpadu mize vtičnica odpre znova.
  static Duration ponovnoPo = const Duration(seconds: 8);

  /// Utrip (/xremote, /xinfo) in tišina, po kateri miza velja za nepovezano (v testih krajša).
  static Duration utripPo = const Duration(seconds: 4);
  static Duration tisinaPo = const Duration(seconds: 10);

  /// /xremote: mešalka 10 s pošilja vse spremembe (tudi iz Mixing Stationa); /xinfo preveri, ali odgovarja.
  DateTime? _zadnjiPoskus;

  void _utripni() {
    // Miza ne odgovarja: vtičnico odpri znova (na Windows po izpadu omrežja stara ne sprejema več ničesar).
    final p = _prenos;
    final ip = _ip;
    final zdaj = DateTime.now();
    if (!povezan && p != null && ip != null && zdaj.difference(_zadnjiPoskus ?? DateTime(0)) > ponovnoPo) {
      _zadnjiPoskus = zdaj;
      p
          .odpri(ip, vrata)
          .then((_) {
            if (_prenos == p) {
              _poslji(const Osc('/xremote'));
              _poslji(const Osc('/xinfo'));
            }
          })
          .catchError((Object _) {});
    }
    _poslji(const Osc('/xremote'));
    _narociMeritve();
    _poslji(const Osc('/xinfo'));
    final z = _zadnjic;
    if (povezan && (z == null || DateTime.now().difference(z) > tisinaPo)) {
      povezan = false;
      _objaviVse();
      notifyListeners();
    }
  }

  /// Vsi parametri, ki jih kaže okno mešalke.
  static List<String> get _naslovi => [
    for (final t in Trak.vsi) ...[
      t.naslovImena,
      t.naslovBarve,
      ?t.naslovIkone,
      t.fejder,
      t.vklop,
      ?t.gain,
      if (t.jeVir) ...[t.lr, for (var a = 1; a <= 6; a++) t.posiljanje(a)],
    ],
  ];

  // ---------- Branje mize ----------

  int _branje = 0;

  /// Čakanje na odgovore po vsakem krogu branja (v testih krajše).
  @visibleForTesting
  static int pocakajPoKrogu = 300;
  int get _pocakajPoKrogu => pocakajPoKrogu;
  final Set<String> _beremNaslove = {};
  final Set<String> _odgovorjeni = {};

  /// Branje vseh vrednosti z mize: koliko je prebranih od koliko (0 vseh = ne berem).
  int beremPrebrano = 0;
  int beremVseh = 0;

  /// Sledilec: vodja bere mizo.
  bool _beremPriVodji = false;

  bool get berem => beremVseh > 0 || _beremPriVodji;

  /// Koliko vrednosti po zadnjem branju ni prišlo z mize (0 = vse).
  int neprebranih = 0;

  /// Okno se sme premikati: miza odgovarja in ni sredi branja (da premik ne zamenja še neprebrane vrednosti).
  bool get pripravljen => povezan && !berem && !zaklenjenTehniku;

  // ---------- Tonski tehnik ----------

  /// Ali je ta naprava tonski tehnik (nastavi main iz vlog).
  bool Function() jeTehnik = () => false;

  /// Do kdaj sme tehnik urejati mizo: na vodji iz nastavitev, sledilec ga dobi od vodje.
  int _tehnikDoOdVodje = 0;
  int get tehnikDo => vsem != null || neposredno ? Nastavitve.aplikacija.mikserTehnikDo : _tehnikDoOdVodje;

  /// Administrator je za 24 ur dovolil, da mizo ureja tudi tonski tehnik.
  bool get tehnikSme => DateTime.now().millisecondsSinceEpoch < tehnikDo;

  /// Tehnik brez dovoljenja mizo samo gleda in posluša.
  bool get zaklenjenTehniku => jeTehnik() && !tehnikSme;

  static const veljavnostTehnika = Duration(hours: 24);

  /// Administrator: dovoli ali prepove urejanje mize tehniku (na vodji takoj, sicer pošlje vodji).
  void dovoliTehniku(bool da) {
    final ms = da ? DateTime.now().add(veljavnostTehnika).millisecondsSinceEpoch : 0;
    if (vsem != null || neposredno || vodji == null) {
      Nastavitve.aplikacija.nastaviMikserTehnikDo(ms);
      _objaviVse();
      notifyListeners();
    } else {
      _tehnikDoOdVodje = ms;
      notifyListeners();
      _vodji({'akcija': 'tehnik', 'do': ms});
    }
  }

  /// Ukaz za vodjo; tehnik ga označi, da ga vodja brez dovoljenja zavrne.
  void _vodji(Map<String, dynamic> u) => vodji?.call({...u, if (jeTehnik()) 'tehnik': true});

  /// Vpraša mešalko za vse vrednosti (naslov brez argumenta vrne vrednost): po malem, da miza in omrežje
  /// ničesar ne zavržeta, in še enkrat za tiste, ki niso prišle.
  Future<void> _preberiVse() async {
    final id = ++_branje;
    final p = _prenos;
    final vsi = _naslovi;
    _beremNaslove
      ..clear()
      ..addAll(vsi);
    _odgovorjeni.clear();
    beremVseh = vsi.length;
    beremPrebrano = 0;
    _zaObjavo['berem'] = true;
    _objaviKasneje();
    notifyListeners();
    var prejPrebrano = -1;
    for (var krog = 0; krog < 4; krog++) {
      // Krog brez enega novega odgovora: miza teh naslovov ne pozna, ponavljanje ne pomaga.
      if (_odgovorjeni.length == prejPrebrano) break;
      prejPrebrano = _odgovorjeni.length;
      final manjka = [
        for (final n in vsi)
          if (!_odgovorjeni.contains(n)) n,
      ];
      if (manjka.isEmpty) break;
      for (var i = 0; i < manjka.length; i++) {
        if (_branje != id || _prenos != p) return;
        _poslji(Osc(manjka[i]));
        if (i % 8 == 7) await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      await Future<void>.delayed(Duration(milliseconds: _pocakajPoKrogu + krog * 200));
    }
    if (_branje != id) return;
    neprebranih = vsi.where((n) => !_odgovorjeni.contains(n)).length;
    beremVseh = 0;
    _beremNaslove.clear();
    _zaObjavo['berem'] = false;
    _objaviVse();
    notifyListeners();
  }

  /// Vrednost, ki je ni v stanju: vpraša mizo in počaka do 1 s. Vrne, ali je prišla.
  Future<bool> _pocakajVrednost(String naslov) async {
    if (stanje.containsKey(naslov)) return true;
    _poslji(Osc(naslov));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (stanje.containsKey(naslov)) return true;
      if (i == 9) _poslji(Osc(naslov));
    }
    return false;
  }

  void _prejmi(Uint8List b) {
    var spremembe = false;
    final prej = povezan;
    for (final o in Osc.izBajtov(b)) {
      _zadnjic = DateTime.now();
      if (o.naslov == '/meters/1') {
        if (o.vrednost case final Uint8List m) _prejmiMeritve(m);
        if (!povezan) {
          povezan = true;
          spremembe = true;
        }
        continue;
      }
      if (!povezan) {
        povezan = true;
        napaka = null;
        spremembe = true;
        _zaObjavo['povezan'] = true;
      }
      final v = o.vrednost;
      if (v == null || o.naslov == '/xinfo' || o.naslov == '/status') continue;
      if (_beremNaslove.contains(o.naslov) && _odgovorjeni.add(o.naslov)) {
        beremPrebrano = _odgovorjeni.length;
        spremembe = true;
      }
      if (stanje[o.naslov] != v) {
        stanje[o.naslov] = v;
        _zaObjavo[o.naslov] = v;
        spremembe = true;
      }
    }
    // Miza je (spet) odgovorila: preberi vse, kar kaže okno.
    if (!prej && povezan && _prenos != null) _preberiVse().ignore();
    if (spremembe) {
      _objaviKasneje();
      notifyListeners();
    }
  }

  // ---------- Nastavljanje ----------

  final Map<String, Timer> _potrditve = {};

  /// Nastavi parameter (fejder, mute …): neposredno mešalki ali prek vodje. Ustavi prehod na tem naslovu.
  void nastavi(String naslov, Object vrednost) {
    _prehodi.remove(naslov)?.cancel();
    _nastavi(naslov, vrednost);
  }

  void _nastavi(String naslov, Object vrednost) {
    stanje[naslov] = vrednost;
    notifyListeners();
    if (neposredno) {
      _poslji(Osc(naslov, [vrednost]));
      _zaObjavo[naslov] = vrednost;
      _objaviKasneje();
      // Potrditev: mešalka vrne vrednost, kot jo ima zares (če se ukaz izgubi, se popravi tudi okno).
      _potrditve[naslov]?.cancel();
      _potrditve[naslov] = Timer(const Duration(milliseconds: 300), () {
        _potrditve.remove(naslov);
        _poslji(Osc(naslov));
      });
    } else {
      _vodji({
        'akcija': 'nastavi',
        'n': {naslov: vrednost},
      });
    }
  }

  /// Mute ali »mix on«: preklopi 0/1.
  void preklopi(String naslov) => nastavi(naslov, (stanje[naslov] as num? ?? 1).toInt() == 1 ? 0 : 1);

  double fejder(String naslov) => (stanje[naslov] as num?)?.toDouble() ?? 0;
  bool vklopljen(String naslov) => (stanje[naslov] as num? ?? 1).toInt() == 1;

  String ime(Trak t) {
    final s = stanje[t.naslovImena]?.toString().trim() ?? '';
    return s.isEmpty ? t.privzetoIme : s;
  }

  /// Številka ikone traku z mize (0 = ni).
  int ikona(Trak t) => t.naslovIkone == null ? 0 : (stanje[t.naslovIkone] as num?)?.toInt() ?? 0;

  /// Barva traku z mešalke (0–15, kot v Mixing Stationu).
  int barva(Trak t) => (stanje[t.naslovBarve] as num?)?.toInt() ?? 0;

  // ---------- Ukazi XR (makri, nožno stikalo) ----------

  /// Izvede zapis »XR …« (iz makra ali gumba). [samodejno] (ob odprtju pesmi, rundi) izvede samo naprava,
  /// povezana z mešalko; ročne ukaze druge naprave pošljejo vodji.
  void izvediZapis(String zapis, {bool samodejno = false}) {
    if (!neposredno) {
      if (!samodejno) _vodji({'akcija': 'zapis', 'z': zapis});
      return;
    }
    for (final k in razcleniXr(zapis)) {
      _izvedi(k);
    }
  }

  void _izvedi(KorakXr k) {
    final cas = k.cas ?? Nastavitve.aplikacija.mikserPrehod;
    if (k.idca > 0) {
      final cilj = k.za != null ? (idca[k.idca] ?? 0) + k.za! : k.db;
      _premakniIdca(k.idca, cilj, cas);
    } else if (k.preklop) {
      preklopi(k.naslov);
    } else if (k.za case final za?) {
      final f = (stanje[k.naslov] as num?)?.toDouble();
      if (f == null) {
        // Vrednost ni prebrana (npr. gain, ki ga okno ne kaže): vprašaj mizo, nato prištej.
        _pocakajVrednost(k.naslov).then((ok) {
          if (ok) _izvedi(k);
        }).ignore();
        return;
      }
      final cilj = k.gain ? gainIzDb(dbIzGaina(f) + za) : (f <= 0 ? 0.0 : fejderIzDb(dbIzFejderja(f) + za));
      _premakni(k.naslov, cilj, cas);
    } else if (k.vrednost case final double v when k.zvezno) {
      _premakni(k.naslov, v, cas);
    } else if (k.vrednost case final v?) {
      nastavi(k.naslov, v);
    }
  }

  // ---------- Prehodi ----------

  /// Tekoči prehodi po naslovih (iDCA: »idca1«); nov ukaz ali ročni premik ustavi starega.
  final Map<String, Timer> _prehodi = {};
  static const _korakPrehoda = Duration(milliseconds: 50);

  /// Fejder (ali pošiljanje, gain) postopno premakne na [cilj] v [ms] milisekundah.
  void _premakni(String naslov, double cilj, int ms) {
    _prehodi.remove(naslov)?.cancel();
    final zacetek = (stanje[naslov] as num?)?.toDouble();
    final korakov = ms ~/ _korakPrehoda.inMilliseconds;
    if (zacetek == null || korakov <= 1 || zacetek == cilj) {
      _nastavi(naslov, cilj);
      return;
    }
    var i = 0;
    _prehodi[naslov] = Timer.periodic(_korakPrehoda, (t) {
      i++;
      if (i >= korakov) {
        t.cancel();
        _prehodi.remove(naslov);
      }
      _nastavi(naslov, i >= korakov ? cilj : zacetek + (cilj - zacetek) * i / korakov);
    });
  }

  void _premakniIdca(int st, double cilj, int ms) {
    final kljuc = 'idca$st';
    _prehodi.remove(kljuc)?.cancel();
    final zacetek = idca[st] ?? 0;
    final korakov = ms ~/ _korakPrehoda.inMilliseconds;
    if (korakov <= 1 || zacetek == cilj || !neposredno) {
      nastaviIdca(st, cilj);
      return;
    }
    var i = 0;
    _prehodi[kljuc] = Timer.periodic(_korakPrehoda, (t) {
      i++;
      if (i >= korakov) {
        t.cancel();
        _prehodi.remove(kljuc);
      }
      nastaviIdca(st, i >= korakov ? cilj : zacetek + (cilj - zacetek) * i / korakov);
    });
  }

  void _ustaviPrehode() {
    for (final t in _prehodi.values) {
      t.cancel();
    }
    _prehodi.clear();
  }

  /// Trak po imenu v ukazu: 1–16 (kanali), in (AUX vhod), fx1–fx4, aux1–aux6, lr ali ime kanala z mešalke.
  List<Trak> _trakovi(String s) {
    final out = <Trak>[];
    for (final d in s.split(',')) {
      final t = d.trim().toLowerCase();
      if (t.isEmpty) continue;
      final razpon = RegExp(r'^(\d+)-(\d+)$').firstMatch(t);
      if (razpon != null) {
        for (var i = int.parse(razpon[1]!); i <= int.parse(razpon[2]!); i++) {
          if (i >= 1 && i <= 16) out.add(Trak.vsi[i - 1]);
        }
        continue;
      }
      final st = int.tryParse(t);
      if (st != null) {
        if (st >= 1 && st <= 16) out.add(Trak.vsi[st - 1]);
        continue;
      }
      final po = switch (t) {
        'in' => Trak.zId('aux'),
        'lr' => Trak.glavni,
        _ when t.startsWith('fx') => Trak.zId(t),
        _ when t.startsWith('aux') && int.tryParse(t.substring(3)) != null => Trak.zId('bus${t.substring(3)}'),
        _ => Trak.vsi.where((x) => ime(x).toLowerCase().replaceAll(' ', '') == t).firstOrNull,
      };
      if (po != null) out.add(po);
    }
    return out;
  }

  /// Relativna sprememba »+=5« ali »-=10« (dB); null, če ni relativna.
  static double? _za(String s) {
    final m = RegExp(r'^([+-])=\s*(\d+(?:[.,]\d+)?)').firstMatch(s.trim().toLowerCase());
    if (m == null) return null;
    final v = double.parse(m[2]!.replaceAll(',', '.'));
    return m[1] == '-' ? -v : v;
  }

  static double? _db(String s) {
    if (s.contains('=')) return null;
    final t = s.toLowerCase().replaceAll('db', '').replaceAll('+', '').trim();
    if (t == '-inf' || t == 'off' || t == '−∞') return double.negativeInfinity;
    return double.tryParse(t.replaceAll(',', '.'));
  }

  /// Razčleni ukaze XR, npr. »XR mute 1,3-5 on«, »XR mix 2 off«, »XR fader 4 -10«, »XR send 1 aux2 -5«,
  /// »XR idca 1 3«, »XR /ch/01/mix/on 0« (neposreden naslov OSC). Neznani deli se preskočijo.
  List<KorakXr> razcleniXr(String zapis) {
    final out = <KorakXr>[];
    for (final del in zapis.split(';')) {
      // »1, 2, 3« je isto kot »1,2,3«.
      var s = del.trim().replaceAll(RegExp(r'\s*,\s*'), ',');
      if (s.toUpperCase().startsWith('XR ')) s = s.substring(3).trim();
      if (s.isEmpty) continue;
      final b = s.split(RegExp(r'\s+'));
      // Čas prehoda na koncu: »2s«, »0.5s«, »0s« (takoj).
      int? cas;
      final c = RegExp(r'^(\d+(?:[.,]\d+)?)s$').firstMatch(b.last.toLowerCase());
      if (c != null && b.length > 2) {
        cas = (double.parse(c[1]!.replaceAll(',', '.')) * 1000).round();
        b.removeLast();
      }
      if (b.first.startsWith('/')) {
        if (b.length < 2) continue;
        final v = b.sublist(1).join(' ');
        out.add(KorakXr.nastavi(b.first, v.contains('.') ? double.tryParse(v) ?? v : int.tryParse(v) ?? v));
        continue;
      }
      final ukaz = b.first.toLowerCase();
      if (b.length < 3) continue;
      final vklop = b.last.toLowerCase();
      switch (ukaz) {
        case 'mute':
        case 'mix':
          for (final t in _trakovi(b[1])) {
            if (ukaz == 'mix' && !t.jeVir) continue;
            final naslov = ukaz == 'mute' ? t.vklop : t.lr;
            if (vklop == 'preklopi' || vklop == 'toggle') {
              out.add(KorakXr.preklopi(naslov));
            } else if (vklop == 'on' || vklop == 'off') {
              // Mute on pomeni, da je kanal izklopljen (/mix/on 0).
              final on = vklop == 'on';
              out.add(KorakXr.nastavi(naslov, (ukaz == 'mute' ? !on : on) ? 1 : 0));
            }
          }
        case 'fader':
          final za = _za(b[2]);
          final db = _db(b[2]);
          if (za == null && db == null) continue;
          for (final t in _trakovi(b[1])) {
            out.add(
              za != null ? KorakXr.za(t.fejder, za, cas: cas) : KorakXr.nastavi(t.fejder, fejderIzDb(db!), cas: cas),
            );
          }
        case 'gain':
          final za = _za(b[2]);
          final db = _db(b[2]);
          if (za == null && (db == null || !db.isFinite)) continue;
          for (final t in _trakovi(b[1])) {
            final g = t.gain;
            if (g == null) continue;
            out.add(za != null ? KorakXr.za(g, za, cas: cas, gain: true) : KorakXr.nastavi(g, gainIzDb(db!), cas: cas));
          }
        case 'send' when b.length >= 4:
          // »aux1«–»aux6« ali »fx1«–»fx4« (pošiljanje na efekt = 7–10).
          final cilj = b[2].toLowerCase();
          final fx = cilj.startsWith('fx') ? int.tryParse(cilj.substring(2)) : null;
          final aux = fx != null ? (fx >= 1 && fx <= 4 ? fx + 6 : null) : int.tryParse(cilj.replaceAll('aux', ''));
          final za = _za(b[3]);
          final db = _db(b[3]);
          if (aux == null || aux < 1 || aux > 10 || (fx == null && aux > 6) || (za == null && db == null)) continue;
          for (final t in _trakovi(b[1]).where((t) => t.jeVir)) {
            final n = t.posiljanje(aux);
            out.add(za != null ? KorakXr.za(n, za, cas: cas) : KorakXr.nastavi(n, fejderIzDb(db!), cas: cas));
          }
        case 'dca':
          // DCA mize: »XR dca 1 -10«, »XR dca 1,2 +=3«, »XR dca 1 mute on«.
          final dca = [for (final d in b[1].split(',')) ?Trak.zId('dca${d.trim()}')];
          if (b[2].toLowerCase() == 'mute' && b.length >= 4) {
            for (final t in dca) {
              out.add(
                vklop == 'preklopi' || vklop == 'toggle'
                    ? KorakXr.preklopi(t.vklop)
                    : KorakXr.nastavi(t.vklop, vklop == 'on' ? 0 : 1),
              );
            }
            continue;
          }
          final za = _za(b[2]);
          final db = _db(b[2]);
          if (za == null && db == null) continue;
          for (final t in dca) {
            out.add(
              za != null ? KorakXr.za(t.fejder, za, cas: cas) : KorakXr.nastavi(t.fejder, fejderIzDb(db!), cas: cas),
            );
          }
        case 'idca':
          final za = _za(b[2]);
          final db = _db(b[2]);
          if (za == null && db == null) continue;
          final st = b[1].toLowerCase() == 'all'
              ? [for (var n = 1; n <= skupine.length; n++) n]
              : [?int.tryParse(b[1])].where((n) => n > 0);
          for (final n in st) {
            out.add(KorakXr.idca(n, (db ?? 0).isFinite ? db ?? 0 : -90, cas: cas, za: za));
          }
      }
    }
    return out;
  }

  // ---------- iDCA ----------

  /// Ali so vsi trakovi iDCA [st] utišani (mute).
  bool idcaUtisan(int st) {
    if (st < 1 || st > skupine.length) return false;
    final t = [for (final id in skupine[st - 1].trakovi) ?Trak.zId(id)];
    return t.isNotEmpty && t.every((x) => !vklopljen(x.vklop));
  }

  /// Mute na iDCA: utiša vse njegove trakove (če so vsi utišani, jih vse vklopi).
  void preklopiMuteIdca(int st) {
    if (st < 1 || st > skupine.length) return;
    final vklop = idcaUtisan(st) ? 1 : 0;
    for (final id in skupine[st - 1].trakovi) {
      final t = Trak.zId(id);
      if (t != null) nastavi(t.vklop, vklop);
    }
  }

  /// Navidezni položaji (dB) trakov v iDCA: trak ob robu (−∞ ali +10 dB) ohrani razmerje do drugih,
  /// ko gre iDCA nazaj (kot v Mixing Stationu).
  final Map<int, Map<String, double>> _idcaNavidezno = {};

  /// Nastavi dvig iDCA [st] (od 1) na [db]: vsi trakovi skupine se premaknejo za razliko od prejšnjega dviga.
  /// −90 dB pomeni čisto dol (−∞); ko gre iDCA nazaj gor, se trakovi vrnejo, kjer so bili.
  void nastaviIdca(int st, double db) {
    final nov = db.clamp(-90.0, 10.0);
    if (!neposredno) {
      idca[st] = nov;
      notifyListeners();
      _vodji({'akcija': 'idca', 'st': st, 'db': nov});
      return;
    }
    if (st < 1 || st > skupine.length) return;
    final prej = idca[st] ?? 0;
    final razlika = nov - prej;
    idca[st] = nov;
    if (razlika != 0) {
      final s = skupine[st - 1];
      final navidezno = _idcaNavidezno.putIfAbsent(st, () => {});
      for (final id in s.trakovi) {
        final t = Trak.zId(id);
        if (t == null) continue;
        final naslov = t.fejderZa(s.aux);
        final f = stanje[naslov];
        if (f is! num) continue;
        var v = navidezno[naslov];
        // Če je kdo trak medtem premaknil drugje, velja položaj na mizi.
        final bil = prej <= -90 ? 0.0 : (v == null ? null : fejderIzDb(v));
        if (v == null || bil == null || (bil - f).abs() > 0.003) {
          if (f <= 0) continue; // trak, ki je bil že prej čisto dol, ostane dol
          v = dbIzFejderja(f.toDouble());
        }
        v += razlika;
        navidezno[naslov] = v;
        // iDCA čisto dol: vsi trakovi na −∞ (navidezni položaj ostane za vrnitev).
        nastavi(naslov, nov <= -90 ? 0.0 : fejderIzDb(v));
      }
    }
    _zaObjavo['idca'] = _idcaJson;
    _objaviKasneje();
    notifyListeners();
  }

  Map<String, double> get _idcaJson => {for (final e in idca.entries) '${e.key}': e.value};

  // ---------- Intercom ----------

  /// Na napravi z mešalko: kdo ima vklopljen intercom in vrednosti, ki so bile pred vklopom.
  final Map<String, Map<String, Object>> _intercomi = {};

  /// Čas prehoda vsake vrednosti ob vklopu intercoma: izklop vrne z istim časom (0s = takoj).
  final Map<String, Map<String, int>> _casiIntercomov = {};

  /// Kdo ima vklopljen intercom (na vseh napravah, za rdeč okvir).
  List<String> govorijo = const [];

  /// Ime člana na tej napravi; nastavi main.
  String Function() mojeIme = () => '';

  /// Ukazi ali makro mojega intercoma (osebna nastavitev člana); nastavi main.
  String Function() intercomZapis = () => Nastavitve.aplikacija.intercomUkazi;

  static const kljucIntercoma = 'intercom';

  /// Razširi makre v ukaze XR; nastavi main.
  String Function(String) razsiriXr = (z) => z;

  String get _ime {
    final i = mojeIme().trim();
    return i.isEmpty ? 'Intercom' : i;
  }

  bool get mojIntercom => govorijo.contains(_ime);

  /// Vklopi ali izklopi moj intercom (nožno stikalo, tipka, gesta); [na] null = preklop.
  void intercom([bool? na]) {
    final on = na ?? !mojIntercom;
    if (na != null && na == mojIntercom) return;
    final z = razsiriXr(intercomZapis());
    if (neposredno) {
      _intercom(_ime, z, on);
    } else {
      vodji?.call({'akcija': 'intercom', 'ime': _ime, 'z': z, 'on': on});
    }
  }

  void _intercom(String ime, String zapis, bool on) {
    if (on) {
      if (_intercomi.containsKey(ime)) return;
      final koraki = razcleniXr(zapis);
      final manjka = [
        for (final k in koraki)
          if (k.idca == 0 && !stanje.containsKey(k.naslov)) k.naslov,
      ];
      if (manjka.isNotEmpty && neposredno) {
        // Zapomni si ga takoj (rdeč okvir, dvojni klik), vrednosti pa preberi, preden jih spremeniš.
        _intercomi[ime] = {};
        _posodobiGovorijo();
        Future.wait(manjka.toSet().map(_pocakajVrednost)).then((_) {
          if (!_intercomi.containsKey(ime)) return;
          _intercomi.remove(ime);
          _intercom(ime, zapis, true);
        }).ignore();
        return;
      }
      final prej = <String, Object>{};
      final casi = <String, int>{};
      for (final k in koraki) {
        final kljuc = k.idca > 0 ? 'idca${k.idca}' : k.naslov;
        if (k.idca > 0) {
          prej.putIfAbsent(kljuc, () => idca[k.idca] ?? 0.0);
        } else if (stanje[k.naslov] case final v?) {
          prej.putIfAbsent(kljuc, () => v);
        }
        casi.putIfAbsent(kljuc, () => k.cas ?? Nastavitve.aplikacija.mikserPrehod);
      }
      _intercomi[ime] = prej;
      _casiIntercomov[ime] = casi;
      koraki.forEach(_izvedi);
    } else {
      final prej = _intercomi.remove(ime);
      final casi = _casiIntercomov.remove(ime) ?? const {};
      if (prej == null) return;
      for (final e in prej.entries) {
        final cas = casi[e.key] ?? Nastavitve.aplikacija.mikserPrehod;
        final st = e.key.startsWith('idca') ? int.tryParse(e.key.substring(4)) : null;
        if (st != null) {
          _premakniIdca(st, (e.value as num).toDouble(), cas);
        } else if (e.value case final double v) {
          _premakni(e.key, v, cas);
        } else {
          nastavi(e.key, e.value);
        }
      }
    }
    _posodobiGovorijo();
  }

  void _posodobiGovorijo() {
    govorijo = List.unmodifiable(_intercomi.keys);
    _zaObjavo['intercom'] = govorijo;
    _objaviKasneje();
    notifyListeners();
  }

  /// ŠPILEJ!!: vsi intercomi se izklopijo in vrednosti se vrnejo.
  void izklopiIntercome() {
    for (final ime in _intercomi.keys.toList()) {
      _intercom(ime, '', false);
    }
  }

  // ---------- Špil ----------

  final Map<String, Object> _zaObjavo = {};
  Timer? _objava;

  void _objaviKasneje() {
    if (vsem == null) {
      _zaObjavo.clear();
      return;
    }
    _objava ??= Timer(const Duration(milliseconds: 60), () {
      _objava = null;
      if (_zaObjavo.isEmpty) return;
      final n = Map.of(_zaObjavo)
        ..remove('povezan')
        ..remove('idca')
        ..remove('intercom')
        ..remove('berem');
      vsem?.call({
        'vrsta': 'mikser',
        'n': n,
        'povezan': povezan,
        if (_zaObjavo.containsKey('idca')) 'idca': _idcaJson,
        if (_zaObjavo.containsKey('intercom')) 'intercom': govorijo,
        'berem': beremVseh > 0,
        'tehnikDo': tehnikDo,
      });
      _zaObjavo.clear();
    });
  }

  /// Vodja: celotno stanje (novemu sledilcu ali ob povezavi z mešalko).
  void _objaviVse() {
    vsem?.call({
      'vrsta': 'mikser',
      'vse': true,
      'n': stanje,
      'povezan': povezan,
      'neposredno': neposredno,
      'idca': _idcaJson,
      'intercom': govorijo,
      'berem': beremVseh > 0,
      'tehnikDo': tehnikDo,
      'skupine': [for (final s in Nastavitve.aplikacija.mikserSkupine) s.vJson()],
    });
  }

  void objavi() => _objaviVse();

  /// Sledilec: stanje od vodje.
  void prevzemi(Map<String, dynamic> j) {
    if (neposredno) return;
    if (j['m'] case final Map m) {
      // Samo merilniki: brez osveževanja celega okna.
      if (_meriTu) meritve.value = {for (final e in m.entries) e.key.toString(): ((e.value as num) / 100).toDouble()};
      return;
    }
    if (j['vse'] == true) {
      stanje.clear();
      odVodje = j['neposredno'] == true || (j['n'] as Map?)?.isNotEmpty == true;
      _skupineOdVodje = [
        for (final s in (j['skupine'] as List?) ?? const [])
          if (s is Map) Idca.izJson(s.cast<String, dynamic>()),
      ];
    } else {
      odVodje = true;
    }
    if (j['n'] case final Map n) {
      for (final e in n.entries) {
        if (e.value case final Object v) stanje[e.key.toString()] = v;
      }
    }
    if (j['povezan'] is bool) povezan = j['povezan'] as bool;
    if (j['berem'] is bool) _beremPriVodji = j['berem'] as bool;
    if (j['tehnikDo'] case final num t) _tehnikDoOdVodje = t.toInt();
    if (j['intercom'] case final List g) govorijo = List.unmodifiable(g.map((e) => e.toString()));
    if (j['idca'] case final Map m) {
      idca
        ..clear()
        ..addAll({for (final e in m.entries) ?int.tryParse(e.key.toString()): (e.value as num).toDouble()});
    }
    notifyListeners();
  }

  /// Vodja: ukaz sledilca.
  void odSledilca(Map<String, dynamic> u) {
    // Tonski tehnik brez dovoljenja administratorja mize ne spreminja.
    if (u['tehnik'] == true && !tehnikSme && u['akcija'] != 'meri') return;
    switch (u['akcija']) {
      case 'tehnik' when u['tehnik'] != true:
        final ms = (u['do'] as num?)?.toInt() ?? 0;
        if (vsem != null || neposredno) {
          Nastavitve.aplikacija.nastaviMikserTehnikDo(ms);
          _objaviVse();
          notifyListeners();
        } else {
          vsem?.call({'vrsta': 'mikserUkaz', ...u});
        }
      case 'meri':
        _meriDrugiDo = DateTime.now().add(const Duration(seconds: 9));
        if (neposredno) {
          _narociMeritve();
        } else {
          vsem?.call({'vrsta': 'mikserUkaz', ...u});
        }
      case 'nastavi' when u['n'] is Map:
        for (final e in (u['n'] as Map).entries) {
          if (e.value case final Object v) {
            if (neposredno) {
              nastavi(e.key.toString(), v);
            } else {
              // Vodja ni povezan z mešalko: naprej na napravo »Mešalka iz te naprave«, če je.
              vsem?.call({
                'vrsta': 'mikserUkaz',
                'akcija': 'nastavi',
                'n': {e.key.toString(): v},
              });
            }
          }
        }
      case 'zapis':
        if (neposredno) {
          izvediZapis(u['z']?.toString() ?? '');
        } else {
          vsem?.call({'vrsta': 'mikserUkaz', ...u});
        }
      case 'intercom':
        if (neposredno) {
          _intercom(u['ime']?.toString() ?? 'Intercom', u['z']?.toString() ?? '', u['on'] == true);
        } else {
          vsem?.call({'vrsta': 'mikserUkaz', ...u});
        }
      case 'idca':
        final st = (u['st'] as num?)?.toInt() ?? 0;
        final db = (u['db'] as num?)?.toDouble() ?? 0;
        if (neposredno) {
          nastaviIdca(st, db);
        } else {
          vsem?.call({'vrsta': 'mikserUkaz', ...u});
        }
    }
  }

  /// Sledilec z »Mešalka iz te naprave«: ukaz, ki ga je vodja posredoval.
  void ukazOdVodje(Map<String, dynamic> u) {
    if (neposredno) odSledilca(u);
  }

  /// Konec špila (ali sledenja): stanje od vodje ne velja več.
  void pozabi() {
    vsem = null;
    vodji = null;
    _objava?.cancel();
    _objava = null;
    _zaObjavo.clear();
    if (!neposredno) {
      odVodje = false;
      povezan = false;
      stanje.clear();
      idca.clear();
      _idcaNavidezno.clear();
      govorijo = const [];
      _skupineOdVodje = const [];
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _objava?.cancel();
    _meriUtrip?.cancel();
    for (final t in _potrditve.values) {
      t.cancel();
    }
    odklopi().ignore();
    super.dispose();
  }
}

/// Barve trakov kot na mešalki X Air (0 = brez, 1–7 barve, 8–15 iste barve obrnjeno).
const barveTrakov = <int>[
  0xFF616161, 0xFFE53935, 0xFF43A047, 0xFFFDD835, 0xFF1E88E5, 0xFFD81B60, 0xFF00ACC1, 0xFFEEEEEE, //
];

int barvaTraku(int i) => barveTrakov[i % 8];
