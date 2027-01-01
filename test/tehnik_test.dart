import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spadni_besedila/api.dart';
import 'package:spadni_besedila/baza.dart';
import 'package:spadni_besedila/mikser/mikser.dart';
import 'package:spadni_besedila/nastavitve.dart';
import 'package:spadni_besedila/prijava.dart';
import 'package:spadni_besedila/shramba/shramba.dart';
import 'package:spadni_besedila/spil/spil.dart';
import 'package:spadni_besedila/zasloni/tehnik_zaslon.dart';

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

Future<Baza> _baza(String vloga) async {
  final baza = Baza(shramba: _Pomnilnik());
  await baza.osvezi(
    Api(
      () async => 'z',
      url: 'https://example.com/exec',
      client: MockClient(
        (r) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'vloge': [
                {'Skupina': 's1', 'Vloga': vloga},
              ],
              'tabele': {
                'Pesmi': [
                  {'ID': 'p', 'Koda': 1, 'Naslov': 'A', 'Aktivna': true, 'Skupine': 's1'},
                ],
              },
            }),
          ),
          200,
        ),
      ),
    ),
  );
  return baza;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Nastavitve.aplikacija = Nastavitve();
    Mikser.aplikacija = Mikser()..ustvari = (() => null);
  });

  test('vloga Tonski tehnik', () async {
    expect((await _baza('Tonski tehnik')).jeTonskiTehnik, isTrue);
    expect((await _baza('Urejevalec')).jeTonskiTehnik, isFalse);
  });

  testWidgets('tehnik: mešalka čez cel zaslon brez urejanja zavihkov, pesem, vrsta, omejene nastavitve', (t) async {
    final baza = (await t.runAsync(() => _baza('Tonski tehnik')))!;
    Mikser.aplikacija.jeTehnik = () => baza.jeTonskiTehnik;
    final spil = Spil(iskalec: () => const Stream.empty());
    t.view.physicalSize = const Size(1000, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: TehnikZaslon(baza: baza, prijava: Prijava(), spil: spil),
      ),
    );
    await t.pump();
    expect(find.byKey(const ValueKey('mikser-okno')), findsOneWidget);
    expect(find.byKey(const ValueKey('mikser-nov-pogled')), findsNothing);
    expect(find.text('Iščem vodjo …'), findsOneWidget);
    expect(spil.vloga, VlogaSpila.sledilec);
    // Obračanje drugih tehniku ne premika besedila.
    expect(spil.prezriPomik, 1);
    expect(TehnikZaslon.odprtih, 1);
    // Govori in Poslušaj sta tu (brez vodje onemogočena).
    expect(find.byKey(const ValueKey('govor-govori')), findsOneWidget);
    expect(find.byKey(const ValueKey('govor-poslusaj')), findsOneWidget);
    // Ležeče: orodja in gumba v stolpcu levo, fejderji imajo vso višino.
    expect(find.byKey(const ValueKey('tehnik-stolpec')), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    // Pokončno: orodna vrstica zgoraj, velika gumba pod njo.
    t.view.physicalSize = const Size(420, 860);
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey('tehnik-stolpec')), findsNothing);
    expect(find.byType(AppBar), findsOneWidget);
    expect(
      t.getTopLeft(find.byKey(const ValueKey('govor-govori'))).dy,
      lessThan(t.getTopLeft(find.byKey(const ValueKey('mikser-okno'))).dy),
    );
    t.view.physicalSize = const Size(1000, 800);
    await t.pump();
    await t.tap(find.byKey(const ValueKey('tehnik-vrsta-gumb')));
    await t.pumpAndSettle();
    expect(find.text('V vrsti ni pesmi.'), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tehnik-nastavitve')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tehnik-tema')), findsOneWidget);
    expect(find.text('MIDI'), findsNothing);
    await t.pumpWidget(const SizedBox());
    expect(spil.prezriPomik, 0);
    expect(TehnikZaslon.odprtih, 0);
    await t.runAsync(spil.ustavi);
    await t.pump(const Duration(seconds: 1));
  });
}
