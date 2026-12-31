import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spadni_besedila/govor/govor.dart';
import 'package:spadni_besedila/nastavitve.dart';

class _Povezava extends PovezavaGovora {
  _Povezava(this.ime);

  final _zveza = ValueNotifier('povezano');

  @override
  ValueListenable<String> get zveza => _zveza;

  final String ime;
  bool zaprta = false;
  String? odgovor;

  @override
  Future<void> zapri() async => zaprta = true;
}

class _Prenos implements PrenosGovora {
  final povezave = <_Povezava>[];
  String? izhod;
  String? vir;

  @override
  Future<(PovezavaGovora, String)> ponudi(VrstaGovora vrsta, {String mikrofon = ''}) async {
    final p = _Povezava('ponudba-${vrsta.name}');
    povezave.add(p);
    return (p, 'offer:${vrsta.name}');
  }

  @override
  Future<void> odgovor(PovezavaGovora p, String sdp) async => (p as _Povezava).odgovor = sdp;

  @override
  Future<(PovezavaGovora, String)> sprejmi(VrstaGovora vrsta, String ponudba, {String vir = ''}) async {
    this.vir = vir;
    final p = _Povezava('sredisce-${vrsta.name}');
    povezave.add(p);
    return (p, 'answer:$ponudba');
  }

  @override
  Future<void> izberiIzhod(String id) async => izhod = id;

  @override
  Future<List<({String id, String ime})>> naprave(String vrsta) async => const [];
}

Future<void> _malo() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Nastavitve.aplikacija = Nastavitve();
    await Nastavitve.aplikacija.nalozi();
  });

  test('govori: ponudba gre vodji (središču), odgovor nazaj; središče ve, kdo govori; konec zapre', () async {
    final mozno = Govor.sredisceMozno;
    Govor.sredisceMozno = true;
    addTearDown(() => Govor.sredisceMozno = mozno);
    Nastavitve.aplikacija
      ..govorSredisce = true
      ..govorIzhod = 'usb-xr18'
      ..govorVir = 'usb-vhod';
    final prenosVodje = _Prenos();
    final prenosClana = _Prenos();
    final vodja = Govor(prenos: prenosVodje);
    final clan = Govor(prenos: prenosClana)..mojeIme = () => 'Matej';
    vodja.vsem = (j) => clan.odVodje(j);
    clan.vodji = (u) => vodja.odSledilca(u);

    vodja.zacniSredisce();
    await _malo();
    // Izhod se ob zagonu ne odpre (gonilnik bi lahko ustavil zagon), šele ob prvem govoru.
    expect(prenosVodje.izhod, isNull);
    expect(clan.mogoce, isTrue);

    await clan.preklopi(VrstaGovora.govori);
    await _malo();
    expect(prenosVodje.izhod, 'usb-xr18');
    expect((await SharedPreferences.getInstance()).getBool('govor_preizkus'), isNull);
    expect(clan.aktivno, VrstaGovora.govori);
    expect(clan.povezujem, isFalse);
    expect(prenosClana.povezave.single.odgovor, 'answer:offer:govori');
    expect(clan.govorijo, ['Matej']);

    // Preklop na poslušanje: prejšnja povezava se zapre, središče pošilja z izbranega vira.
    await clan.preklopi(VrstaGovora.poslusaj);
    await _malo();
    expect(prenosClana.povezave.first.zaprta, isTrue);
    expect(prenosVodje.povezave.first.zaprta, isTrue);
    expect(prenosVodje.vir, 'usb-vhod');
    expect(clan.govorijo, isEmpty);

    await clan.preklopi(VrstaGovora.poslusaj);
    await _malo();
    expect(clan.aktivno, isNull);
    expect(prenosVodje.povezave.last.zaprta, isTrue);
  });

  test('zveza se ne vzpostavi: član dobi napako in povezava se zapre', () async {
    final mozno = Govor.sredisceMozno;
    Govor.sredisceMozno = true;
    addTearDown(() => Govor.sredisceMozno = mozno);
    Nastavitve.aplikacija.govorSredisce = true;
    final prenosClana = _Prenos();
    final vodja = Govor(prenos: _Prenos());
    final clan = Govor(prenos: prenosClana)..mojeIme = () => 'Matej';
    vodja.vsem = (j) => clan.odVodje(j);
    clan.vodji = (u) => vodja.odSledilca(u);
    vodja.zacniSredisce();
    await _malo();
    await clan.preklopi(VrstaGovora.govori);
    await _malo();
    expect(clan.aktivno, VrstaGovora.govori);
    prenosClana.povezave.single._zveza.value = 'ni zveze';
    await _malo();
    expect(clan.aktivno, isNull);
    expect(clan.napaka, contains('ni vzpostavljena'));
    expect(prenosClana.povezave.single.zaprta, isTrue);
  });

  test('zvočna naprava se je ob odpiranju zataknila: ob naslednjem zagonu sta središče in izhod izklopljena', () async {
    SharedPreferences.setMockInitialValues({'govor_sredisce': true, 'govor_izhod': 'usb-xr18', 'govor_preizkus': true});
    final n = Nastavitve();
    await n.nalozi();
    expect(n.govorSeJeSesul, isTrue);
    expect(n.govorSredisce, isFalse);
    expect(n.govorIzhod, '');
    final n2 = Nastavitve();
    await n2.nalozi();
    expect(n2.govorSeJeSesul, isFalse);
    expect(n2.govorSredisce, isFalse);
  });

  test('vodja brez središča (npr. telefon): član dobi napako, nič ne ostane odprto', () async {
    final mozno = Govor.sredisceMozno;
    Govor.sredisceMozno = false;
    addTearDown(() => Govor.sredisceMozno = mozno);
    final vodja = Govor(prenos: _Prenos());
    final prenosClana = _Prenos();
    final clan = Govor(prenos: prenosClana);
    vodja.vsem = (j) => clan.odVodje(j);
    clan.vodji = (u) => vodja.odSledilca(u);
    vodja.zacniSredisce();
    await _malo();
    expect(clan.mogoce, isFalse);
    await clan.preklopi(VrstaGovora.govori);
    expect(clan.aktivno, isNull);
    expect(clan.napaka, contains('Vodja nima zvoka'));
    expect(prenosClana.povezave, isEmpty);
  });
}
