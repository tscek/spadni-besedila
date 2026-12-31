import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../nastavitve.dart';
import 'datoteke.dart';

/// Kaj naredi playlista, ko pesem odigra.
enum NacinPlayliste {
  ponavljaj('Ponavljaj v nedogled'),
  enkrat('Do konca, nato tišina'),
  enaPesem('Ena pesem, nato tišina');

  const NacinPlayliste(this.ime);
  final String ime;
}

/// Playlista: mape z glasbo na računalniku in način predvajanja.
class Playlista {
  const Playlista({
    required this.id,
    required this.ime,
    this.mape = const [],
    this.shuffle = true,
    this.nacin = NacinPlayliste.ponavljaj,
    this.crossfade,
  });

  factory Playlista.izJson(Map<String, dynamic> j) => Playlista(
    id: j['id']?.toString() ?? '',
    ime: j['ime']?.toString() ?? '',
    mape: [for (final m in (j['mape'] as List?) ?? const []) m.toString()],
    shuffle: j['shuffle'] != false,
    nacin: NacinPlayliste.values.where((n) => n.name == j['nacin']).firstOrNull ?? NacinPlayliste.ponavljaj,
    crossfade: (j['xf'] as num?)?.toInt(),
  );

  final String id;
  final String ime;
  final List<String> mape;
  final bool shuffle;
  final NacinPlayliste nacin;

  /// Crossfade v sekundah (null = privzeti iz nastavitev).
  final int? crossfade;

  Map<String, dynamic> vJson() => {
    'id': id,
    'ime': ime,
    'mape': mape,
    'shuffle': shuffle,
    'nacin': nacin.name,
    'xf': ?crossfade,
  };

  Playlista kopija({
    String? ime,
    List<String>? mape,
    bool? shuffle,
    NacinPlayliste? nacin,
    int? crossfade,
    bool brezXf = false,
  }) => Playlista(
    id: id,
    ime: ime ?? this.ime,
    mape: mape ?? this.mape,
    shuffle: shuffle ?? this.shuffle,
    nacin: nacin ?? this.nacin,
    crossfade: brezXf ? null : crossfade ?? this.crossfade,
  );

  static List<Playlista> izBesedila(String s) {
    try {
      return [
        for (final j in jsonDecode(s) as List)
          if (j is Map) Playlista.izJson(j.cast<String, dynamic>()),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// Ime pesmi iz poti datoteke (brez mape in končnice).
String imePesmi(String pot) {
  final ime = pot.split(RegExp(r'[\\/]')).last;
  final i = ime.lastIndexOf('.');
  return (i > 0 ? ime.substring(0, i) : ime).replaceAll('_', ' ').trim();
}

/// Glasba med pavzami: predvaja jo računalnik (»Predvajaj glasbo na tej napravi«), druge naprave na špilu
/// jo upravljajo prek vodje. Dva predvajalnika omogočata crossfade med pesmimi.
class Glasba extends ChangeNotifier {
  static Glasba aplikacija = Glasba();

  /// Predvajalnik (v testih ponaredek; null, kjer glasbe ni mogoče predvajati, npr. v brskalniku).
  PredvajalnikGlasbe? Function() ustvari = ustvariPredvajalnikGlasbe;

  /// Datoteke z glasbo v mapah (v testih ponaredek).
  Future<List<String>> Function(List<String> mape) preberi = preberiMape;

  /// Vodja: sporočilo vsem; sledilec: ukaz vodji.
  void Function(Map<String, dynamic>)? vsem;
  void Function(Map<String, dynamic>)? vodji;

  /// Ta naprava predvaja glasbo.
  bool get tu => Nastavitve.aplikacija.glasbaTu && mozno();

  /// Ali naprava zmore predvajati glasbo iz map (ne brskalnik).
  bool Function() mozno = () => glasbaMozna;

  // ---------- Stanje (tu ali od naprave, ki predvaja) ----------

  bool igra = false;

  /// Trenutna glasnost (0–1); makri jo spreminjajo, ročna nastavitev postane »običajna«.
  double glasnost = Nastavitve.aplikacija.glasbaGlasnost;
  String? zdaj;
  String? naslednja;
  String? playlista;
  List<({String id, String ime})> _playlisteOdDruge = const [];

  /// Stanje je prišlo od druge naprave (okno glasbe ima smisel).
  bool odDruge = false;

  bool get vidno => tu || odDruge;

  List<Playlista> get playliste => Playlista.izBesedila(Nastavitve.aplikacija.glasbaPlayliste);

  List<({String id, String ime})> get seznamPlaylist =>
      tu || !odDruge ? [for (final p in playliste) (id: p.id, ime: p.ime)] : _playlisteOdDruge;

  Playlista? get _pl => playliste.where((p) => p.id == playlista).firstOrNull ?? playliste.firstOrNull;

  // ---------- Predvajanje ----------

  final List<PredvajalnikGlasbe?> _deck = [null, null];
  final List<double> _faktor = [1, 1];
  final List<StreamSubscription<Object?>> _narocnine = [];
  int _a = 0;
  String? _pot;
  Duration _trajanje = Duration.zero;
  Duration pozicija = Duration.zero;
  bool _prehajam = false;

  /// Playlista »do konca«: naslednje pesmi ni več, trenutna se odigra do konca.
  bool _brezNaslednje = false;
  Timer? _xf;
  Timer? _rampa;
  Timer? _porocaj;
  List<String> _vse = [];
  List<String> _vrsta = [];
  final List<String> _zgodovina = [];

  /// Zadnja napaka predvajalnika na tej napravi (za diagnostiko v nastavitvah in v oknu pavze).
  String? napaka;
  String? _zadnjaNapaka;
  Timer? _straza;

  PredvajalnikGlasbe _d(int i) => _deck[i] ??= _novDeck(i);

  PredvajalnikGlasbe _novDeck(int i) {
    final p = ustvari()!;
    final n = Nastavitve.aplikacija;
    p.nastavi(izhod: n.glasbaIzhod, mono: n.glasbaMono, izenaci: n.glasbaIzenaci).ignore();
    _narocnine.addAll([
      p.pozicija.listen((pos) => _obPoziciji(i, pos)),
      p.konec.listen((_) => _obKoncu(i)),
      p.tisina.listen((_) => _obTisini(i)),
      // Napake iz dnevnika predvajalnika so pogosto nenevarne (npr. medpomnilnik): pokažejo se šele,
      // ko pesem res stoji. Izklop filtrov se pokaže takoj.
      p.napake.listen((s) {
        _zadnjaNapaka = s;
        if (s.startsWith('Filtri')) {
          napaka = s;
          notifyListeners();
        }
      }),
    ]);
    return p;
  }

  /// Nastavitve izhoda, mono in izenačenja (po spremembi v nastavitvah).
  Future<void> osveziNastavitve() async {
    final n = Nastavitve.aplikacija;
    for (final d in _deck) {
      await d?.nastavi(izhod: n.glasbaIzhod, mono: n.glasbaMono, izenaci: n.glasbaIzenaci);
    }
  }

  void _glasnostDeckov() {
    for (var i = 0; i < 2; i++) {
      _deck[i]?.glasnost(glasnost * _faktor[i] * _fade);
    }
  }

  /// Fade in ob predvajaj, fade out ob pavzi (0–1, ne spremeni nastavljene glasnosti).
  double _fade = 1;
  Timer? _fadeT;

  /// Postopno na [cilj] v [ms]; vrne, ko je končano (ali prekinjeno z novim fadom).
  Future<void> _fadeNa(double cilj, int ms) {
    _prekiniFade();
    final zacetek = _fade;
    final korakov = ms ~/ 50;
    if (korakov <= 1 || zacetek == cilj) {
      _fade = cilj;
      _glasnostDeckov();
      return Future.value();
    }
    final konec = _fadeKonec = Completer<void>();
    var k = 0;
    _fadeT = Timer.periodic(const Duration(milliseconds: 50), (t) {
      k++;
      _fade = zacetek + (cilj - zacetek) * (k / korakov).clamp(0.0, 1.0);
      _glasnostDeckov();
      if (k >= korakov) {
        t.cancel();
        if (!konec.isCompleted) konec.complete();
      }
    });
    return konec.future;
  }

  Completer<void>? _fadeKonec;

  /// Ustavi tekoči fade; kdor nanj čaka (pavza), dobi _Prekinjeno.
  void _prekiniFade() {
    _fadeT?.cancel();
    final k = _fadeKonec;
    _fadeKonec = null;
    if (k != null && !k.isCompleted) k.completeError(const _Prekinjeno());
  }

  bool get _fadeTece => _fadeT?.isActive == true;

  int _fadeMs(Map<String, dynamic>? u) => (u?['ms'] as num?)?.toInt() ?? Nastavitve.aplikacija.glasbaFade;

  int get _crossfadeMs {
    final p = _pl;
    if (p?.nacin == NacinPlayliste.enaPesem) return 0;
    return (p?.crossfade ?? Nastavitve.aplikacija.glasbaCrossfade) * 1000;
  }

  void _obPoziciji(int i, Duration pos) {
    if (i != _a) return;
    pozicija = pos;
    final xf = _crossfadeMs;
    if (!_prehajam &&
        !_brezNaslednje &&
        igra &&
        xf > 0 &&
        _trajanje > Duration.zero &&
        _trajanje - pos <= Duration(milliseconds: xf)) {
      _prehod(xf);
    }
  }

  /// Tišina na koncu pesmi: prehod se začne takoj.
  void _obTisini(int i) {
    if (i != _a || _prehajam || _brezNaslednje || !igra || _trajanje == Duration.zero) return;
    final xf = _crossfadeMs;
    if (xf > 0 && _trajanje - pozicija < const Duration(seconds: 20)) _prehod(xf);
  }

  void _obKoncu(int i) {
    if (i != _a || _prehajam) return;
    if (_pl?.nacin == NacinPlayliste.enaPesem) {
      igra = false;
      _pot = null;
      zdaj = null;
      _objavi();
      return;
    }
    _zacni(_vzemi(), 0).ignore();
  }

  Future<void> _naloziPlaylisto() async {
    final p = _pl;
    if (p == null) {
      _vse = [];
      _vrsta = [];
      return;
    }
    playlista = p.id;
    _vse = await preberi(p.mape);
    final sp = await SharedPreferences.getInstance();
    final shranjeno = sp.getStringList('glasba_ostanek_${p.id}') ?? const [];
    final obstaja = _vse.toSet();
    _vrsta = [
      for (final s in shranjeno)
        if (obstaja.contains(s)) s,
    ];
    if (_vrsta.isEmpty) _napolni();
    naslednja = _vrsta.isEmpty ? null : imePesmi(_vrsta.first);
  }

  /// Nov krog playliste: pametni shuffle (pesem se ne ponovi, dokler ne gredo vse).
  void _napolni() {
    final p = _pl;
    final nove = [..._vse];
    if (p?.shuffle ?? true) {
      nove.shuffle(math.Random());
      // Zadnja odigrana ne pride takoj znova.
      if (nove.length > 1 && nove.first == _pot) nove.add(nove.removeAt(0));
    }
    _vrsta = nove;
  }

  String? _vzemi() {
    if (_vrsta.isEmpty) {
      if (_pl?.nacin == NacinPlayliste.enkrat) return null;
      _napolni();
    }
    if (_vrsta.isEmpty) return null;
    final s = _vrsta.removeAt(0);
    _shraniOstanek();
    return s;
  }

  /// Nov krog playliste (ročni ▶ ali Naslednja, ko je playlista »do konca« že odigrana).
  String? _znova() {
    _napolni();
    return _vzemi();
  }

  void _shraniOstanek() {
    final id = playlista;
    if (id == null) return;
    final v = List.of(_vrsta);
    SharedPreferences.getInstance().then((p) => p.setStringList('glasba_ostanek_$id', v));
  }

  /// Začne pesem [pot] na prostem predvajalniku; z [xf] ms crossfada iz trenutne.
  Future<void> _zacni(String? pot, int xf) async {
    if (pot == null) {
      await _d(_a).ustavi();
      igra = false;
      _pot = null;
      zdaj = null;
      naslednja = null;
      _objavi();
      return;
    }
    _brezNaslednje = false;
    if (_pot != null) _zgodovina.add(_pot!);
    if (_zgodovina.length > 50) _zgodovina.removeAt(0);
    final staro = _a;
    final novo = _pot == null || xf <= 0 ? _a : 1 - _a;
    final d = _d(novo);
    _faktor[novo] = xf > 0 && _pot != null ? 0 : 1;
    napaka = null;
    _zadnjaNapaka = null;
    final trajanje = await d.odpri(pot);
    await d.glasnost(glasnost * _faktor[novo] * _fade);
    await d.predvajaj();
    // Če se čas pesmi ne premakne, zvok ne gre nikamor (izhod, datoteka): pokaži, namesto da je tiho.
    _straza?.cancel();
    _straza = Timer(const Duration(seconds: 4), () {
      if (igra && _pot == pot && pozicija == Duration.zero && napaka == null) {
        napaka =
            'Pesem stoji: predvajalnik se ne premakne naprej (preveri zvočni izhod).'
            '${_zadnjaNapaka == null ? '' : ' $_zadnjaNapaka'}';
        notifyListeners();
      }
    });
    _trajanje = trajanje ?? Duration.zero;
    pozicija = Duration.zero;
    _pot = pot;
    zdaj = imePesmi(pot);
    naslednja = _vrsta.isEmpty ? null : imePesmi(_vrsta.first);
    igra = true;
    if (novo == staro) {
      _prehajam = false;
    } else {
      _a = novo;
      _prehajam = true;
      final korakov = math.max(1, xf ~/ 50);
      var k = 0;
      _xf?.cancel();
      _xf = Timer.periodic(const Duration(milliseconds: 50), (t) {
        k++;
        final x = (k / korakov).clamp(0.0, 1.0);
        _faktor[novo] = x;
        _faktor[staro] = 1 - x;
        _glasnostDeckov();
        if (x >= 1) {
          t.cancel();
          _prehajam = false;
          _deck[staro]?.ustavi();
        }
      });
    }
    _objavi();
  }

  void _prehod(int xf) {
    final pot = _vzemi();
    if (pot == null) {
      // Konec playliste (»do konca«): zadnja pesem se odigra do konca.
      _brezNaslednje = true;
      return;
    }
    _prehajam = true;
    _zacni(pot, xf).ignore();
  }

  Future<void> _predvajajTu({bool rocno = false, int fade = 0}) async {
    if (playlista == null || _vse.isEmpty) await _naloziPlaylisto();
    final zeIgra = igra && !_fadeTece;
    if (fade > 0 && !zeIgra) {
      // Iz tišine (ali med fade outom) postopno gor.
      if (!igra) _fade = 0;
      _glasnostDeckov();
      _fadeNa(1, fade).catchError((Object _) {}).ignore();
    } else if (_fadeTece || _fade < 1) {
      _prekiniFade();
      _fade = 1;
      _glasnostDeckov();
    }
    if (rocno && glasnost < 0.02) {
      _rampaGlasnosti(Nastavitve.aplikacija.glasbaGlasnost, 2000);
    }
    if (_pot == null) {
      // Ročni ▶ po koncu playliste (»do konca, nato tišina«) jo začne znova.
      await _zacni(_vzemi() ?? (rocno ? _znova() : null), 0);
    } else {
      await _d(_a).predvajaj();
      igra = true;
      _objavi();
    }
  }

  Future<void> _pavzaTu({int fade = 0}) async {
    if (fade > 0 && igra) {
      try {
        await _fadeNa(0, fade);
      } on _Prekinjeno {
        return; // medtem je kdo pritisnil predvajaj
      }
    }
    _prekiniFade();
    _xf?.cancel();
    if (_prehajam) {
      // Med crossfadom ustavi staro pesem takoj.
      _prehajam = false;
      _deck[1 - _a]?.ustavi();
      _faktor[_a] = 1;
      _glasnostDeckov();
    }
    await _deck[_a]?.pavza();
    igra = false;
    // Naslednji predvajaj (brez fada) mora biti spet polno glasen.
    _fade = 1;
    _objavi();
  }

  Future<void> _naslednjaTu() async {
    if (playlista == null || _vse.isEmpty) await _naloziPlaylisto();
    // Naslednja vedno tudi zaigra (med pavzo brez crossfada); na koncu playliste »do konca« začne znova.
    final pot = _vzemi() ?? _znova();
    _prehajam = false;
    await _zacni(pot, igra ? 1000 : 0);
  }

  Future<void> _prejsnjaTu() async {
    if (_zgodovina.isEmpty) return;
    final pot = _zgodovina.removeLast();
    if (_pot != null) _vrsta.insert(0, _pot!);
    _pot = null;
    if (!igra) {
      _vrsta.insert(0, pot);
      naslednja = imePesmi(pot);
      zdaj = null;
      _objavi();
      return;
    }
    await _deck[_a]?.ustavi();
    await _zacni(pot, 0);
  }

  /// Ustavi in pozabi trenutno pesem (naslednji ▶ začne naslednjo).
  Future<void> _ustaviTu() async {
    _xf?.cancel();
    _prehajam = false;
    for (final d in _deck) {
      await d?.ustavi();
    }
    igra = false;
    _pot = null;
    zdaj = null;
    _objavi();
  }

  Future<void> _playlistaTu(String kaj) async {
    final p = playliste.where((p) => p.id == kaj || p.ime.toLowerCase() == kaj.toLowerCase()).firstOrNull;
    if (p == null) return;
    final igralo = igra;
    playlista = p.id;
    await Nastavitve.aplikacija.nastaviGlasbaZadnjo(p.id);
    await _naloziPlaylisto();
    if (igralo) {
      _prehajam = false;
      await _zacni(_vzemi(), _crossfadeMs);
    } else {
      await _ustaviTu();
      naslednja = _vrsta.isEmpty ? null : imePesmi(_vrsta.first);
      _objavi();
    }
  }

  /// Glasnost postopno na [cilj] v [ms]; [pavzaNaKoncu] na koncu ustavi (npr. ŠPILEJ!!).
  void _rampaGlasnosti(double cilj, int ms, {bool pavzaNaKoncu = false}) {
    cilj = cilj.clamp(0.0, 1.0);
    _rampa?.cancel();
    final zacetek = glasnost;
    final korakov = ms ~/ 50;
    if (korakov <= 1) {
      glasnost = cilj;
      _glasnostDeckov();
      if (pavzaNaKoncu) _pavzaTu().ignore();
      _objavi();
      return;
    }
    var k = 0;
    _rampa = Timer.periodic(const Duration(milliseconds: 50), (t) {
      k++;
      glasnost = zacetek + (cilj - zacetek) * (k / korakov);
      _glasnostDeckov();
      if (k >= korakov) {
        t.cancel();
        glasnost = cilj;
        if (pavzaNaKoncu) _pavzaTu().ignore();
        _objavi();
      } else {
        notifyListeners();
      }
    });
  }

  // ---------- Ukazi (s katerekoli naprave) ----------

  /// Gumb ▶/❚❚: ročni vklop vrne utišano glasbo na običajno glasnost.
  void preklopi() => _ukaz({'akcija': 'preklopi', 'rocno': true});
  void predvajaj() => _ukaz({'akcija': 'predvajaj', 'rocno': true});
  void pavza() => _ukaz({'akcija': 'pavza'});
  void naslednjaPesem() => _ukaz({'akcija': 'naslednja'});
  void prejsnjaPesem() => _ukaz({'akcija': 'prejsnja'});
  void izberiPlaylisto(String id) => _ukaz({'akcija': 'playlista', 'p': id});

  /// Ročna glasnost (drsnik, −/+): postane običajna glasnost.
  void nastaviGlasnost(double g) {
    glasnost = g.clamp(0.0, 1.0);
    notifyListeners();
    _ukaz({'akcija': 'glasnost', 'g': glasnost, 'ms': 0, 'rocno': true});
  }

  /// Zapis »GLASBA …« iz makra ali gumba; [samodejno] izvede samo naprava, ki predvaja.
  void izvediZapis(String zapis, {bool samodejno = false}) {
    if (!tu) {
      if (!samodejno) _ukaz({'akcija': 'zapis', 'z': zapis});
      return;
    }
    for (final u in razcleni(zapis)) {
      _izvedi(u).ignore();
    }
  }

  /// Razčleni »GLASBA predvajaj; GLASBA glasnost 0 3s pavza; GLASBA playlista Narodne«.
  static List<Map<String, dynamic>> razcleni(String zapis) {
    final out = <Map<String, dynamic>>[];
    for (final del in zapis.split(';')) {
      var s = del.trim();
      if (s.toUpperCase().startsWith('GLASBA ')) s = s.substring(7).trim();
      if (s.isEmpty) continue;
      final b = s.split(RegExp(r'\s+'));
      final a = b.first.toLowerCase();
      switch (a) {
        case 'predvajaj' || 'play':
          out.add({'akcija': 'predvajaj', ...?_cas(b)});
        case 'pavza' || 'pause':
          out.add({'akcija': 'pavza', ...?_cas(b)});
        case 'preklopi' || 'toggle':
          out.add({'akcija': 'preklopi', ...?_cas(b)});
        case 'naslednja' || 'next':
          out.add({'akcija': 'naslednja'});
        case 'prejsnja' || 'prejšnja' || 'prev':
          out.add({'akcija': 'prejsnja'});
        case 'stop' || 'ustavi':
          out.add({'akcija': 'stop'});
        case 'playlista' || 'playlist' when b.length > 1:
          out.add({'akcija': 'playlista', 'p': b.sublist(1).join(' ')});
        case 'glasnost' || 'volume' when b.length > 1:
          final v = b[1].replaceAll('%', '');
          final rel = RegExp(r'^([+-])=(\d+(?:[.,]\d+)?)$').firstMatch(v);
          final abs = double.tryParse(v.replaceAll(',', '.'));
          if (rel == null && abs == null) continue;
          var ms = 0;
          var pavza = false;
          for (final x in b.skip(2)) {
            final c = RegExp(r'^(\d+(?:[.,]\d+)?)s$').firstMatch(x.toLowerCase());
            if (c != null) ms = (double.parse(c[1]!.replaceAll(',', '.')) * 1000).round();
            if (x.toLowerCase() == 'pavza' || x.toLowerCase() == 'pause') pavza = true;
          }
          out.add({
            'akcija': 'glasnost',
            if (rel != null) 'za': double.parse(rel[2]!.replaceAll(',', '.')) / 100 * (rel[1] == '-' ? -1 : 1),
            if (abs != null) 'g': abs / 100,
            'ms': ms,
            'pavza': pavza,
          });
      }
    }
    return out;
  }

  /// Čas fada v ukazu (»pavza 0s«, »predvajaj 3s«).
  static Map<String, dynamic>? _cas(List<String> b) {
    for (final x in b.skip(1)) {
      final c = RegExp(r'^(\d+(?:[.,]\d+)?)s$').firstMatch(x.toLowerCase());
      if (c != null) return {'ms': (double.parse(c[1]!.replaceAll(',', '.')) * 1000).round()};
    }
    return null;
  }

  void _ukaz(Map<String, dynamic> u) {
    if (tu) {
      _izvedi(u).ignore();
    } else if (vodji case final f?) {
      f(u);
    } else {
      vsem?.call({'vrsta': 'glasbaUkaz', ...u});
    }
  }

  Future<void> _izvedi(Map<String, dynamic> u) async {
    final rocno = u['rocno'] == true;
    switch (u['akcija']) {
      case 'predvajaj':
        await _predvajajTu(rocno: rocno, fade: _fadeMs(u));
      case 'pavza':
        await _pavzaTu(fade: _fadeMs(u));
      case 'preklopi':
        // Med fade outom preklop pomeni nazaj gor.
        igra && !_fadeTece ? await _pavzaTu(fade: _fadeMs(u)) : await _predvajajTu(rocno: rocno, fade: _fadeMs(u));
      case 'naslednja':
        await _naslednjaTu();
      case 'prejsnja':
        await _prejsnjaTu();
      case 'stop':
        await _ustaviTu();
      case 'playlista':
        await _playlistaTu(u['p']?.toString() ?? '');
      case 'glasnost':
        final za = (u['za'] as num?)?.toDouble();
        final g = za != null ? glasnost + za : (u['g'] as num?)?.toDouble() ?? glasnost;
        if (rocno) await Nastavitve.aplikacija.nastaviGlasbaGlasnost(g);
        _rampaGlasnosti(g, (u['ms'] as num?)?.toInt() ?? 0, pavzaNaKoncu: u['pavza'] == true);
      case 'zapis':
        izvediZapis(u['z']?.toString() ?? '');
    }
  }

  /// Playback pesmi (npr. prvi ples): glasba v 2 s utihne in se ustavi.
  void utisajZaPlayback() {
    if (tu && igra) _rampaGlasnosti(0, 2000, pavzaNaKoncu: true);
  }

  // ---------- Špil ----------

  Map<String, dynamic> get _stanje => {
    'vrsta': 'glasba',
    'igra': igra,
    'g': glasnost,
    'zdaj': zdaj,
    'nasl': naslednja,
    'pl': playlista,
    'pls': [
      for (final p in playliste) {'id': p.id, 'ime': p.ime},
    ],
  };

  void _objavi() {
    notifyListeners();
    if (!tu) return;
    _porocaj?.cancel();
    if (vsem case final f?) {
      f(_stanje);
    } else if (vodji case final f?) {
      f({'akcija': 'stanje', 's': _stanje});
    }
  }

  /// Vodja: stanje vsem (nov sledilec).
  void objavi() {
    if (tu) {
      _objavi();
    } else if (odDruge) {
      vsem?.call(_stanje);
    }
  }

  /// Stanje od naprave, ki predvaja.
  void prevzemi(Map<String, dynamic> j) {
    if (tu) return;
    odDruge = true;
    igra = j['igra'] == true;
    glasnost = (j['g'] as num?)?.toDouble() ?? glasnost;
    zdaj = j['zdaj']?.toString();
    naslednja = j['nasl']?.toString();
    playlista = j['pl']?.toString();
    _playlisteOdDruge = [
      for (final p in (j['pls'] as List?) ?? const [])
        if (p is Map) (id: p['id']?.toString() ?? '', ime: p['ime']?.toString() ?? ''),
    ];
    notifyListeners();
  }

  /// Vodja: ukaz ali stanje sledilca.
  void odSledilca(Map<String, dynamic> u) {
    if (u['akcija'] == 'stanje' && u['s'] is Map) {
      final s = (u['s'] as Map).cast<String, dynamic>();
      prevzemi(s);
      vsem?.call(s);
      return;
    }
    if (tu) {
      _izvedi(u).ignore();
    } else {
      vsem?.call({'vrsta': 'glasbaUkaz', ...u});
    }
  }

  /// Sledilec, ki predvaja: ukaz, ki ga je vodja posredoval.
  void ukazOdVodje(Map<String, dynamic> u) {
    if (tu) _izvedi(u).ignore();
  }

  /// Vodja izklopi špil: glasba v 2 s utihne.
  void koncajSpil() => utisajZaPlayback();

  /// Konec špila: tuje stanje pozabi; naprava, ki predvaja, glasbo ustavi.
  void pozabi() {
    vsem = null;
    vodji = null;
    if (!tu) {
      odDruge = false;
      igra = false;
      zdaj = null;
      naslednja = null;
      _playlisteOdDruge = const [];
    }
    notifyListeners();
  }

  /// Playliste so se spremenile (nastavitve): mape se ob naslednjem predvajanju preberejo znova.
  void playlisteSpremenjene() {
    _vse = [];
    if (playlista == null || !playliste.any((p) => p.id == playlista)) pripravi();
    objavi();
  }

  /// Ob zagonu: zadnja playlista.
  void pripravi() {
    final z = Nastavitve.aplikacija.glasbaZadnja;
    playlista = playliste.any((p) => p.id == z) ? z : playliste.firstOrNull?.id;
    glasnost = Nastavitve.aplikacija.glasbaGlasnost;
  }

  @override
  void dispose() {
    _xf?.cancel();
    _fadeT?.cancel();
    _straza?.cancel();
    _rampa?.cancel();
    _porocaj?.cancel();
    for (final n in _narocnine) {
      n.cancel();
    }
    for (final d in _deck) {
      d?.zapri();
    }
    super.dispose();
  }
}

class _Prekinjeno implements Exception {
  const _Prekinjeno();
}
