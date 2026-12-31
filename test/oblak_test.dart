import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spadni_besedila/api.dart';
import 'package:spadni_besedila/baza.dart';
import 'package:spadni_besedila/nastavitve.dart';
import 'package:spadni_besedila/shramba/shramba.dart';
import 'package:spadni_besedila/spil/oblak.dart';
import 'package:spadni_besedila/spil/spil.dart';
import 'package:spadni_besedila/spil/streznik.dart';

final _kljuc = 'k' * 64;

Future<Baza> _baza({bool zOblakom = true}) async {
  final api = Api(
    () async => 'z',
    url: 'https://example.com/exec',
    client: MockClient(
      (r) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'clan': {
              'ID': 'A',
              'Ime': 'Nina',
              'Zasedbe': ['s1'],
            },
            'vloge': [
              {'Skupina': 's1', 'Vloga': 'Administrator', 'Sme voditi': true},
            ],
            if (zOblakom)
              'oblak': {
                'url': 'https://test.firebasedatabase.app',
                'kljuci': {'s1': _kljuc},
              },
            'tabele': {
              'Pesmi': [
                {'ID': 'a', 'Koda': 1002, 'Naslov': 'BELO OBLEKO', 'Aktivna': true},
                {'ID': 'b', 'Koda': 1003, 'Naslov': 'ČEŠNJE', 'Aktivna': true},
              ],
            },
          }),
        ),
        200,
      ),
    ),
  );
  final baza = Baza(shramba: ShrambaIdb(newIdbFactoryMemory()));
  await baza.osvezi(api);
  return baza;
}

Future<void> _pocakaj(bool Function() pogoj) async {
  for (var i = 0; i < 100 && !pogoj(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  expect(pogoj(), isTrue);
}

/// Baza v pomnilniku z enakimi dogodki kot Firebase (put na poslušano vozlišče ali pod njim).
class _Oblak implements Oblak {
  final Map<String, Object?> koren = {};
  final _poslusalci = <(List<String>, StreamController<DogodekOblaka>)>[];
  var _st = 0;

  static List<String> _deli(String pot) => pot.split('/').where((x) => x.isNotEmpty).toList();

  Object? _beri(List<String> deli) {
    Object? v = koren;
    for (final d in deli) {
      if (v is! Map) return null;
      v = v[d];
    }
    return v;
  }

  static Object? _brezSv(Object? v) => switch (v) {
    {'.sv': 'timestamp'} => DateTime.now().millisecondsSinceEpoch,
    Map m => {for (final e in m.entries) e.key.toString(): _brezSv(e.value)},
    _ => v,
  };

  @override
  Future<void> postavi(String pot, Object? vrednost) async {
    // Kot prava baza: odgovor pride kasneje (časovnik), ne v isti mikronalogi.
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final deli = _deli(pot);
    final v = _brezSv(vrednost);
    Map<String, Object?> m = koren;
    for (final d in deli.take(deli.length - 1)) {
      m = (m[d] ??= <String, Object?>{}) as Map<String, Object?>;
    }
    if (v == null) {
      m.remove(deli.last);
    } else {
      m[deli.last] = v;
    }
    for (final (p, c) in _poslusalci.toList()) {
      if (c.isClosed) continue;
      final pod = deli.length >= p.length && List.generate(p.length, (i) => deli[i] == p[i]).every((x) => x);
      final nad = p.length > deli.length && List.generate(deli.length, (i) => deli[i] == p[i]).every((x) => x);
      if (pod) c.add((vrsta: 'put', pot: '/${deli.skip(p.length).join('/')}', podatki: v));
      if (nad) c.add((vrsta: 'put', pot: '/', podatki: _beri(p)));
    }
  }

  @override
  Future<void> dodaj(String pot, Object? vrednost) => postavi('$pot/u${(_st++).toString().padLeft(6, '0')}', vrednost);

  @override
  Future<void> izbrisi(String pot) => postavi(pot, null);

  @override
  Stream<DogodekOblaka> poslusaj(String pot) {
    final p = _deli(pot);
    late final StreamController<DogodekOblaka> c;
    c = StreamController<DogodekOblaka>(
      onListen: () {
        _poslusalci.add((p, c));
        c.add((vrsta: 'put', pot: '/', podatki: _beri(p)));
      },
      onCancel: () => _poslusalci.removeWhere((x) => x.$2 == c),
    );
    return c.stream;
  }
}

/// Vodja brez WiFi-ja (v testu): nihče se ne poveže lokalno.
class _Prazen implements StreznikVodje {
  @override
  Future<String> zacni(
    Baza baza,
    void Function(int) obSpremembi, {
    void Function(Map<String, dynamic>)? obSporocilu,
  }) async => 'http://127.0.0.1:1';

  @override
  void poslji(String sporocilo) {}

  @override
  List<String> get povezani => const [];

  @override
  Future<void> ustavi() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Nastavitve.aplikacija = Nastavitve();
  });

  test('naslov vodje prek interneta', () {
    final u = naslovWebSocket('oblak:$_kljuc');
    expect(jeOblak(u), isTrue);
    expect(u!.path, _kljuc);
    expect(jeOblak(naslovWebSocket('192.168.1.5')), isFalse);
  });

  test('ključ zasedbe iz podatkov skripte; brez njega ni interneta', () async {
    expect((await _baza()).oblakSpila, (url: 'https://test.firebasedatabase.app', kljuc: _kljuc));
    expect((await _baza(zOblakom: false)).oblakSpila, isNull);
  });

  test('sledilec prek interneta: dobi pesem in vrsto, ukazi gredo vodji', () async {
    final baza = await _baza();
    final oblak = _Oblak();
    final vodja = Spil(streznik: _Prazen.new, iskalec: () => const Stream.empty(), oblak: (_) => oblak);
    final sledilec = Spil(iskalec: () => const Stream.empty(), oblak: (_) => oblak)..baza = baza;
    addTearDown(() async {
      await sledilec.ustavi();
      await vodja.ustavi();
    });
    await vodja.zacniVoditi(baza);
    vodja.prikazujem(const StanjeSpila(pesem: 'a'));
    vodja.dodajNaslednjo(const Naslednja(pesem: 'b'));
    await _pocakaj(() => oblak.koren['spil'] != null);

    sledilec.sledi(naslovOblaka(_kljuc));
    await _pocakaj(() => sledilec.povezan && sledilec.stanje?.pesem == 'a');
    expect(sledilec.prekInterneta, isTrue);
    expect(sledilec.naslovVodje, 'prek interneta');
    expect(sledilec.naslednje.map((n) => n.pesem), ['b']);

    // Sledilec se predstavi in doda pesem; vodja jo doda v vrsto in jo pošlje nazaj.
    await _pocakaj(() => vodja.povezani.isNotEmpty);
    expect(vodja.povezani.single, contains('(internet)'));
    sledilec.dodajNaslednjo(const Naslednja(pesem: 'a'), naPrvo: true);
    await _pocakaj(() => vodja.naslednje.length == 2 && sledilec.naslednje.length == 2);
    expect(sledilec.naslednje.map((n) => n.pesem), ['a', 'b']);

    // Vodja konča: sledilec ni več povezan.
    await vodja.ustavi();
    await _pocakaj(() => !sledilec.povezan);
  });

  test('mešalka prek interneta: spremembe se zlijejo v celo stanje, merilniki ga ne povozijo', () async {
    final oblak = _Oblak();
    final s = StreznikOblak(oblak, _kljuc);
    await s.zacni(await _baza(), (_) {});
    addTearDown(s.ustavi);
    s.poslji(
      jsonEncode({
        'vrsta': 'mikser',
        'vse': true,
        'n': {'/a': 1, '/b': 2},
        'povezan': false,
      }),
    );
    s.poslji(
      jsonEncode({
        'vrsta': 'mikser',
        'n': {'/b': 3},
        'povezan': true,
      }),
    );
    s.poslji(
      jsonEncode({
        'vrsta': 'mikser',
        'm': {'ch01': 50},
      }),
    );
    await _pocakaj(() {
      final z = (oblak.koren['spil'] as Map?)?[_kljuc]?['zadnje'] as Map?;
      return z?['mikser'] != null && z?['mikserMeri'] != null && (z!['mikser'] as String).contains('"povezan":true');
    });
    final z = ((oblak.koren['spil'] as Map)[_kljuc] as Map)['zadnje'] as Map;
    final m = jsonDecode(z['mikser'] as String) as Map;
    expect(m['vse'], isTrue);
    expect(m['n'], {'/a': 1, '/b': 3});
    expect(m['povezan'], isTrue);
  });

  test('Auto: z vodjo prek interneta se poveže šele, ko ga na WiFi-ju ni', () async {
    final baza = await _baza();
    final oblak = _Oblak();
    final wifi = StreamController<NajdenVodja>.broadcast();
    final cakanje = Spil.cakanjeNaWifi;
    Spil.cakanjeNaWifi = const Duration(milliseconds: 300);
    final vodja = Spil(streznik: _Prazen.new, iskalec: () => const Stream.empty(), oblak: (_) => oblak);
    final naprava = Spil(iskalec: () => wifi.stream, oblak: (_) => oblak)..baza = baza;
    addTearDown(() async {
      Spil.cakanjeNaWifi = cakanje;
      naprava.ponujaj = false;
      await naprava.ustavi();
      await vodja.ustavi();
      await wifi.close();
    });
    await vodja.zacniVoditi(baza);
    naprava.isciVodjoVOzadju();
    // Takoj po začetku iskanja še čaka na WiFi.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(naprava.ponujenVodja.value, isNull);
    // Vodja se oglasi znova (kot vsakih 5 s): zdaj ga ponudi.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await oblak.postavi('spil/$_kljuc/vodja', {
      'ime': 'Tomaž',
      'cas': {'.sv': 'timestamp'},
    });
    await _pocakaj(() => naprava.ponujenVodja.value != null);
    expect(naprava.ponujenVodja.value!.ime, 'Tomaž (prek interneta)');
    expect(jeOblak(naprava.ponujenVodja.value!.ws), isTrue);
    // Auto se poveže sama.
    await _pocakaj(() => naprava.povezan && naprava.prekInterneta);
  });

  test('sledilec prek interneta preizkusi vodjeve naslove na WiFi-ju iz oglasa in preklopi nanje', () async {
    final baza = await _baza();
    final oblak = _Oblak();
    final preverjanje = Spil.preverjanjeLan;
    Spil.preverjanjeLan = const Duration(milliseconds: 100);
    final preverjeni = <String>[];
    final vodja = Spil(streznik: _Prazen.new, iskalec: () => const Stream.empty(), oblak: (_) => oblak);
    final naprava = Spil(
      iskalec: () => const Stream.empty(),
      oblak: (_) => oblak,
      preveri: (a) async {
        preverjeni.add(a);
        return a == 'http://10.0.0.7:8765';
      },
    )..baza = baza;
    addTearDown(() async {
      Spil.preverjanjeLan = preverjanje;
      await naprava.ustavi();
      await vodja.ustavi();
    });
    await vodja.zacniVoditi(baza);
    naprava.samodejnoSledi(zadnji: naslovOblaka(_kljuc));
    await _pocakaj(() => naprava.povezan && naprava.prekInterneta);
    await oblak.postavi('spil/$_kljuc/vodja', {
      'ime': 'Tomaž',
      'cas': {'.sv': 'timestamp'},
      'lan': ['http://10.0.0.8:8765', 'http://10.0.0.7:8765'],
    });
    await _pocakaj(() => !naprava.prekInterneta);
    expect(preverjeni, containsAll(['http://10.0.0.8:8765', 'http://10.0.0.7:8765']));
    expect(naprava.vloga, VlogaSpila.sledilec);
  });

  test('glavno stikalo: izklop pusti napravo samo z vrsto; ob povezavi vpraša, katera vrsta velja', () async {
    final baza = await _baza();
    final oblak = _Oblak();
    final vodja = Spil(streznik: _Prazen.new, iskalec: () => const Stream.empty(), oblak: (_) => oblak);
    final naprava = Spil(iskalec: () => const Stream.empty(), oblak: (_) => oblak)..baza = baza;
    addTearDown(() async {
      await naprava.ustavi();
      await vodja.ustavi();
    });
    await vodja.zacniVoditi(baza);
    vodja.dodajNaslednjo(const Naslednja(pesem: 'a'));
    naprava.sledi(naslovOblaka(_kljuc));
    await _pocakaj(() => naprava.povezan && naprava.naslednje.length == 1);

    // Izklop: naprava je sama, kopija vrste ostane in jo lahko spreminja.
    await naprava.nastaviIzklopljen(true);
    expect(naprava.vloga, VlogaSpila.nic);
    expect(naprava.izklopljen, isTrue);
    expect((await SharedPreferences.getInstance()).getBool(Spil.kljucIzklopa), isTrue);
    expect(naprava.naslednje.map((n) => n.pesem), ['a']);
    naprava.dodajNaslednjo(const Naslednja(pesem: 'b'));
    expect(naprava.naslednje.map((n) => n.pesem), ['a', 'b']);

    // Vklop in povezava: vrsti se razlikujeta, vpraša ta naprava.
    naprava.sledi(naslovOblaka(_kljuc));
    expect(naprava.izklopljen, isFalse);
    await _pocakaj(() => naprava.razlicnaVrsta.value != null);
    expect(naprava.razlicnaVrsta.value!.moja.map((n) => n.pesem), ['a', 'b']);
    expect(naprava.razlicnaVrsta.value!.vodjeva.map((n) => n.pesem), ['a']);
    // Zamenjaj z mojo: vsi dobijo njeno vrsto.
    naprava.obnoviVrsto(naprava.razlicnaVrsta.value!.moja);
    await _pocakaj(() => vodja.naslednje.length == 2);

    // Brez sprememb ne vpraša.
    naprava.razlicnaVrsta.value = null;
    await naprava.nastaviIzklopljen(true);
    naprava.sledi(naslovOblaka(_kljuc));
    await _pocakaj(() => naprava.povezan && naprava.naslednje.length == 2);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(naprava.razlicnaVrsta.value, isNull);
  });
}
