import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../baza.dart';
import 'streznik.dart';

/// Povezava sledilca z vodjo: WebSocket na WiFi-ju ali [KanalOblak] prek interneta.
abstract class KanalVodje {
  /// Sporočila vodje (JSON besedila).
  Stream<dynamic> get stream;

  /// Konča se, ko je povezava vzpostavljena (ali z napako).
  Future<void> get ready;
  void poslji(String sporocilo);
  Future<void> zapri();
}

/// WebSocket do vodje na lokalnem WiFi-ju.
class KanalWebSocket implements KanalVodje {
  KanalWebSocket(Uri ws) : _ws = WebSocketChannel.connect(ws);

  final WebSocketChannel _ws;

  @override
  Stream<dynamic> get stream => _ws.stream;

  @override
  Future<void> get ready => _ws.ready;

  @override
  void poslji(String sporocilo) => _ws.sink.add(sporocilo);

  @override
  Future<void> zapri() async => _ws.sink.close();
}

/// Shema naslova vodje prek interneta: `oblak:ključ zasedbe`.
const shemaOblaka = 'oblak';

Uri naslovOblaka(String kljuc) => Uri(scheme: shemaOblaka, path: kljuc);

bool jeOblak(Uri? u) => u?.scheme == shemaOblaka;

/// Dogodek baze (Firebase Realtime Database, SSE): put ali patch na [pot] pod poslušanim vozliščem.
typedef DogodekOblaka = ({String vrsta, String pot, Object? podatki});

/// Firebase Realtime Database: le tisto, kar rabi špil prek interneta.
abstract class Oblak {
  /// Spremembe vozlišča [pot]; prvi dogodek je celotno vozlišče (put na »/«).
  Stream<DogodekOblaka> poslusaj(String pot);
  Future<void> postavi(String pot, Object? vrednost);
  Future<void> dodaj(String pot, Object? vrednost);
  Future<void> izbrisi(String pot);
}

/// Firebase Realtime Database prek REST (brez vtičnikov, deluje na vseh napravah in v brskalniku).
class OblakRtdb implements Oblak {
  OblakRtdb(this.url, {http.Client Function()? odjemalec}) : _novOdjemalec = odjemalec ?? http.Client.new;

  /// Naslov baze, npr. https://projekt-default-rtdb.europe-west1.firebasedatabase.app
  final String url;
  final http.Client Function() _novOdjemalec;
  late final http.Client _http = _novOdjemalec();

  Uri _uri(String pot) => Uri.parse('$url/$pot.json');

  static void _preveri(http.Response r) {
    if (r.statusCode >= 300) throw StateError('Internet (${r.statusCode})');
  }

  static const _rok = Duration(seconds: 10);

  @override
  Future<void> postavi(String pot, Object? vrednost) async =>
      _preveri(await _http.put(_uri(pot), body: jsonEncode(vrednost)).timeout(_rok));

  @override
  Future<void> dodaj(String pot, Object? vrednost) async =>
      _preveri(await _http.post(_uri(pot), body: jsonEncode(vrednost)).timeout(_rok));

  @override
  Future<void> izbrisi(String pot) async => _preveri(await _http.delete(_uri(pot)).timeout(_rok));

  @override
  Stream<DogodekOblaka> poslusaj(String pot) {
    http.Client? klient;
    StreamSubscription<String>? vrstice;
    late final StreamController<DogodekOblaka> c;
    c = StreamController<DogodekOblaka>(
      onListen: () async {
        klient = _novOdjemalec();
        try {
          final z = http.Request('GET', _uri(pot))..headers['Accept'] = 'text/event-stream';
          final o = await klient!.send(z).timeout(_rok);
          if (o.statusCode != 200) throw StateError('Internet (${o.statusCode})');
          String? dogodek;
          vrstice = o.stream
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .listen(
                (v) {
                  if (v.startsWith('event:')) {
                    dogodek = v.substring(6).trim();
                  } else if (v.startsWith('data:')) {
                    final d = dogodek;
                    if (d == 'put' || d == 'patch') {
                      final j = jsonDecode(v.substring(5).trim());
                      if (j is Map) c.add((vrsta: d!, pot: j['path']?.toString() ?? '/', podatki: j['data']));
                    } else if (d == 'cancel' || d == 'auth_revoked') {
                      c.addError(StateError('Internet: dostop zavrnjen'));
                      c.close();
                    }
                  }
                },
                onError: c.addError,
                onDone: c.close,
              );
        } catch (e) {
          c.addError(e);
          await c.close();
        }
      },
      onCancel: () async {
        await vrstice?.cancel();
        klient?.close();
      },
    );
    return c.stream;
  }
}

/// Otroci vozlišča iz dogodka: celotno vozlišče (put na »/«), en otrok (»/x«) ali več (patch).
Map<String, Object?> otrociDogodka(DogodekOblaka d) {
  final deli = d.pot.split('/').where((x) => x.isNotEmpty).toList();
  if (deli.isEmpty) {
    final p = d.podatki;
    if (p is Map) return {for (final e in p.entries) e.key.toString(): e.value};
    return d.vrsta == 'put' ? const {'*': null} : const {};
  }
  // Globlje spremembe (npr. /x/y) špil ne uporablja.
  if (deli.length > 1) return const {};
  return {deli.first: d.podatki};
}

/// Vodja prek interneta: zadnje sporočilo vsake vrste je v bazi (sledilec, ki se poveže kasneje, ga dobi),
/// ukazi sledilcev pridejo v »ukazi«, vodja se vsakih nekaj sekund oglasi v »vodja«.
class StreznikOblak implements StreznikVodje {
  StreznikOblak(this.oblak, this.kljuc, {this.ime = ''});

  final Oblak oblak;
  final String kljuc;
  final String ime;

  String get _pot => 'spil/$kljuc';

  static const utrip = Duration(seconds: 5);

  /// Sledilec, ki se toliko časa ne oglasi, ni več povezan.
  static const tisina = Duration(seconds: 45);

  final _sledilci = <String, ({String kdo, DateTime cas})>{};
  final _obdelani = <String>{};
  Timer? _utrip;
  StreamSubscription<DogodekOblaka>? _ukazi;
  Timer? _znova;
  void Function(int sledilcev)? _obSpremembi;
  void Function(Map<String, dynamic>)? _obSporocilu;
  final _cakajo = <String, String>{};
  final _pisem = <String>{};
  bool _tece = false;

  /// Baza je pripravljena za nov špil (do takrat sporočila čakajo, da jih ponastavitev ne pobriše).
  bool _ponastavljeno = false;

  /// Naslovi vodje na lokalnih omrežjih (http://ip:vrata): sledilec prek interneta jih preizkusi in
  /// preklopi na WiFi, ko je vodja dosegljiv tam (tudi kadar omrežje ne prepusti oddajanja).
  List<String> lan = const [];

  Map<String, Object?> get _vodja => {
    'ime': ime,
    'cas': {'.sv': 'timestamp'},
    if (lan.isNotEmpty) 'lan': lan,
  };

  @override
  Future<String> zacni(
    Baza baza,
    void Function(int sledilcev) obSpremembi, {
    void Function(Map<String, dynamic> sporocilo)? obSporocilu,
  }) async {
    _obSpremembi = obSpremembi;
    _obSporocilu = obSporocilu;
    _tece = true;
    // Nov špil: stara sporočila in ukazi s prejšnjega ne veljajo več.
    try {
      await oblak.postavi(_pot, {'vodja': _vodja});
    } catch (_) {}
    _ponastavljeno = true;
    for (final v in _cakajo.keys.toList()) {
      if (_pisem.add(v)) _pisi(v);
    }
    _utrip = Timer.periodic(utrip, (_) {
      oblak.postavi('$_pot/vodja', _vodja).catchError((_) {});
      _pocistiSledilce();
    });
    _poslusajUkaze();
    return 'internet';
  }

  void _poslusajUkaze() {
    if (!_tece) return;
    _ukazi = oblak
        .poslusaj('$_pot/ukazi')
        .listen(
          (d) {
            for (final e in otrociDogodka(d).entries) {
              if (e.value is String && _obdelani.add(e.key)) _ukaz(e.key, e.value! as String);
            }
          },
          onError: (Object _) {},
          onDone: () => _znova = Timer(const Duration(seconds: 3), _poslusajUkaze),
        );
  }

  void _ukaz(String id, String besedilo) {
    oblak.izbrisi('$_pot/ukazi/$id').catchError((_) {});
    if (_obdelani.length > 500) _obdelani.remove(_obdelani.first);
    Map<String, dynamic> j;
    try {
      final d = jsonDecode(besedilo);
      if (d is! Map<String, dynamic>) return;
      j = d;
    } catch (_) {
      return;
    }
    final od = j.remove('od')?.toString();
    if (od != null && od.isNotEmpty) {
      final prej = _sledilci[od];
      var kdo = prej?.kdo ?? 'Neznana naprava';
      if (j['vrsta'] == 'kdo') {
        final ime = (j['ime'] ?? '').toString().trim();
        final naprava = (j['naprava'] ?? '').toString().trim();
        final k = [if (ime.isNotEmpty) ime, if (naprava.isNotEmpty) naprava].join(', ');
        if (k.isNotEmpty) kdo = '$k (internet)';
      }
      _sledilci[od] = (kdo: kdo, cas: DateTime.now());
      if (prej == null || prej.kdo != kdo) _obSpremembi?.call(_sledilci.length);
    }
    if (j['vrsta'] == 'kdo' || j['vrsta'] == 'zivim') return;
    _obSporocilu?.call(j);
  }

  void _pocistiSledilce() {
    final meja = DateTime.now().subtract(tisina);
    final n = _sledilci.length;
    _sledilci.removeWhere((_, v) => v.cas.isBefore(meja));
    if (_sledilci.length != n) _obSpremembi?.call(_sledilci.length);
  }

  @override
  List<String> get povezani => [for (final v in _sledilci.values) v.kdo];

  /// Zadnje sporočilo vsake vrste; ko je pisanje iste vrste še v teku, se zapiše le najnovejše.
  @override
  void poslji(String sporocilo) {
    String vrsta;
    try {
      vrsta = ((jsonDecode(sporocilo) as Map)['vrsta'] ?? '').toString();
    } catch (_) {
      return;
    }
    if (vrsta.isEmpty || vrsta == 'utrip' || vrsta == 'konec') return;
    if (vrsta == 'mikser') {
      final k = _mikser(sporocilo);
      if (k == null) return;
      vrsta = k.vrsta;
      sporocilo = k.sporocilo;
    }
    _cakajo[vrsta] = sporocilo;
    if (_ponastavljeno && _pisem.add(vrsta)) _pisi(vrsta);
  }

  /// Celotno stanje mešalke, kot ga ima vodja: v bazi ostane le zadnje sporočilo vrste, zato se spremembe
  /// zlijejo v celo stanje (sledilec, ki se poveže kasneje ali zamudi kakšno spremembo, ima vse).
  /// Merilniki gredo posebej, da ne povozijo stanja.
  Map<String, dynamic>? _stanjeMikserja;

  ({String vrsta, String sporocilo})? _mikser(String sporocilo) {
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(sporocilo) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
    if (j.containsKey('m')) return (vrsta: 'mikserMeri', sporocilo: sporocilo);
    final prej = _stanjeMikserja;
    if (j['vse'] == true || prej == null) {
      _stanjeMikserja = {
        ...j,
        'vse': true,
        'n': {...?(j['n'] as Map?)},
      };
    } else {
      (prej['n'] as Map).addAll((j['n'] as Map?) ?? const {});
      for (final k in j.keys) {
        if (k != 'n' && k != 'vse') prej[k] = j[k];
      }
    }
    return (vrsta: 'mikser', sporocilo: jsonEncode(_stanjeMikserja));
  }

  Future<void> _pisi(String vrsta) async {
    while (_tece && _cakajo.containsKey(vrsta)) {
      final s = _cakajo.remove(vrsta);
      try {
        await oblak.postavi('$_pot/zadnje/$vrsta', s);
      } catch (_) {}
    }
    _pisem.remove(vrsta);
  }

  @override
  Future<void> ustavi() async {
    _tece = false;
    _utrip?.cancel();
    _znova?.cancel();
    await _ukazi?.cancel();
    _sledilci.clear();
    try {
      await oblak.izbrisi('$_pot/vodja');
    } catch (_) {}
  }
}

/// Vodja na WiFi-ju in hkrati prek interneta: sporočila gredo obema, sledilci so skupaj.
class DvaStreznika implements StreznikVodje {
  DvaStreznika(this.lokalni, this.oblak);

  final StreznikVodje lokalni;
  final StreznikVodje oblak;

  @override
  Future<String> zacni(
    Baza baza,
    void Function(int sledilcev) obSpremembi, {
    void Function(Map<String, dynamic> sporocilo)? obSporocilu,
  }) async {
    void sprememba(int _) => obSpremembi(povezani.length);
    final naslov = await lokalni.zacni(baza, sprememba, obSporocilu: obSporocilu);
    final uri = Uri.tryParse(naslov);
    if (oblak case final StreznikOblak o when uri != null && uri.hasPort) {
      o.lan = [for (final a in await naslovaLan()) 'http://$a:${uri.port}'];
    }
    // Brez interneta vodja dela naprej samo na WiFi-ju.
    oblak.zacni(baza, sprememba, obSporocilu: obSporocilu).catchError((_) => '');
    return naslov;
  }

  @override
  List<String> get povezani => [...lokalni.povezani, ...oblak.povezani];

  @override
  void poslji(String sporocilo) {
    lokalni.poslji(sporocilo);
    oblak.poslji(sporocilo);
  }

  @override
  Future<void> ustavi() async {
    await oblak.ustavi();
    await lokalni.ustavi();
  }
}

/// Sledilec prek interneta: zadnja sporočila vodje bere iz baze, ukaze vodji doda v »ukazi«.
/// Dokler se vodja oglaša, kanal sam pošilja utrip (kot vodja na WiFi-ju), sicer sledilec poveže znova.
class KanalOblak implements KanalVodje {
  KanalOblak(this.oblak, this.kljuc, {Random? nakljucno}) : _od = _nakljucniId(nakljucno ?? Random()) {
    _zacni();
  }

  final Oblak oblak;
  final String kljuc;
  final String _od;

  String get _pot => 'spil/$kljuc';

  static String _nakljucniId(Random r) => List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join();

  /// Vodja, ki se toliko časa ne oglasi, je izpadel (utrip se ustavi in sledilec se poveže znova).
  static const tisinaVodje = Duration(seconds: 15);

  /// Ta sporočila se ob povezavi ne ponovijo (veljajo le v trenutku, ko jih vodja pošlje).
  static const _samoSproti = {
    'preizkus',
    'snemanjeUkaz',
    'zvokUkaz',
    'mikserUkaz',
    'glasbaUkaz',
    'mikserMeri',
    'govorOdgovor',
  };

  final _sporocila = StreamController<dynamic>();
  final _pripravljen = Completer<void>();
  final _poslusam = <StreamSubscription<DogodekOblaka>>[];
  Timer? _utrip;
  Timer? _zivim;
  DateTime? _vodjaOglas;
  bool _zadnjePrebrano = false;
  String? _kdo;

  void _zacni() {
    _poslusam.add(
      oblak
          .poslusaj('$_pot/vodja')
          .listen(
            (d) {
              final otroci = otrociDogodka(d);
              // Vodja je končal (ali ga ni): povezava pade. Med špilom to pomeni, da je vodja špil končal.
              if (d.pot == '/' && d.podatki == null) {
                if (_pripravljen.isCompleted && !_sporocila.isClosed) _sporocila.add('{"vrsta":"konec"}');
                return _napaka(StateError('Vodje ni'));
              }
              if (otroci.containsKey('cas') || otroci.containsKey('ime')) {
                final cas = otroci['cas'];
                // Prvi oglas: star oglas pomeni, da vodje že dolgo ni (ura lahko malo odstopa).
                if (_vodjaOglas == null && cas is num) {
                  final t = DateTime.fromMillisecondsSinceEpoch(cas.toInt());
                  if (DateTime.now().difference(t).abs() > const Duration(minutes: 2)) {
                    return _napaka(StateError('Vodje ni'));
                  }
                }
                _vodjaOglas = DateTime.now();
                _morda();
              }
            },
            onError: _napaka,
            onDone: () => _napaka(StateError('Povezava prekinjena')),
          ),
    );
    _poslusam.add(
      oblak
          .poslusaj('$_pot/zadnje')
          .listen(
            (d) {
              final prvic = !_zadnjePrebrano;
              _zadnjePrebrano = true;
              for (final e in otrociDogodka(d).entries) {
                final v = e.value;
                if (v is! String) continue;
                if (prvic && _samoSproti.contains(e.key)) continue;
                if (!_sporocila.isClosed) _sporocila.add(v);
              }
              _morda();
            },
            onError: _napaka,
            onDone: () => _napaka(StateError('Povezava prekinjena')),
          ),
    );
  }

  /// Povezan, ko je prebrano stanje vodje in se vodja oglaša.
  void _morda() {
    if (_pripravljen.isCompleted || !_zadnjePrebrano || _vodjaOglas == null) return;
    _pripravljen.complete();
    _utrip = Timer.periodic(const Duration(seconds: 2), (_) {
      final t = _vodjaOglas;
      if (t != null && DateTime.now().difference(t) < tisinaVodje && !_sporocila.isClosed) {
        _sporocila.add('{"vrsta":"utrip"}');
      }
    });
    // Vodja ve, da je sledilec še tu.
    _zivim = Timer.periodic(const Duration(seconds: 20), (_) => _poslji(_kdo ?? '{"vrsta":"zivim"}'));
  }

  void _napaka(Object e) {
    if (!_pripravljen.isCompleted) {
      _pripravljen.completeError(e);
      // Napaka je že sporočena prek ready; tok le zapremo.
      _pripravljen.future.ignore();
    }
    zapri().ignore();
  }

  @override
  Stream<dynamic> get stream => _sporocila.stream;

  @override
  Future<void> get ready => _pripravljen.future;

  @override
  void poslji(String sporocilo) {
    try {
      final j = jsonDecode(sporocilo);
      if (j is Map && j['vrsta'] == 'kdo') _kdo = sporocilo;
    } catch (_) {}
    _poslji(sporocilo);
  }

  void _poslji(String sporocilo) {
    try {
      final j = jsonDecode(sporocilo) as Map<String, dynamic>;
      j['od'] = _od;
      oblak.dodaj('$_pot/ukazi', jsonEncode(j)).catchError((_) {});
    } catch (_) {}
  }

  @override
  Future<void> zapri() async {
    _utrip?.cancel();
    _zivim?.cancel();
    for (final p in _poslusam) {
      p.cancel().ignore();
    }
    _poslusam.clear();
    if (!_sporocila.isClosed) await _sporocila.close();
  }
}

/// Vodja prek interneta, kot da bi se oglašal na WiFi-ju: ob vsakem svežem oglasu ga javi.
/// Ob prekinitvi (npr. brez interneta) posluša znova čez [ponovno].
/// [obLan] dobi naslove vodje na lokalnih omrežjih (za preklop na WiFi brez oddajanja).
Stream<NajdenVodja> isciVodjoVOblaku(
  Oblak oblak,
  String kljuc, {
  Duration ponovno = const Duration(seconds: 15),
  void Function(List<String> lan)? obLan,
}) async* {
  while (true) {
    var ime = '';
    try {
      await for (final d in oblak.poslusaj('spil/$kljuc/vodja')) {
        final o = otrociDogodka(d);
        if (o['ime'] is String) ime = o['ime']! as String;
        if (o['lan'] case final List l) obLan?.call([for (final a in l) '$a']);
        final cas = o['cas'];
        if (cas is! num) continue;
        final t = DateTime.fromMillisecondsSinceEpoch(cas.toInt());
        if (DateTime.now().difference(t).abs() > const Duration(minutes: 1)) continue;
        yield (naslov: '$shemaOblaka:$kljuc', ime: ime.isEmpty ? 'prek interneta' : '$ime (prek interneta)');
      }
    } catch (_) {}
    await Future<void>.delayed(ponovno);
  }
}
