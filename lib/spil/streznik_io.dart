import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../risbe.dart';
import '../baza.dart';
import '../config.dart';
import 'streznik.dart';

StreznikVodje? ustvariStreznik() => StreznikIo();

/// Strežnik vodje (Android, računalnik).
///
/// - `/` ... spletna različica iz `assets/splet/splet.zip` (za iPade v Safariju)
/// - `/api` ... isti klici kot skripta (podatki, pdf, ...), odgovori iz vodjeve lokalne kopije
/// - `/ws` ... WebSocket, po katerem gre stanje špila vsem sledilcem
class StreznikIo implements StreznikVodje {
  HttpServer? _streznik;
  final _odjemalci = <WebSocket>{};
  final _zadnje = <String, String>{};
  void Function(Map<String, dynamic>)? _obSporocilu;
  Map<String, Uint8List> _splet = {};
  void Function(int)? _obSpremembi;
  RawDatagramSocket? _oddajnik;
  Timer? _oddajanje;
  Timer? _utripanje;
  int _vrata = Config.vrataVodje;

  @override
  Future<String> zacni(
    Baza baza,
    void Function(int sledilcev) obSpremembi, {
    void Function(Map<String, dynamic> sporocilo)? obSporocilu,
  }) async {
    _obSpremembi = obSpremembi;
    _obSporocilu = obSporocilu;
    _splet = await _naloziSplet();
    // Prva prosta od dogovorjenih vrat (Windows nekatera rezervira zase); sledilci jih izvejo iz oddajanja.
    HttpServer? s;
    Object? napaka;
    for (final v in Config.vsaVrataVodje) {
      try {
        s = await HttpServer.bind(InternetAddress.anyIPv4, v, shared: true);
        break;
      } on SocketException catch (e) {
        napaka = e;
      }
    }
    if (s == null) throw napaka ?? StateError('Ni prostih vrat');
    _streznik = s;
    _vrata = s.port;
    s.listen((zahteva) async {
      try {
        await _obdelaj(zahteva, baza);
      } catch (e) {
        try {
          zahteva.response.statusCode = HttpStatus.internalServerError;
          await zahteva.response.close();
        } catch (_) {}
      }
    });
    _utripanje = Timer.periodic(const Duration(seconds: 2), (_) => _utrip());
    await _zacniOddajati(baza.imeClana);
    return 'http://${await lokalniNaslov() ?? 'localhost'}:$_vrata';
  }

  /// Vsaki 2 s pošlje na lokalno omrežje kratko sporočilo, po katerem sledilci najdejo vodjo.
  /// Sledilec naslov vzame iz pošiljatelja paketa, zato velja tudi, če vodja zamenja WiFi.
  Future<void> _zacniOddajati(String ime) async {
    try {
      final u = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      u.broadcastEnabled = true;
      _oddajnik = u;
      final sporocilo = utf8.encode(jsonEncode({'spadni': 1, 'vrata': _vrata, 'ime': ime}));
      Future<void> oddaj() async {
        // Splošni naslov in še naslov vsakega omrežja posebej (dostopna točka telefona splošnega ne prepusti vedno).
        final cilji = {'255.255.255.255'};
        try {
          for (final v in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
            for (final a in v.addresses) {
              if (!a.isLoopback) cilji.add(a.address.replaceFirst(RegExp(r'\.\d+$'), '.255'));
            }
          }
        } catch (_) {}
        for (final c in cilji) {
          try {
            u.send(sporocilo, InternetAddress(c), Config.vrataIskanja);
          } catch (_) {}
        }
      }

      await oddaj();
      _oddajanje = Timer.periodic(const Duration(seconds: 2), (_) => oddaj());
    } catch (_) {
      // Brez oddajanja se sledilci še vedno povežejo z vpisom naslova.
    }
  }

  /// Kdo je na kateri povezavi (iz sporočila »kdo«); brez njega le vrsta odjemalca.
  final _kdo = <WebSocket, String>{};

  /// Utrip vsem sledilcem (vsaki 2 s): sledilec, ki ga nekaj sekund ne dobi, se poveže znova,
  /// tudi kadar WiFi povezave ne zapre in bi sicer čakal v nedogled.
  void _utrip() {
    for (final ws in _odjemalci.toList()) {
      try {
        ws.add(_sporociloUtripa);
      } catch (_) {
        _odjemalci.remove(ws);
      }
    }
  }

  static const _sporociloUtripa = '{"vrsta":"utrip"}';

  @override
  List<String> get povezani => [for (final ws in _odjemalci) _kdo[ws] ?? 'Neznana naprava'];

  @override
  void poslji(String sporocilo) {
    try {
      _zadnje[(jsonDecode(sporocilo) as Map)['vrsta']?.toString() ?? ''] = sporocilo;
    } catch (_) {}
    for (final ws in _odjemalci.toList()) {
      try {
        ws.add(sporocilo);
      } catch (_) {
        _odjemalci.remove(ws);
      }
    }
  }

  @override
  Future<void> ustavi() async {
    _oddajanje?.cancel();
    _oddajanje = null;
    _utripanje?.cancel();
    _utripanje = null;
    _oddajnik?.close();
    _oddajnik = null;
    for (final ws in _odjemalci.toList()) {
      await ws.close();
    }
    _odjemalci.clear();
    _kdo.clear();
    await _streznik?.close(force: true);
    _streznik = null;
  }

  Future<void> _obdelaj(HttpRequest z, Baza baza) async {
    final pot = z.uri.path;
    if (pot == '/ws' && WebSocketTransformer.isUpgradeRequest(z)) {
      // Brskalnik (iPad prek vodje, brez prijave) pošlje glavo Origin, aplikacija ne.
      final brskalnik = z.headers.value('origin') != null;
      final ws = await WebSocketTransformer.upgrade(z);
      ws.pingInterval = const Duration(seconds: 5);
      _odjemalci.add(ws);
      if (brskalnik) _kdo[ws] = 'iPad (brskalnik)';
      _obSpremembi?.call(_odjemalci.length);
      for (final m in _zadnje.values) {
        ws.add(m);
      }
      ws.listen(
        (m) {
          try {
            final j = jsonDecode(m as String);
            if (j is! Map<String, dynamic>) return;
            if (j['vrsta'] == 'kdo') {
              final ime = (j['ime'] ?? '').toString().trim();
              final naprava = (j['naprava'] ?? '').toString().trim();
              _kdo[ws] = [if (ime.isNotEmpty) ime, if (naprava.isNotEmpty) naprava].join(', ');
              if (_kdo[ws]!.isEmpty) _kdo.remove(ws);
              _obSpremembi?.call(_odjemalci.length);
              return;
            }
            if (!brskalnik || dovoljenoNeprijavljenemu(j, obracajo: baza.obracanje.neprijavljeni)) {
              _obSporocilu?.call(j);
            }
          } catch (_) {}
        },
        onDone: () {
          _odjemalci.remove(ws);
          _kdo.remove(ws);
          _obSpremembi?.call(_odjemalci.length);
        },
        onError: (Object _) {},
        cancelOnError: true,
      );
      return;
    }
    final r = z.response;
    if (pot == '/kdo') {
      // Sledilec prek interneta preveri, ali je vodja dosegljiv tudi na tem WiFi-ju.
      r.headers.contentType = ContentType.json;
      r.write(jsonEncode({'spadni': 1, 'ime': baza.imeClana}));
      await r.close();
      return;
    }
    if (pot == '/api') {
      r.headers.contentType = ContentType.json;
      if (z.method == 'POST') {
        r.write(await _apiPost(await utf8.decoder.bind(z).join(), baza));
      } else {
        r.write(await _api(z.uri.queryParameters, baza));
      }
      await r.close();
      return;
    }
    var ime = pot == '/' ? 'index.html' : pot.substring(1);
    var vsebina = _splet[ime];
    // Pot brez končnice (npr. osvežena podstran) vrne začetno stran.
    if (vsebina == null && !ime.contains('.')) vsebina = _splet[ime = 'index.html'];
    if (vsebina == null) {
      r.statusCode = HttpStatus.notFound;
      r.headers.contentType = ContentType.html;
      r.write(
        _splet.isEmpty ? '<h1>Spletna različica ni vključena v to gradnjo aplikacije.</h1>' : '<h1>Ni najdeno</h1>',
      );
      await r.close();
      return;
    }
    r.headers.set(HttpHeaders.contentTypeHeader, _vrstaVsebine(ime));
    r.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    r.add(vsebina);
    await r.close();
  }

  Future<String> _api(Map<String, String> p, Baza baza) async {
    switch (p['akcija']) {
      case 'podatki':
        return baza.podatkiZaSledilce();
      case 'slikeClanov':
        return baza.slikeClanovJson;
      case 'pdf':
        final id = p['id'] ?? '';
        final b = await baza.pdf(id);
        if (b == null) return jsonEncode({'napaka': 'PDF-ja ni pri vodji'});
        return jsonEncode({'id': id, 'base64': base64Encode(b)});
      case 'verzija':
        return jsonEncode({'verzija': 0});
      case 'risbe' when p['skupne'] == '1':
        return jsonEncode(await baza.risbeSkupne.izvozi(baza.pesmi.map((x) => x.id)));
      case 'risbe':
        final clan = p['clan'] ?? '';
        if (clan.isEmpty) return jsonEncode({});
        final jaz = clan == baza.clanId;
        final risbe = await baza.risbeClanov.zaClana(
          clan,
          svoje: jaz ? baza.risbe : null,
          pesmi: jaz ? baza.pesmi.map((x) => x.id) : const [],
        );
        // Vodja nima nobene risbe tega člana: verjetno ni osvežil (z internetom), odkar je član risal.
        if (risbe.isEmpty) RisbeClanov.brezRisb.value = clan;
        return jsonEncode(risbe);
      default:
        return jsonEncode({'napaka': 'Neznana akcija'});
    }
  }

  /// iPad prek vodje sme poslati le klicaj: vodja ga shrani zase, pošlje vsem in na strežnik.
  Future<String> _apiPost(String telo, Baza baza) async {
    final Object? j;
    try {
      j = jsonDecode(telo);
    } on FormatException {
      return jsonEncode({'napaka': 'Napačna zahteva'});
    }
    if (j is Map && j['akcija'] == 'klicaj' && j['klicaj'] is Map) {
      // Klicaj s špila: vodja ga shrani (z imenom člana z iPada) in pošlje na strežnik, ko ima internet.
      final k = (j['klicaj'] as Map).cast<String, dynamic>();
      if (j['izbrisi'] == true) {
        await baza.izbrisiKlicaj(baza.risbeClanov.api, k['ID']?.toString() ?? '');
        return jsonEncode({'izbrisano': k['ID']});
      }
      final vrstica = {...k, 'Član': (k['Član'] ?? '').toString().isEmpty ? j['clan'] ?? '' : k['Član']};
      await baza.shraniKlicaj(baza.risbeClanov.api, vrstica);
      return jsonEncode({'vrstica': vrstica});
    }
    // Risbe, MIDI in ostalo so za neprijavljene (iPad prek vodje) zaklenjeni.
    return jsonEncode({'napaka': 'Prek vodje lahko dodajaš samo klicaje.'});
  }

  static Future<Map<String, Uint8List>> _naloziSplet() async {
    try {
      final zip = await rootBundle.load('assets/splet/splet.zip');
      final arhiv = ZipDecoder().decodeBytes(zip.buffer.asUint8List(zip.offsetInBytes, zip.lengthInBytes));
      return {
        for (final f in arhiv)
          if (f.isFile) f.name: f.content,
      };
    } catch (_) {
      return {};
    }
  }

  static String _vrstaVsebine(String ime) {
    final koncnica = ime.contains('.') ? ime.substring(ime.lastIndexOf('.') + 1).toLowerCase() : '';
    return switch (koncnica) {
      'html' => 'text/html; charset=utf-8',
      'js' || 'mjs' => 'application/javascript',
      'json' => 'application/json',
      'wasm' => 'application/wasm',
      'png' => 'image/png',
      'ico' => 'image/x-icon',
      'css' => 'text/css',
      'ttf' => 'font/ttf',
      'otf' => 'font/otf',
      'woff2' => 'font/woff2',
      'svg' => 'image/svg+xml',
      _ => 'application/octet-stream',
    };
  }
}

/// Posluša oddajanje vodij na lokalnem omrežju in vrača njihove naslove in imena.
Stream<NajdenVodja> isciVodjo() {
  RawDatagramSocket? vticnica;
  late final StreamController<NajdenVodja> tok;
  tok = StreamController<NajdenVodja>(
    onListen: () async {
      await _multicast(true);
      try {
        final u = await RawDatagramSocket.bind(InternetAddress.anyIPv4, Config.vrataIskanja, reuseAddress: true);
        vticnica = u;
        u.listen((dogodek) {
          if (dogodek != RawSocketEvent.read) return;
          final d = u.receive();
          if (d == null) return;
          try {
            final j = jsonDecode(utf8.decode(d.data));
            if (j is Map && j['spadni'] == 1) {
              tok.add((
                naslov: 'http://${d.address.address}:${(j['vrata'] as num?)?.toInt() ?? Config.vrataVodje}',
                ime: j['ime']?.toString() ?? '',
              ));
            }
          } catch (_) {}
        });
      } catch (e) {
        tok.addError(e);
      }
    },
    onCancel: () async {
      vticnica?.close();
      await _multicast(false);
    },
  );
  return tok.stream;
}

/// Android sicer lahko zavrže pakete za vse naprave na WiFi-ju (varčevanje z baterijo).
Future<void> _multicast(bool vklopi) async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await const MethodChannel('si.spadnifantje/omrezje').invokeMethod<void>('multicast', vklopi);
  } catch (_) {}
}

Future<List<String>> naslovaLan() async {
  final out = <String>[];
  try {
    for (final v in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      final i = v.name.toLowerCase();
      if (i.startsWith('rmnet') || i.startsWith('ccmni') || i.contains('tun')) continue;
      for (final a in v.addresses) {
        if (!a.isLoopback && !a.isLinkLocal) out.add(a.address);
      }
    }
  } catch (_) {}
  return out;
}

Future<bool> jeVodja(String naslov) async {
  final odjemalec = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    final z = await odjemalec.getUrl(Uri.parse(naslov).replace(path: '/kdo'));
    final o = await z.close().timeout(const Duration(seconds: 2));
    if (o.statusCode != 200) return false;
    final telo = await utf8.decoder.bind(o).join().timeout(const Duration(seconds: 2));
    return (jsonDecode(telo) as Map)['spadni'] == 1;
  } catch (_) {
    return false;
  } finally {
    odjemalec.close(force: true);
  }
}

/// IPv4 naslov naprave na lokalnem omrežju (WiFi ali dostopna točka), ki ga vidijo drugi.
Future<String?> lokalniNaslov() async {
  final vmesniki = await NetworkInterface.list(type: InternetAddressType.IPv4);
  // Najprej WiFi in dostopna točka telefona, šele nato ostali (npr. mobilni podatki).
  int prednost(NetworkInterface v) {
    final i = v.name.toLowerCase();
    if (i.startsWith('wlan') || i.startsWith('ap') || i.startsWith('swlan') || i.contains('wi-fi')) return 0;
    if (i.startsWith('eth') || i.startsWith('en')) return 1;
    if (i.startsWith('rmnet') || i.startsWith('ccmni')) return 3;
    return 2;
  }

  vmesniki.sort((a, b) => prednost(a).compareTo(prednost(b)));
  for (final v in vmesniki) {
    for (final a in v.addresses) {
      if (!a.isLoopback) return a.address;
    }
  }
  return null;
}

/// Kar sme neprijavljen sledilec (brskalnik prek vodje) poslati po WebSocketu:
/// predlog pesmi (na konec čakalne vrste) in klicaj.
/// [obracajo]: administrator je dovolil, da neprijavljene naprave (iPadi) obračajo pesmi za vse.
bool dovoljenoNeprijavljenemu(Map<String, dynamic> j, {bool obracajo = false}) =>
    j['vrsta'] == 'ukaz' &&
    ((j['ukaz'] == 'dodaj' && j['naPrvo'] != true) ||
        (j['ukaz'] == 'prikazi' && obracajo) ||
        j['ukaz'] == 'klicaj' ||
        j['ukaz'] == 'porocilo' ||
        j['ukaz'] == 'zvok' ||
        j['ukaz'] == 'mikser' ||
        j['ukaz'] == 'glasba' ||
        (j['ukaz'] == 'odigrane' && j['akcija'] != 'ponastavi'));
