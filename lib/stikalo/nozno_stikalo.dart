import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dogodki gumba nožnega stikala, vsak ima lahko svoje ukaze.
enum DogodekGumba {
  pritisk('Ob pritisku (takoj)'),
  klik('Kratek pritisk (ob spustu)'),
  klik2('Vsak drugi kratek pritisk (preklop)'),
  dolg('Dolg pritisk (ko držiš)'),
  dolgSpust('Spust po dolgem pritisku'),
  spust('Vsak spust'),
  dvojni('Dvojni pritisk'),
  ponavljaj('Ponavljaj med držanjem');

  const DogodekGumba(this.oznaka);
  final String oznaka;
}

/// Funkcija gumba (ali para gumbov) v meniju: ime, barva in ukazi po dogodkih.
///
/// Ukazi so zapisani kot v makrih (ime ukaza, makra, »XR …«, »LUCI …«, ločeni s ;), poleg tega
/// »STIKALO meni IME«, »STIKALO domov«, »STIKALO nazaj« in »DEJANJE IME« (npr. naslednja pesem).
@immutable
class FunkcijaGumba {
  const FunkcijaGumba({this.ime = '', this.imeDolg = '', this.barva = 0, this.akcije = const {}});

  factory FunkcijaGumba.izJson(Map<String, dynamic> j) => FunkcijaGumba(
    ime: j['n']?.toString() ?? '',
    imeDolg: j['d']?.toString() ?? '',
    barva: (j['b'] as num?)?.toInt() ?? 0,
    akcije: {
      for (final e in ((j['a'] as Map?) ?? const {}).entries)
        if (DogodekGumba.values.where((d) => d.name == e.key).firstOrNull case final d?)
          if (e.value.toString().trim().isNotEmpty) d: e.value.toString(),
    },
  );

  final String ime;

  /// Kratek opis dolgega pritiska (manjša vrstica na pogledu).
  final String imeDolg;

  /// Barva polja (ARGB), 0 = privzeta.
  final int barva;
  final Map<DogodekGumba, String> akcije;

  bool get prazna => akcije.isEmpty;
  bool get preklop => akcije.containsKey(DogodekGumba.klik2);

  Map<String, dynamic> vJson() => {
    'n': ime,
    if (imeDolg.isNotEmpty) 'd': imeDolg,
    if (barva != 0) 'b': barva,
    'a': {for (final e in akcije.entries) e.key.name: e.value},
  };

  FunkcijaGumba kopija({String? ime, String? imeDolg, int? barva, Map<DogodekGumba, String>? akcije}) => FunkcijaGumba(
    ime: ime ?? this.ime,
    imeDolg: imeDolg ?? this.imeDolg,
    barva: barva ?? this.barva,
    akcije: akcije ?? this.akcije,
  );
}

/// Meni (stran) stikala: funkcije po mestih ('0' je prvi gumb, '0+1' par prvega in drugega).
@immutable
class MeniStikala {
  const MeniStikala({required this.id, required this.ime, this.gumbi = const {}});

  factory MeniStikala.izJson(Map<String, dynamic> j) => MeniStikala(
    id: j['id']?.toString() ?? '',
    ime: j['n']?.toString() ?? '',
    gumbi: {
      for (final e in ((j['g'] as Map?) ?? const {}).entries)
        if (e.value is Map) e.key.toString(): FunkcijaGumba.izJson((e.value as Map).cast<String, dynamic>()),
    },
  );

  final String id;
  final String ime;
  final Map<String, FunkcijaGumba> gumbi;

  Map<String, dynamic> vJson() => {
    'id': id,
    'n': ime,
    'g': {for (final e in gumbi.entries) e.key: e.value.vJson()},
  };

  MeniStikala kopija({String? ime, Map<String, FunkcijaGumba>? gumbi}) =>
      MeniStikala(id: id, ime: ime ?? this.ime, gumbi: gumbi ?? this.gumbi);
}

/// MIDI, ki ga pošlje fizični gumb ob pritisku in spustu (šestnajstiško, npr. "B0 14 7F").
@immutable
class SignalGumba {
  const SignalGumba({this.dol = '', this.gor = ''});

  factory SignalGumba.izJson(Map<String, dynamic> j) =>
      SignalGumba(dol: j['d']?.toString() ?? '', gor: j['g']?.toString() ?? '');

  final String dol;
  final String gor;

  Map<String, dynamic> vJson() => {'d': dol, 'g': gor};
}

/// Profil nožnega stikala: MIDI naprava, postavitev gumbov, pari, časi in meniji.
@immutable
class ProfilStikala {
  const ProfilStikala({
    required this.id,
    required this.ime,
    this.naprava = '',
    this.vrst = 1,
    this.stolpcev = 4,
    this.pari = const [],
    this.dolgMs = 500,
    this.dvojniMs = 300,
    this.ponoviMs = 250,
    this.signali = const [],
    this.meniji = const [],
    this.domov = '',
    this.varovalka = '',
    this.samodejnoDomov = false,
    this.domovSek = 10,
  });

  factory ProfilStikala.izJson(Map<String, dynamic> j) => ProfilStikala(
    id: j['id']?.toString() ?? '',
    ime: j['n']?.toString() ?? '',
    naprava: j['naprava']?.toString() ?? '',
    vrst: ((j['vrst'] as num?)?.toInt() ?? 1).clamp(1, 3),
    stolpcev: ((j['stolpcev'] as num?)?.toInt() ?? 4).clamp(1, 8),
    pari: [for (final p in (j['pari'] as List?) ?? const []) p.toString()],
    dolgMs: ((j['dolg'] as num?)?.toInt() ?? 500).clamp(150, 3000),
    dvojniMs: ((j['dvojni'] as num?)?.toInt() ?? 300).clamp(120, 1000),
    ponoviMs: ((j['ponovi'] as num?)?.toInt() ?? 250).clamp(50, 2000),
    signali: [
      for (final s in (j['signali'] as List?) ?? const [])
        if (s is Map) SignalGumba.izJson(s.cast<String, dynamic>()) else const SignalGumba(),
    ],
    meniji: [
      for (final m in (j['meniji'] as List?) ?? const [])
        if (m is Map) MeniStikala.izJson(m.cast<String, dynamic>()),
    ],
    domov: j['domov']?.toString() ?? '',
    varovalka: j['varovalka']?.toString() ?? '',
    samodejnoDomov: j['samodejno'] == true,
    domovSek: ((j['domovSek'] as num?)?.toInt() ?? 10).clamp(2, 120),
  );

  final String id;
  final String ime;

  /// Ime MIDI naprave (del imena je dovolj); prazno = katerakoli.
  final String naprava;
  final int vrst;
  final int stolpcev;

  /// Sosednja para, npr. '0+1' (gumba 1 in 2).
  final List<String> pari;
  final int dolgMs;
  final int dvojniMs;
  final int ponoviMs;

  /// Naučeni signali po gumbih (vrstica za vrstico).
  final List<SignalGumba> signali;
  final List<MeniStikala> meniji;

  /// ID domačega menija (prazno: prvi).
  final String domov;

  /// Mesto (npr. '2+3'), katerega dolg pritisk v vsakem meniju vrne domov.
  final String varovalka;
  final bool samodejnoDomov;
  final int domovSek;

  int get gumbov => vrst * stolpcev;

  MeniStikala? meni(String id) => meniji.where((m) => m.id == id).firstOrNull;
  MeniStikala? get domaci => meni(domov) ?? meniji.firstOrNull;

  SignalGumba signal(int i) => i < signali.length ? signali[i] : const SignalGumba();

  /// Ali gumb [i] sodeluje v paru (mesta para).
  Iterable<String> pariZ(int i) => pari.where((p) => p.split('+').contains('$i'));

  Map<String, dynamic> vJson() => {
    'id': id,
    'n': ime,
    'naprava': naprava,
    'vrst': vrst,
    'stolpcev': stolpcev,
    'pari': pari,
    'dolg': dolgMs,
    'dvojni': dvojniMs,
    'ponovi': ponoviMs,
    'signali': [for (final s in signali) s.vJson()],
    'meniji': [for (final m in meniji) m.vJson()],
    'domov': domov,
    'varovalka': varovalka,
    'samodejno': samodejnoDomov,
    'domovSek': domovSek,
  };

  ProfilStikala kopija({
    String? ime,
    String? naprava,
    int? vrst,
    int? stolpcev,
    List<String>? pari,
    int? dolgMs,
    int? dvojniMs,
    int? ponoviMs,
    List<SignalGumba>? signali,
    List<MeniStikala>? meniji,
    String? domov,
    String? varovalka,
    bool? samodejnoDomov,
    int? domovSek,
  }) => ProfilStikala(
    id: id,
    ime: ime ?? this.ime,
    naprava: naprava ?? this.naprava,
    vrst: vrst ?? this.vrst,
    stolpcev: stolpcev ?? this.stolpcev,
    pari: pari ?? this.pari,
    dolgMs: dolgMs ?? this.dolgMs,
    dvojniMs: dvojniMs ?? this.dvojniMs,
    ponoviMs: ponoviMs ?? this.ponoviMs,
    signali: signali ?? this.signali,
    meniji: meniji ?? this.meniji,
    domov: domov ?? this.domov,
    varovalka: varovalka ?? this.varovalka,
    samodejnoDomov: samodejnoDomov ?? this.samodejnoDomov,
    domovSek: domovSek ?? this.domovSek,
  );

  /// Profil za M-VAVE Chocolate (4 gumbi, pari 1+2, 2+3, 3+4); signale se nauči v nastavitvah.
  static ProfilStikala chocolate() {
    FunkcijaGumba f(String ime, Map<DogodekGumba, String> a, {String dolg = '', int barva = 0}) =>
        FunkcijaGumba(ime: ime, imeDolg: dolg, barva: barva, akcije: a);
    const k = DogodekGumba.klik, k2 = DogodekGumba.klik2, d = DogodekGumba.dolg, ds = DogodekGumba.dolgSpust;
    const p = DogodekGumba.pritisk, s = DogodekGumba.spust;
    const domov = FunkcijaGumba(ime: 'Domov', barva: 0xFF607D8B, akcije: {k: 'STIKALO domov'});
    return ProfilStikala(
      id: 'chocolate',
      ime: 'MIDI Chocolate',
      naprava: 'Chocolate',
      pari: const ['0+1', '1+2', '2+3'],
      signali: const [SignalGumba(), SignalGumba(), SignalGumba(), SignalGumba()],
      domov: 'domov',
      varovalka: '2+3',
      meniji: [
        MeniStikala(
          id: 'domov',
          ime: 'Domov',
          gumbi: {
            '0': f('Gobo L z glavo', {k: 'LUCI obraz L preklop'}, barva: 0xFF7E57C2),
            '1': f('Intercom', {p: 'DEJANJE intercomVklop', s: 'DEJANJE intercomIzklop'}, barva: 0xFFEF6C00),
            '2': f(
              'Strobo',
              {k: 'Luči Strobo vse ON', k2: 'Luči Strobo vse OFF', d: 'Luči Strobo vse ON', ds: 'Luči Strobo vse OFF'},
              dolg: 'drži strobo',
              barva: 0xFFE0E0E0,
            ),
            '3': f(
              'Naslednja luč',
              {k: 'Luči Ples naprej', ds: 'DEJANJE naslednja; Luči Med komadi naprej'},
              dolg: 'naslednja pesem',
              barva: 0xFF43A047,
            ),
            '0+1': f('Luči ›', {k: 'STIKALO meni luci'}, barva: 0xFFFDD835),
            '1+2': f('Mešalka ›', {k: 'STIKALO meni miza'}, barva: 0xFFE53935),
            '2+3': f('Pesem ›', {k: 'STIKALO meni pesem'}, dolg: 'domov', barva: 0xFF1E88E5),
          },
        ),
        MeniStikala(
          id: 'luci',
          ime: 'Luči',
          gumbi: {
            '0': f('Ples ›', {k: 'Luči Ples naprej'}),
            '1': f('Počasni ›', {k: 'Luči Počasni naprej'}),
            '2': f('Obraz vse', {k: 'LUCI obraz vse preklop'}, barva: 0xFF7E57C2),
            '3': f('Tema', {k: 'Luči TEMA ON', k2: 'Luči TEMA OFF'}, barva: 0xFF37474F),
            '0+1': f('Megla (drži)', {p: 'Luči Megla ON', s: 'Luči Megla OFF'}),
            '1+2': f('Na nas', {k: 'Luči na nas ON', k2: 'Luči na nas OFF'}),
            '2+3': domov,
          },
        ),
        MeniStikala(
          id: 'miza',
          ime: 'Mešalka',
          gumbi: {
            '0': f('Glasba ▶/❚❚', {k: 'DEJANJE glasbaPreklopi'}),
            '1': f('Reset DCA vokalov', {k: 'RESET DCA VOKALOV'}),
            '2': f('iDCA 1 +2', {k: 'XR idca 1 +=2', DogodekGumba.ponavljaj: 'XR idca 1 +=1'}),
            '3': f('iDCA 1 −2', {k: 'XR idca 1 -=2', DogodekGumba.ponavljaj: 'XR idca 1 -=1'}),
            '2+3': domov,
          },
        ),
        MeniStikala(
          id: 'pesem',
          ime: 'Pesem',
          gumbi: {
            '0': f('Prejšnja pesem', {k: 'DEJANJE prejsnja'}),
            '1': f('Gor', {k: 'DEJANJE gor', DogodekGumba.ponavljaj: 'DEJANJE gor'}),
            '2': f('Dol', {k: 'DEJANJE dol', DogodekGumba.ponavljaj: 'DEJANJE dol'}),
            '3': f('Naslednja pesem', {k: 'DEJANJE naslednja'}),
            '2+3': domov,
          },
        ),
      ],
    );
  }
}

/// Bajti MIDI sporočila kot šestnajstiški zapis (PC in aftertouch kanala imata 2 bajta).
String zapisSignala(List<int> b) {
  if (b.isEmpty) return '';
  final dolzina = (b[0] & 0xF0) == 0xC0 || (b[0] & 0xF0) == 0xD0 ? 2 : 3;
  return b.take(dolzina).map((x) => x.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');
}

class _Stanje {
  bool dol = false;
  DateTime cas = DateTime(0);

  /// Mesto, ki ga ta gumb trenutno drži ('0' ali par '0+1'); null, dokler čaka na soseda.
  String? mesto;
  Timer? cakaj;
}

class _Drzanje {
  Timer? dolg;
  Timer? ponovi;
  bool dolgSprozen = false;
}

/// Nožna stikala s profili: prepozna gumbe, dolg in dvojni pritisk, pare ter menije in izvede ukaze.
class NoznaStikala extends ChangeNotifier {
  NoznaStikala({this.shrani = true});

  static NoznaStikala aplikacija = NoznaStikala();

  /// V testih brez shranjevanja.
  final bool shrani;

  static const kljuc = 'nozna_stikala';

  List<ProfilStikala> profili = [];

  /// Pogled stikala je pripet (se ne skrije sam).
  bool pripet = false;

  /// Profil, s katerega je prišel zadnji pritisk (pogled ga kaže).
  String? _aktivni;
  ProfilStikala? get aktivni => profili.where((p) => p.id == _aktivni).firstOrNull ?? profili.firstOrNull;

  /// Trenutni meni po profilih.
  final _meni = <String, String>{};
  final _nazaj = <String, List<String>>{};

  MeniStikala? meniZa(ProfilStikala p) => p.meni(_meni[p.id] ?? '') ?? p.domaci;

  /// Pogled stikala je viden.
  final prikazan = ValueNotifier(false);

  /// Mesto, ki je pravkar pritisnjeno (za kratek sij na pogledu).
  final sveti = ValueNotifier<String?>(null);

  /// Kdaj se meni sam vrne domov (null: ne).
  DateTime? doDomov;

  /// Učenje: profil in gumb, za katerega se zapomni naslednji signal (dol, nato gor).
  (String, int)? ucim;
  String? _naucenDol;
  Timer? _ucenjeKonec;

  /// Izvede ukaze (makri, MIDI, XR, LUCI …) in dejanja (DEJANJE …); nastavi main.
  void Function(String zapis)? izvedi;

  /// Shrani nastavitve tudi v bazo (pri članu); nastavi main.
  void Function(String json)? obShrani;

  final _stanja = <int, _Stanje>{};
  final _drzanja = <String, _Drzanje>{};
  final _preklopi = <String, bool>{};
  final _dvojni = <String, Timer>{};
  Timer? _skrij;
  Timer? _domovUra;

  // ---------- nastavitve ----------

  Future<void> nalozi() async {
    if (!shrani) return;
    final p = await SharedPreferences.getInstance();
    izJson(p.getString(kljuc));
    pripet = p.getBool('${kljuc}_pripet') ?? false;
    if (pripet && profili.isNotEmpty) prikazan.value = true;
    notifyListeners();
  }

  void izJson(String? s) {
    if (s == null || s.isEmpty) return;
    try {
      final j = jsonDecode(s);
      profili = [
        for (final p in (j is Map ? j['profili'] as List? : j as List?) ?? const [])
          if (p is Map) ProfilStikala.izJson(p.cast<String, dynamic>()),
      ];
    } catch (_) {}
  }

  String vJson() => jsonEncode({
    'profili': [for (final p in profili) p.vJson()],
  });

  /// Nastavitve iz baze (član); prednost ima novejša sprememba na tej napravi, zato le, če se razlikuje.
  void prevzemi(String json) {
    if (json.isEmpty || json == vJson()) return;
    izJson(json);
    _shraniLokalno();
    notifyListeners();
  }

  Future<void> _shraniLokalno() async {
    if (!shrani) return;
    (await SharedPreferences.getInstance()).setString(kljuc, vJson());
  }

  Future<void> nastaviProfil(ProfilStikala p) async {
    final i = profili.indexWhere((x) => x.id == p.id);
    profili = [...profili];
    if (i < 0) {
      profili.add(p);
    } else {
      profili[i] = p;
    }
    notifyListeners();
    await _shraniLokalno();
    obShrani?.call(vJson());
  }

  Future<void> odstraniProfil(String id) async {
    profili = profili.where((p) => p.id != id).toList();
    notifyListeners();
    await _shraniLokalno();
    obShrani?.call(vJson());
  }

  Future<void> nastaviPripet(bool v) async {
    pripet = v;
    if (v) {
      _skrij?.cancel();
      prikazan.value = true;
    } else {
      dotik();
    }
    notifyListeners();
    if (shrani) (await SharedPreferences.getInstance()).setBool('${kljuc}_pripet', v);
  }

  // ---------- pogled ----------

  /// Ikona zgoraj: pokaže ali skrije pogled.
  void preklopiPogled() {
    if (prikazan.value) {
      _skrij?.cancel();
      prikazan.value = false;
    } else {
      prikazan.value = true;
      dotik();
    }
  }

  /// Dotik pogleda ali pritisk gumba: skrije se šele po 5 s brez dotika (če ni pripet).
  void dotik() {
    _skrij?.cancel();
    if (pripet) return;
    _skrij = Timer(const Duration(seconds: 5), () => prikazan.value = false);
  }

  // ---------- meniji ----------

  void pojdiNa(ProfilStikala p, String id) {
    final zdaj = _meni[p.id] ?? p.domaci?.id ?? '';
    if (zdaj == id || p.meni(id) == null) return;
    (_nazaj[p.id] ??= []).add(zdaj);
    _meni[p.id] = id;
    _preklopi.clear();
    _casDomov(p);
    notifyListeners();
  }

  void domov(ProfilStikala p) {
    _meni.remove(p.id);
    _nazaj.remove(p.id);
    _casDomov(p);
    notifyListeners();
  }

  void nazaj(ProfilStikala p) {
    final s = _nazaj[p.id];
    if (s == null || s.isEmpty) return domov(p);
    _meni[p.id] = s.removeLast();
    _casDomov(p);
    notifyListeners();
  }

  void _casDomov(ProfilStikala p) {
    _domovUra?.cancel();
    doDomov = null;
    final m = meniZa(p);
    if (!p.samodejnoDomov || m == null || m.id == p.domaci?.id) return;
    final cas = Duration(seconds: p.domovSek);
    doDomov = DateTime.now().add(cas);
    _domovUra = Timer(cas, () => domov(p));
  }

  // ---------- sprejem ----------

  /// Profil za napravo (del imena ali prazno = katerakoli).
  ProfilStikala? profilZa(String naprava) {
    final n = naprava.toLowerCase();
    return profili.where((p) => p.naprava.isNotEmpty && n.contains(p.naprava.toLowerCase())).firstOrNull ??
        profili.where((p) => p.naprava.isEmpty).firstOrNull;
  }

  /// Začne ali prekliče učenje gumba [gumb] profila [profil].
  void uci(String? profil, [int gumb = 0]) {
    ucim = profil == null ? null : (profil, gumb);
    _naucenDol = null;
    _ucenjeKonec?.cancel();
    notifyListeners();
  }

  /// Prejet MIDI; vrne true, če ga je obdelalo stikalo.
  bool prejmi(List<int> bajti, String naprava) {
    final z = zapisSignala(bajti);
    if (z.isEmpty) return false;
    if (ucim case (final id, final gumb)) return _nauci(id, gumb, z);
    final p = profilZa(naprava);
    if (p == null) return false;
    for (var i = 0; i < p.gumbov; i++) {
      final s = p.signal(i);
      if (s.dol.isNotEmpty && s.dol == z) {
        _aktivni = p.id;
        _dol(p, i);
        // Stikalo, ki pošlje le ob pritisku: takoj tudi spust.
        if (s.gor.isEmpty) _gor(p, i);
        return true;
      }
      if (s.gor.isNotEmpty && s.gor == z) {
        _aktivni = p.id;
        _gor(p, i);
        return true;
      }
    }
    return false;
  }

  bool _nauci(String id, int gumb, String z) {
    final p = profili.where((x) => x.id == id).firstOrNull;
    if (p == null) return false;
    final signali = [for (var i = 0; i < p.gumbov; i++) p.signal(i)];
    if (_naucenDol == null) {
      _naucenDol = z;
      signali[gumb] = SignalGumba(dol: z);
      // Stikalo brez sporočila ob spustu: po 1,5 s je učenje končano.
      _ucenjeKonec = Timer(const Duration(milliseconds: 1500), () => uci(null));
    } else if (z != _naucenDol) {
      signali[gumb] = SignalGumba(dol: _naucenDol!, gor: z);
      _ucenjeKonec?.cancel();
      ucim = null;
      _naucenDol = null;
    } else {
      return true;
    }
    nastaviProfil(p.kopija(signali: signali));
    return true;
  }

  FunkcijaGumba? _funkcija(ProfilStikala p, String mesto) {
    final f = meniZa(p)?.gumbi[mesto];
    if (mesto != p.varovalka) return f;
    // Varovalka: dolg pritisk vrne domov v vsakem meniju.
    final a = {...?f?.akcije};
    a[DogodekGumba.dolg] = ['STIKALO domov', ?a[DogodekGumba.dolg]].join('; ');
    return (f ?? const FunkcijaGumba(ime: 'Domov')).kopija(akcije: a);
  }

  bool _imaPar(ProfilStikala p, String par) =>
      p.pari.contains(par) && (par == p.varovalka || (meniZa(p)?.gumbi[par]?.prazna == false));

  void _dol(ProfilStikala p, int i) {
    prikazan.value = true;
    dotik();
    if (p.samodejnoDomov) _casDomov(p);
    final st = _stanja[i] ??= _Stanje();
    st
      ..dol = true
      ..cas = DateTime.now()
      ..mesto = null;
    // Sosed, ki je pravkar pritisnjen in še čaka: par.
    for (final par in p.pariZ(i)) {
      if (!_imaPar(p, par)) continue;
      final j = int.parse(par.split('+').firstWhere((x) => x != '$i'));
      final sj = _stanja[j];
      if (sj != null && sj.dol && sj.mesto == null && sj.cakaj != null) {
        sj.cakaj?.cancel();
        sj
          ..cakaj = null
          ..mesto = par;
        st.mesto = par;
        _zacni(p, par);
        return;
      }
    }
    if (p.pariZ(i).any((par) => _imaPar(p, par))) {
      // Počaka ~60 ms, ali pride še sosed (par).
      st.cakaj = Timer(const Duration(milliseconds: 60), () {
        st.cakaj = null;
        if (!st.dol || st.mesto != null) return;
        st.mesto = '$i';
        _zacni(p, '$i');
      });
      return;
    }
    st.mesto = '$i';
    _zacni(p, '$i');
  }

  void _gor(ProfilStikala p, int i) {
    final st = _stanja[i];
    if (st == null || !st.dol) return;
    st.dol = false;
    if (st.cakaj != null) {
      // Spust pred koncem čakanja na soseda: kratek pritisk enega gumba.
      st.cakaj!.cancel();
      st.cakaj = null;
      st.mesto = '$i';
      _zacni(p, '$i');
    }
    final mesto = st.mesto;
    st.mesto = null;
    if (mesto == null) return;
    if (mesto.contains('+')) {
      // Par se konča ob spustu prvega gumba; drugi spust se ne šteje.
      for (final x in mesto.split('+')) {
        final s = _stanja[int.parse(x)];
        if (s != null && s.mesto == mesto) s.mesto = '';
      }
      _koncaj(p, mesto);
      return;
    }
    if (mesto.isEmpty) return;
    _koncaj(p, mesto);
  }

  void _zacni(ProfilStikala p, String mesto) {
    sveti.value = mesto;
    Timer(const Duration(milliseconds: 250), () {
      if (sveti.value == mesto) sveti.value = null;
    });
    final f = _funkcija(p, mesto);
    _sprozi(p, mesto, f, DogodekGumba.pritisk);
    final d = _drzanja[mesto] = _Drzanje();
    if (f == null) return;
    if (f.akcije.containsKey(DogodekGumba.dolg) ||
        f.akcije.containsKey(DogodekGumba.dolgSpust) ||
        f.akcije.containsKey(DogodekGumba.ponavljaj)) {
      d.dolg = Timer(Duration(milliseconds: p.dolgMs), () {
        d.dolgSprozen = true;
        _sprozi(p, mesto, f, DogodekGumba.dolg);
        if (f.akcije.containsKey(DogodekGumba.ponavljaj)) {
          d.ponovi = Timer.periodic(
            Duration(milliseconds: p.ponoviMs),
            (_) => _sprozi(p, mesto, f, DogodekGumba.ponavljaj),
          );
        }
      });
    }
  }

  void _koncaj(ProfilStikala p, String mesto) {
    final d = _drzanja.remove(mesto);
    d?.dolg?.cancel();
    d?.ponovi?.cancel();
    final f = _funkcija(p, mesto);
    _sprozi(p, mesto, f, DogodekGumba.spust);
    if (f == null) return;
    if (d?.dolgSprozen ?? false) {
      _sprozi(p, mesto, f, DogodekGumba.dolgSpust);
      // Po držanju (npr. strobo med držanjem) je preklop spet izklopljen.
      if (f.preklop && f.akcije.containsKey(DogodekGumba.dolgSpust)) _preklopi.remove(_kljucPreklopa(p, mesto));
      return;
    }
    if (f.akcije.containsKey(DogodekGumba.dvojni)) {
      final t = _dvojni.remove(mesto);
      if (t != null) {
        t.cancel();
        _sprozi(p, mesto, f, DogodekGumba.dvojni);
        return;
      }
      _dvojni[mesto] = Timer(Duration(milliseconds: p.dvojniMs), () {
        _dvojni.remove(mesto);
        _klik(p, mesto, f);
      });
      return;
    }
    _klik(p, mesto, f);
  }

  String _kljucPreklopa(ProfilStikala p, String mesto) => '${p.id}/${meniZa(p)?.id}/$mesto';

  /// Ali je preklop na mestu vklopljen (pogled ga obarva).
  bool vklopljeno(ProfilStikala p, String mesto) => _preklopi[_kljucPreklopa(p, mesto)] ?? false;

  void _klik(ProfilStikala p, String mesto, FunkcijaGumba f) {
    if (f.preklop) {
      final k = _kljucPreklopa(p, mesto);
      final vklopljen = _preklopi[k] ?? false;
      _preklopi[k] = !vklopljen;
      _sprozi(p, mesto, f, vklopljen ? DogodekGumba.klik2 : DogodekGumba.klik);
      notifyListeners();
      return;
    }
    _sprozi(p, mesto, f, DogodekGumba.klik);
  }

  void _sprozi(ProfilStikala p, String mesto, FunkcijaGumba? f, DogodekGumba d) {
    final a = f?.akcije[d];
    if (a == null || a.trim().isEmpty) return;
    final ostalo = <String>[];
    for (final del in a.split(';')) {
      final t = del.trim();
      final b = t.split(RegExp(r'\s+'));
      if (b.first.toUpperCase() == 'STIKALO' && b.length >= 2) {
        switch (b[1].toLowerCase()) {
          case 'domov':
            domov(p);
          case 'nazaj':
            nazaj(p);
          case 'meni' when b.length >= 3:
            final ime = b.skip(2).join(' ').toLowerCase();
            final m = p.meniji.where((m) => m.id.toLowerCase() == ime || m.ime.toLowerCase() == ime).firstOrNull;
            if (m != null) pojdiNa(p, m.id);
        }
      } else if (t.isNotEmpty) {
        ostalo.add(t);
      }
    }
    if (ostalo.isNotEmpty) izvedi?.call(ostalo.join('; '));
  }

  /// Dotik polja na zaslonu: kot kratek pritisk gumba (preizkus brez stikala).
  void dotikPolja(ProfilStikala p, String mesto) {
    _aktivni = p.id;
    dotik();
    final f = _funkcija(p, mesto);
    if (f == null) return;
    sveti.value = mesto;
    Timer(const Duration(milliseconds: 250), () {
      if (sveti.value == mesto) sveti.value = null;
    });
    _sprozi(p, mesto, f, DogodekGumba.pritisk);
    _sprozi(p, mesto, f, DogodekGumba.spust);
    _klik(p, mesto, f);
  }

  /// Dolg pritisk polja na zaslonu: kot dolg pritisk gumba.
  void dolgDotikPolja(ProfilStikala p, String mesto) {
    _aktivni = p.id;
    dotik();
    final f = _funkcija(p, mesto);
    _sprozi(p, mesto, f, DogodekGumba.dolg);
    _sprozi(p, mesto, f, DogodekGumba.dolgSpust);
  }
}
