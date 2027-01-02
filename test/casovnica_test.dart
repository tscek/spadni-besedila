import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spadni_besedila/baza.dart';
import 'package:spadni_besedila/casovnica.dart';
import 'package:spadni_besedila/midi/midi.dart';
import 'package:spadni_besedila/midi/prenos.dart';
import 'package:spadni_besedila/midi/ukazi.dart';
import 'package:spadni_besedila/models.dart';
import 'package:spadni_besedila/api.dart';
import 'package:spadni_besedila/nastavitve.dart';
import 'package:spadni_besedila/shramba/shramba.dart';
import 'package:spadni_besedila/uvodi.dart';
import 'package:spadni_besedila/zasloni/casovnica_zavihek.dart';

class _Pomnilnik implements Shramba {
  final _podatki = <String, Object>{};
  @override
  Future<String?> beriBesedilo(String kljuc) async => _podatki[kljuc] as String?;
  @override
  Future<void> pisiBesedilo(String kljuc, String vsebina) async => _podatki[kljuc] = vsebina;
  @override
  Future<Uint8List?> beriBajte(String kljuc) async => _podatki[kljuc] as Uint8List?;
  @override
  Future<void> pisiBajte(String kljuc, Uint8List bajti) async => _podatki[kljuc] = bajti;
  @override
  Future<void> izbrisi(String kljuc) async => _podatki.remove(kljuc);
  @override
  Future<Set<String>> kljuci(String predpona) async => {..._podatki.keys.where((k) => k.startsWith(predpona))};
}

class _Prenos implements MidiPrenos {
  @override
  Future<List<NapravaMidi>> naprave() async => const [];
  @override
  Future<void> zacniIskanje() async {}
  @override
  void ustaviIskanje() {}
  @override
  Future<void> povezi(String id) async {}
  @override
  void prekini(String id) {}
  @override
  void poslji(Uint8List bajti, String id) {}
  @override
  Stream<void> get spremembe => const Stream.empty();
  @override
  Stream<(String, Uint8List)> get prejeto => const Stream.empty();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Nastavitve.aplikacija = Nastavitve();
  });

  test('časovnica: zapis, urejeno po času, dogodki med časoma', () {
    final c = Casovnica.izBesedila('[[5000,"Luči špilej"],[1200,"XR mute 2 on"]]');
    expect(c.dogodki.map((d) => d.ms), [1200, 5000]);
    expect(c.med(1200, 5000).map((d) => d.zapis), ['Luči špilej']);
    expect(Casovnica.izBesedila(c.vBesedilo()).dogodki, c.dogodki);
    expect(Casovnica.izBesedila('nesmisel').prazna, isTrue);
    expect(Casovnica(const []).vBesedilo(), '');
  });

  test('izvajanje ob playbacku: ukazi, ko jih ura preide; pomik nazaj jih ponovi', () {
    final p = Pesem.izVrstice({
      'ID': 'p',
      'Naslov': 'P',
      'Časovnica': '[[1000,"XR mute 2 on"],[3000,"XR mute 2 off"]]',
    });
    final poslano = <String>[];
    Midi.aplikacija = Midi(_Prenos())..xr = (z, _) => poslano.add(z);
    final iz = IzvajanjeCasovnice()
      ..pesem = ((id) => id == 'p' ? p : null)
      ..knjiznica = (() => KnjiznicaMidi())
      ..povezi();
    final pl = Predvajanje.playback;
    pl.igra = 'p';
    pl.pozicija.value = Duration.zero;
    pl.pozicija.value = const Duration(milliseconds: 1100);
    expect(poslano, ['XR mute 2 on']);
    pl.pozicija.value = const Duration(milliseconds: 3200);
    expect(poslano, ['XR mute 2 on', 'XR mute 2 off']);
    pl.pozicija.value = const Duration(milliseconds: 200); // znova od začetka
    pl.pozicija.value = const Duration(milliseconds: 1500);
    expect(poslano.length, 3);
    // Med urejanjem ne izvaja.
    iz.zaustavljeno++;
    pl.pozicija.value = const Duration(milliseconds: 3500);
    expect(poslano.length, 3);
    pl.igra = null;
  });

  testWidgets('zavihek časovnica brez playbacka: štart, dodaj iz hitrih, uredi in izbriši', (t) async {
    final baza = Baza(shramba: _Pomnilnik());
    final p = Pesem.izVrstice({'ID': 'p', 'Naslov': 'P'});
    final casovnica = TextEditingController();
    final casi = TextEditingController();
    final vsebina = TextEditingController(text: 'Prva vrstica\nDruga vrstica');
    Midi.aplikacija = Midi(_Prenos());
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CasovnicaZavihek(
            baza: baza,
            api: Api(() async => 'z', url: 'https://example.com/exec'),
            pesem: p,
            vsebina: vsebina,
            casovnica: casovnica,
            casi: casi,
          ),
        ),
      ),
    );
    await t.pump();
    expect(IzvajanjeCasovnice.aplikacija.zaustavljeno, 1);
    // Vrstice se prelomijo kot na zaslonu pesmi (širina strani 600 brez robov), nato pomanjšajo.
    final vrstica = find.ancestor(of: find.textContaining('Prva vrstica'), matching: find.byType(SizedBox)).first;
    expect(t.getSize(vrstica).width, 568);
    expect(find.ancestor(of: find.textContaining('Prva vrstica'), matching: find.byType(FittedBox)), findsOneWidget);
    // Na pavzi dodan ukaz gre na trenutni čas (0).
    await t.enterText(find.byKey(const ValueKey('casovnica-iskanje')), 'XR mute 2 on');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(Casovnica.izBesedila(casovnica.text).dogodki.single, const DogodekCasovnice(0, 'XR mute 2 on'));
    // 5 s naprej in označi vrstico.
    await t.tap(find.byKey(const ValueKey('casovnica-naprej')));
    await t.pump();
    expect(find.text('0:05,0 ⏱'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('casovnica-oznacuj')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('casovnica-besedilo')));
    await t.pump();
    expect(CasiVrstic.izBesedila(casi.text).casi.first, 5000);
    // Dotik oznake: izbriši.
    await t.tap(find.byKey(const ValueKey('casovnica-nazaj')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('casovnica-dogodek-0')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('casovnica-izbrisi')));
    await t.pumpAndSettle();
    expect(casovnica.text, '');
    await t.pumpWidget(const SizedBox());
    expect(IzvajanjeCasovnice.aplikacija.zaustavljeno, 0);
  });
}
