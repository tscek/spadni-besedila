import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import 'luci.dart';
import 'prenos.dart';
import 'takt.dart';
import 'xy.dart';
import 'ukazi.dart';

/// Izhod, ki ga ta naprava ne pošilja nikamor.
const nePosiljaj = '-';

/// Privzeti izhod brez izbrane naprave gre na vse povezane naprave.
const vsePovezane = '';

class Poslano {
  Poslano(this.cas, this.opis, this.izhod, this.naprave, [this.kanal = 0]);
  final DateTime cas;

  /// MIDI kanal ukaza (za barvno piko).
  final int kanal;
  final String opis;
  final String izhod;

  /// Imena naprav, na katere je ukaz šel (prazno: nikamor).
  final List<String> naprave;
}

/// Vnos v MIDI monitorju: prejet (IN) ali poslan (OUT) ukaz.
class ZapisMonitorja {
  ZapisMonitorja(this.cas, this.vhod, this.opis, [this.naprave = const []]);
  final DateTime cas;
  final bool vhod;
  final String opis;
  final List<String> naprave;
}

/// MIDI na tej napravi: povezane naprave, preslikava izhodov na naprave in pošiljanje.
/// Nastavitve so na vsaki napravi svoje (shared_preferences).
class Midi extends ChangeNotifier {
  Midi(this._prenos);

  static Midi? _aplikacija;
  static Midi get aplikacija => _aplikacija ??= Midi(MidiPrenosNaprave());

  /// Za teste.
  static set aplikacija(Midi m) => _aplikacija = m;

  final MidiPrenos _prenos;

  static const _kljucVklopa = 'midi_vklop';
  static const _kljucIzhodov = 'midi_izhodi';
  static const _kljucNaprav = 'midi_naprave';
  static const _kljucVhoda = 'midi_vhod';
  static const _kljucStikal = 'midi_stikala';
  static const _kljucOdprtja = 'midi_ob_odprtju';
  static const _kljucTyros = 'midi_tyros';
  static const _kljucTakta = 'midi_takt';
  static const _kljucXy = 'midi_xy';
  static const _kljucLuci = 'midi_luci_shranjeni';

  bool vklopljen = false;

  /// Ukazi ob odprtju in zaprtju pesmi (pesmi in splošna makra) s te naprave; privzeto izklopljeno,
  /// da jih ne pošilja vsaka naprava, ampak le tista, ki upravlja MIDI.
  bool obOdprtju = false;

  /// Ob odprtju pesmi pošlji preset za klaviaturo Tyros (stolpec »Povezava Tyros«). Na vsaki napravi posebej,
  /// privzeto izklopljeno.
  bool tyros = false;

  /// Skupne nastavitve Tyrosa (administrator): kanal in ali gre pred programom banka (CC 0).
  ({int kanal, bool banka}) Function() nastavitveTyros = () => (kanal: 1, banka: true);

  /// MIDI clock ali ukaz na dobo v tempu pesmi (pošilja ga naprava, ki pošilja ukaze ob odprtju).
  NastavitveTakta takt = const NastavitveTakta();
  Timer? _taktUra;

  /// XY pad v orodni vrstici (en, skupen za vse pesmi).
  NastavitveXy xy = const NastavitveXy();

  /// Shranjeni položaji luči QLC+ (ukaza »LUCI shrani N« in »LUCI poklici N«).
  final luci = ShranjeneLuci();

  /// iPad na špilu: ukazi gredo vodji, ki jih pošlje na svoje naprave (vrne število ukazov brez naprave).
  Future<int> Function(List<PoslaniUkaz>)? prekoVodje;

  /// Na iPadu prek vodje pošilja vodja: vklopi pošiljanje in ne pošilja ukazov ob odprtju pesmi (to naredi vodja).
  void posiljajPrekoVodje(Future<int> Function(List<PoslaniUkaz>) vodja) {
    prekoVodje = vodja;
    vklopljen = true;
    notifyListeners();
  }

  /// Logični izhod → ime naprave ([vsePovezane] ali [nePosiljaj]).
  Map<String, String> izhodi = {};

  /// Imena naprav, na katere se aplikacija ob zagonu sama poveže.
  Set<String> shranjeneNaprave = {};

  List<NapravaMidi> naprave = [];
  bool iscem = false;
  String? napaka;
  final List<Poslano> dnevnik = [];

  /// Zgodovina prejetih in poslanih ukazov za MIDI monitor (najnovejši prvi).
  final List<ZapisMonitorja> monitor = [];
  static const dolzinaMonitorja = 300;

  void _vMonitor(ZapisMonitorja z) {
    monitor.insert(0, z);
    if (monitor.length > dolzinaMonitorja) monitor.removeRange(dolzinaMonitorja, monitor.length);
  }

  void pocistiMonitor() {
    monitor.clear();
    notifyListeners();
  }

  /// Sprožilec (npr. "CC 1 64") → dejanje (null = še ni izbrano), na vsaki napravi svoje.
  /// Najprej se nauči ali vpiše signal, nato se mu izbere dejanje; isto dejanje ima lahko več stikal.
  Map<String, DejanjeMidi?> stikala = {};

  /// Dejanje → eden od njegovih sprožilcev (za prikaz in stare klice).
  Map<DejanjeMidi, String> get vhod => {for (final e in stikala.entries) ?e.value: e.key};

  /// Dejanje, ki čaka na pritisk stikala (učenje za določeno dejanje).
  DejanjeMidi? ucim;

  /// Učenje novega stikala: naslednji prejeti signal se doda na seznam (dejanje se izbere nato).
  bool ucimStikalo = false;

  /// Nazadnje naučeno ali vpisano stikalo (v nastavitvah je poudarjeno).
  String? zadnjeStikalo;

  /// Števca prejetih in poslanih ukazov za lučki MIDI IN / OUT.
  final aktivnostVhoda = ValueNotifier(0);
  final aktivnostIzhoda = ValueNotifier(0);

  /// Nazadnje prejeti ukaz, za prikaz v nastavitvah.
  String? zadnjePrejeto;

  final List<bool Function(DejanjeMidi)> _prejemniki = [];
  StreamSubscription<(String, Uint8List)>? _vhodNarocnina;

  Pesem? _odprta;

  /// Pesem, ki je odprta na tej napravi (za ukaze ob odprtju in časovnico).
  Pesem? get odprtaPesem => _odprta;
  KnjiznicaMidi? _knjiznicaOdprte;
  bool _nalozeno = false;
  StreamSubscription<void>? _spremembe;

  Future<void> nalozi() async {
    if (_nalozeno) return;
    _nalozeno = true;
    final p = await SharedPreferences.getInstance();
    vklopljen = p.getBool(_kljucVklopa) ?? false;
    obOdprtju = p.getBool(_kljucOdprtja) ?? false;
    tyros = p.getBool(_kljucTyros) ?? false;
    try {
      takt = NastavitveTakta.izJson((jsonDecode(p.getString(_kljucTakta) ?? '{}') as Map).cast<String, dynamic>());
    } catch (_) {
      takt = const NastavitveTakta();
    }
    try {
      xy = NastavitveXy.izJson((jsonDecode(p.getString(_kljucXy) ?? '{}') as Map).cast<String, dynamic>());
    } catch (_) {
      xy = const NastavitveXy();
    }
    try {
      izhodi = (jsonDecode(p.getString(_kljucIzhodov) ?? '{}') as Map).cast<String, String>();
    } catch (_) {
      izhodi = {};
    }
    shranjeneNaprave = (p.getStringList(_kljucNaprav) ?? const []).toSet();
    luci.izJson(p.getString(_kljucLuci));
    try {
      final st = p.getString(_kljucStikal);
      if (st != null) {
        final v = (jsonDecode(st) as Map).cast<String, String>();
        stikala = {for (final e in v.entries) e.key: DejanjeMidi.values.where((d) => d.name == e.value).firstOrNull};
      } else {
        // Prejšnja oblika: dejanje → sprožilec.
        final v = (jsonDecode(p.getString(_kljucVhoda) ?? '{}') as Map).cast<String, String>();
        stikala = {for (final d in DejanjeMidi.values) ?v[d.name]: d};
      }
    } catch (_) {
      stikala = {};
    }
    notifyListeners();
    if (vklopljen) unawaited(_zazeni());
  }

  Future<void> vklopi(bool da) async {
    vklopljen = da;
    (await SharedPreferences.getInstance()).setBool(_kljucVklopa, da);
    notifyListeners();
    if (da) await _zazeni();
  }

  Future<void> nastaviTyros(bool da) async {
    tyros = da;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_kljucTyros, da);
  }

  /// Ukazi Tyros za pesem (prazno, če pesem nima povezave).
  List<PoslaniUkaz> ukaziTyrosZa(Pesem p) {
    final t = p.tyros;
    if (t == null) return const [];
    final n = nastavitveTyros();
    return ukaziTyros(t, kanal: n.kanal, banka: n.banka);
  }

  Future<void> nastaviObOdprtju(bool da) async {
    obOdprtju = da;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_kljucOdprtja, da);
  }

  Future<void> nastaviTakt(NastavitveTakta t) async {
    takt = t;
    notifyListeners();
    try {
      (await SharedPreferences.getInstance()).setString(_kljucTakta, jsonEncode(t.vJson()));
    } catch (_) {}
  }

  /// XY pad je skupen vsem: sprememba (administrator) gre v bazo (nastavi main).
  Future<void> Function(NastavitveXy n)? obSpremembiXy;

  /// Skupni XY pad iz baze.
  void prevzemiXy(NastavitveXy n) {
    if (jsonEncode(n.vJson()) == jsonEncode(xy.vJson())) return;
    xy = n;
    notifyListeners();
  }

  Future<void> nastaviXy(NastavitveXy n) async {
    xy = n;
    notifyListeners();
    await obSpremembiXy?.call(n);
    try {
      (await SharedPreferences.getInstance()).setString(_kljucXy, jsonEncode(n.vJson()));
    } catch (_) {}
  }

  bool get taktTece => _taktUra != null;

  /// Začne pošiljati takt v tempu pesmi (če je vklopljen in ima pesem tempo).
  /// Časovnica pesmi ▶/■ (nožno stikalo); poveže main.
  void Function()? casovnica;

  /// Gobo z obrazom: 'L', 'D' ali 'stop' (gre na napravo s kamero); poveže main.
  void Function(String kaj)? obraz;

  /// Ta naprava je poslala preset luči (gobo z obrazom se takrat izklopi).
  void Function()? obPresetuLuci;

  /// Tempo iz zvoka (AUX), če je v nastavitvah izbran namesto tempa pesmi; poveže main.
  bool Function() tempoIzZvoka = () => false;
  double? Function() tempoZvoka = () => null;

  /// Tempo pesmi ob odprtju (zaznava tempa se prepogne k njemu).
  void Function(num? bpm)? namigTempa;

  void zacniTakt(Pesem p, KnjiznicaMidi k, {@visibleForTesting DateTime Function()? ura}) {
    ustaviTakt();
    final t = takt;
    final bpmPesmi = tempoPesmi(p);
    final izZvoka = tempoIzZvoka();
    namigTempa?.call(bpmPesmi);
    if (t.nacin == NacinTakta.izklop || (bpmPesmi == null && !izZvoka) || !vklopljen || prekoVodje != null) return;
    final ukazi = t.nacin == NacinTakta.ukaz ? k.razsiri(t.ukaz) : const <PoslaniUkaz>[];
    if (t.nacin == NacinTakta.ukaz && ukazi.isEmpty) return;
    // Tempo se bere ob vsakem sporočilu: iz zvoka se lahko med pesmijo spreminja.
    num? bpmZdaj() => (izZvoka ? tempoZvoka() : null) ?? bpmPesmi;
    final vseh = t.sporocil();
    final zdaj = ura ?? DateTime.now;
    final zacetek = zdaj();
    var poslanih = 0;
    double? naslednje; // mikrosekunde od začetka
    void korak() {
      final bpm = bpmZdaj();
      final pretekel = zdaj().difference(zacetek).inMicroseconds.toDouble();
      if (bpm == null) {
        naslednje = null; // še ni tempa (zvok molči): počaka
        return;
      }
      final razmik = t.razmik(bpm);
      naslednje ??= pretekel;
      // Zamujena sporočila (npr. zaspala aplikacija) preskoči, da ne pridejo v kupu.
      if (pretekel - naslednje! > razmik) naslednje = pretekel - razmik;
      while (naslednje! <= pretekel + 1) {
        if (t.nacin == NacinTakta.clock) {
          posljiSurovo(const [0xF8], t.izhod.isEmpty ? privzetiIzhod : t.izhod);
        } else {
          for (final u in ukazi) {
            posljiSurovo(u.ukaz.bajti, u.izhod, konec: u.ukaz.bajtiKonca);
          }
          aktivnostIzhoda.value++;
        }
        poslanih++;
        naslednje = naslednje! + razmik;
        if (vseh != null && poslanih >= vseh) {
          ustaviTakt();
          return;
        }
      }
    }

    korak();
    if (vseh != null && poslanih >= vseh) return;
    _taktUra = Timer.periodic(Duration(milliseconds: t.nacin == NacinTakta.clock ? 2 : 5), (_) => korak());
  }

  void ustaviTakt() {
    _taktUra?.cancel();
    _taktUra = null;
  }

  /// Pošlje bajte na naprave izhoda brez zapisa v dnevnik (takt).
  void posljiSurovo(List<int> bajti, String izhod, {List<int>? konec}) {
    for (final n in napraveZa(izhod)) {
      _prenos.poslji(Uint8List.fromList(bajti), n.id);
      if (konec != null) Timer(const Duration(milliseconds: 50), () => _prenos.poslji(Uint8List.fromList(konec), n.id));
    }
  }

  Future<void> nastaviIzhod(String izhod, String naprava) async {
    izhodi[izhod] = naprava;
    (await SharedPreferences.getInstance()).setString(_kljucIzhodov, jsonEncode(izhodi));
    notifyListeners();
  }

  Future<void> _zazeni() async {
    _spremembe ??= _prenos.spremembe.listen((_) => osveziNaprave());
    _vhodNarocnina ??= _prenos.prejeto.listen((p) => prejeto(p.$2, naprava: p.$1));
    // Bluetooth stikalo, prižgano kasneje: shranjene naprave, ki niso povezane, išče vsakih 30 s.
    _ponovnoIsci ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (!vklopljen || iscem || shranjeneNaprave.isEmpty) return;
      final povezane = naprave.where((n) => n.povezana).map((n) => n.ime).toSet();
      if (shranjeneNaprave.every(povezane.contains)) return;
      unawaited(isci(trajanje: const Duration(seconds: 8)));
    });
    await isci();
  }

  Timer? _ponovnoIsci;

  Future<void> osveziNaprave() async {
    try {
      naprave = await _prenos.naprave();
    } catch (e) {
      napaka = 'Naprav ni mogoče prebrati: $e';
    }
    notifyListeners();
    // Shranjene naprave poveži same, ko se pojavijo.
    for (final n in naprave) {
      if (!n.povezana && shranjeneNaprave.contains(n.ime)) unawaited(_povezi(n));
    }
  }

  final Set<String> _povezujem = {};

  Future<void> _povezi(NapravaMidi n) async {
    if (!_povezujem.add(n.id)) return;
    try {
      await _prenos.povezi(n.id);
    } catch (e) {
      napaka = 'Povezava z ${n.ime} ni uspela: $e';
    } finally {
      _povezujem.remove(n.id);
      await osveziNaprave();
    }
  }

  /// Išče naprave Bluetooth (USB so vidne tudi brez iskanja).
  Future<void> isci({Duration trajanje = const Duration(seconds: 15)}) async {
    if (iscem) return;
    iscem = true;
    napaka = null;
    notifyListeners();
    try {
      await _prenos.zacniIskanje();
      await osveziNaprave();
      await Future<void>.delayed(trajanje);
    } catch (e) {
      napaka = 'Iskanje ni uspelo: $e';
    } finally {
      _prenos.ustaviIskanje();
      iscem = false;
      await osveziNaprave();
    }
  }

  Future<void> povezi(NapravaMidi n, bool da) async {
    if (da) {
      shranjeneNaprave.add(n.ime);
    } else {
      shranjeneNaprave.remove(n.ime);
    }
    (await SharedPreferences.getInstance()).setStringList(_kljucNaprav, shranjeneNaprave.toList());
    if (da) {
      await _povezi(n);
    } else {
      _prenos.prekini(n.id);
      await osveziNaprave();
    }
  }

  /// Dejanju [d] nastavi sprožilec (null odstrani vsa stikala tega dejanja).
  Future<void> nastaviVhod(DejanjeMidi d, String? sprozilec) async {
    if (sprozilec == null) {
      stikala.removeWhere((_, x) => x == d);
    } else {
      stikala[sprozilec] = d;
    }
    await _shraniStikala();
  }

  /// Stikalu (signalu) izbere dejanje; novo stikalo doda na konec seznama.
  Future<void> nastaviStikalo(String sprozilec, DejanjeMidi? d) async {
    stikala[sprozilec] = d;
    zadnjeStikalo = sprozilec;
    await _shraniStikala();
  }

  Future<void> odstraniStikalo(String sprozilec) async {
    stikala.remove(sprozilec);
    await _shraniStikala();
  }

  Future<void> _shraniStikala() async {
    notifyListeners();
    (await SharedPreferences.getInstance()).setString(
      _kljucStikal,
      jsonEncode({for (final e in stikala.entries) e.key: e.value?.name ?? ''}),
    );
  }

  /// Začne ali prekliče učenje: naslednji prejeti ukaz postane sprožilec dejanja.
  void uci(DejanjeMidi? d) {
    ucim = d;
    notifyListeners();
  }

  /// Začne ali prekliče učenje novega stikala.
  void uciStikalo(bool da) {
    ucimStikalo = da;
    notifyListeners();
  }

  /// Nožna stikala s profili (meniji, dolg pritisk …): vrne true, če je ukaz njen; nastavi main.
  bool Function(List<int> bajti, String naprava)? noznoStikalo;

  /// Prejet ukaz z MIDI naprave.
  void prejeto(List<int> bajti, {String naprava = ''}) {
    if (!vklopljen) return;
    aktivnostVhoda.value++;
    if (noznoStikalo?.call(bajti, naprava) ?? false) {
      _vMonitor(
        ZapisMonitorja(
          DateTime.now(),
          true,
          bajti.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' '),
          [naprava],
        ),
      );
      notifyListeners();
      return;
    }
    final s = sprozilecIz(bajti);
    // Spust pedala: samo za »drži za govor« (pri učenju se ne šteje).
    if (s == null && ucim == null && !ucimStikalo) {
      final spust = spustIz(bajti);
      if (spust != null && stikala[spust] == DejanjeMidi.intercomDrzi) intercom?.call(false);
    }
    _vMonitor(
      ZapisMonitorja(
        DateTime.now(),
        true,
        s ?? bajti.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' '),
      ),
    );
    if (s == null) {
      notifyListeners();
      return;
    }
    zadnjePrejeto = s;
    final u = ucim;
    if (u != null) {
      ucim = null;
      nastaviVhod(u, s);
      return;
    }
    if (ucimStikalo) {
      ucimStikalo = false;
      // Že znano stikalo ostane, kot je (samo poudari se).
      nastaviStikalo(s, stikala[s]);
      return;
    }
    notifyListeners();
    if (stikala[s] case final d?) sprozi(d);
  }

  /// Zasloni, ki se odzovejo na dejanja; zadnji dodani ima prednost (je na vrhu).
  void dodajPrejemnika(bool Function(DejanjeMidi) p) => _prejemniki.add(p);
  void odstraniPrejemnika(bool Function(DejanjeMidi) p) => _prejemniki.remove(p);

  /// Pošlje dejanje zaslonom od vrha navzdol, dokler ga kateri ne izvede.
  bool sprozi(DejanjeMidi d) {
    // Intercom deluje na vsakem zaslonu.
    if (intercom != null) {
      switch (d) {
        case DejanjeMidi.intercom:
          intercom!();
          return true;
        case DejanjeMidi.intercomDrzi || DejanjeMidi.intercomVklop:
          intercom!(true);
          return true;
        case DejanjeMidi.intercomIzklop:
          intercom!(false);
          return true;
        default:
      }
    }
    if (d == DejanjeMidi.casovnica && casovnica != null) {
      casovnica!();
      return true;
    }
    if (d == DejanjeMidi.obrazLevi ||
        d == DejanjeMidi.obrazDesni ||
        d == DejanjeMidi.obrazVse ||
        d == DejanjeMidi.obrazIzklop) {
      obraz?.call(switch (d) {
        DejanjeMidi.obrazLevi => 'L',
        DejanjeMidi.obrazDesni => 'D',
        DejanjeMidi.obrazVse => 'V',
        _ => 'stop',
      });
      return obraz != null;
    }
    if ((d == DejanjeMidi.spilej || d == DejanjeMidi.pavza) && runda != null) {
      runda!(d == DejanjeMidi.pavza);
      return true;
    }
    if ((d == DejanjeMidi.glasbaPreklopi || d == DejanjeMidi.glasbaNaslednja) && glasba != null) {
      glasba!(d);
      return true;
    }
    for (final p in _prejemniki.reversed.toList()) {
      if (p(d)) return true;
    }
    return false;
  }

  /// Izhod ukaza luči s to številko CC (iz knjižnice; nastavi main).
  String Function(int cc) izhodLuci = (_) => privzetiIzhod;

  /// Shranjeni položaji luči so skupni (FX v bazi); nastavi main.
  void Function(String json)? obShraniLuci;

  void shraniLuci() {
    final j = luci.vJson();
    unawaited(SharedPreferences.getInstance().then((p) => p.setString(_kljucLuci, j)));
    obShraniLuci?.call(j);
  }

  /// Shranjeni položaji iz baze.
  void prevzemiLuci(String json) {
    if (json.isEmpty || json == luci.vJson()) return;
    luci.izJson(json);
    unawaited(SharedPreferences.getInstance().then((p) => p.setString(_kljucLuci, json)));
  }

  void _posljiSurovoLuci(List<PoslaniUkaz> ukazi) {
    for (final u in ukazi) {
      posljiSurovo(u.ukaz.bajti, u.izhod);
      luci.zabelezi(u);
    }
    if (ukazi.isNotEmpty) aktivnostIzhoda.value++;
  }

  /// Izvede »LUCI vse X Y« ali »LUCI sredina« na tej napravi (pošilja MIDI); false pri drugih ukazih.
  bool izvediLuci(String zapis) {
    final d = zapis.trim().split(RegExp(r'\s+'));
    if (d.length < 2 || d[0].toUpperCase() != 'LUCI') return false;
    switch (d[1].toLowerCase()) {
      case 'vse' when d.length >= 4:
        final x = int.tryParse(d[2]), y = int.tryParse(d[3]);
        if (x == null || y == null) return true;
        final ukazi = luci.ukaziVse(x, y, izhodLuci);
        // Med presetom se center premakne le začasno: pravi center ostane shranjen.
        for (final u in ukazi) {
          posljiSurovo(u.ukaz.bajti, u.izhod);
          if (!luci.presetTece) luci.zabelezi(u);
        }
        aktivnostIzhoda.value++;
        return true;
      case 'sredina':
        _posljiSurovoLuci(luci.ukaziSredina(izhodLuci, vedno: true));
        return true;
    }
    return false;
  }

  /// Povezane naprave, na katere gre logični izhod.
  List<NapravaMidi> napraveZa(String izhod) {
    final povezane = naprave.where((n) => n.povezana).toList();
    var cilj = izhodi[izhod] ?? vsePovezane;
    if (cilj == vsePovezane && izhod != privzetiIzhod) cilj = izhodi[privzetiIzhod] ?? vsePovezane;
    if (cilj == nePosiljaj) return const [];
    if (cilj == vsePovezane) return povezane;
    return povezane.where((n) => n.ime == cilj).toList();
  }

  /// Pošlje ukaze po vrsti; note off za note pride malo kasneje.
  /// Izvede ukaz za mešalko XR18 (nastavi main); [samodejno] ob odprtju in zaprtju pesmi.
  void Function(String zapis, bool samodejno)? xr;

  /// Intercom (nožno stikalo, tipka, gesta): brez argumenta preklop, true vklop, false izklop; nastavi main.
  void Function([bool? na])? intercom;

  /// ŠPILEJ!! (false) ali PAVZA (true), kot gumb v oknu runde; nastavi main.
  void Function(bool pavzo)? runda;

  /// Glasba ▶/❚❚ in naslednja pesem; nastavi main.
  void Function(DejanjeMidi)? glasba;

  Future<int> poslji(List<PoslaniUkaz> ukazi, {KnjiznicaMidi? knjiznica, bool samodejno = false}) async {
    // Ukazi za mešalko gredo prek OSC (tudi brez MIDI); iPad jih pošlje vodji skupaj z MIDI.
    if (prekoVodje == null && ukazi.any((u) => u.ukaz.xr != null)) {
      for (final u in ukazi.where((u) => u.ukaz.xr != null)) {
        if (izvediLuci(u.ukaz.xr!)) {
          _zapisi(u, knjiznica, const ['luči']);
          continue;
        }
        if (ShranjeneLuci.razcleni(u.ukaz.xr!) case (final shrani, final mesto)) {
          if (shrani) {
            final del = ShranjeneLuci.delShranjevanja(u.ukaz.xr!);
            luci.shrani(mesto, cc: del.cc, skupine: del.skupine);
            shraniLuci();
            _zapisi(u, knjiznica, const ['luči']);
          } else {
            await poslji(luci.ukaziZa(mesto), knjiznica: knjiznica, samodejno: samodejno);
          }
          continue;
        }
        xr?.call(u.ukaz.xr!, samodejno);
        _zapisi(u, knjiznica, const ['mešalka']);
      }
      ukazi = [
        for (final u in ukazi)
          if (u.ukaz.xr == null) u,
      ];
      notifyListeners();
    }
    if (!vklopljen || ukazi.isEmpty) return ukazi.length;
    if (prekoVodje case final vodja?) return _posljiVodji(vodja, ukazi, knjiznica);
    var brezNaprave = 0;
    for (final u in ukazi) {
      final cilji = napraveZa(u.izhod);
      if (cilji.isEmpty) brezNaprave++;
      for (final n in cilji) {
        _prenos.poslji(Uint8List.fromList(u.ukaz.bajti), n.id);
        if (u.ukaz.bajtiKonca case final konec?) {
          Timer(const Duration(milliseconds: 100), () => _prenos.poslji(Uint8List.fromList(konec), n.id));
        }
      }
      luci.zabelezi(u);
      if (ShranjeneLuci.jePreset(u)) {
        obPresetuLuci?.call();
        // Gumb Vse je med presetom premaknil center: nov preset gre spet okoli pravega centra.
        if (luci.centerPremaknjen) _posljiSurovoLuci(luci.ukaziSredina(izhodLuci));
      }
      _zapisi(u, knjiznica, [for (final n in cilji) n.ime]);
      // Majhen presledek, da naprave Bluetooth ne izgubijo ukazov.
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    notifyListeners();
    return brezNaprave;
  }

  Future<int> _posljiVodji(
    Future<int> Function(List<PoslaniUkaz>) vodja,
    List<PoslaniUkaz> ukazi,
    KnjiznicaMidi? knjiznica,
  ) async {
    var brezNaprave = ukazi.length;
    try {
      brezNaprave = await vodja(ukazi);
      napaka = null;
    } catch (e) {
      napaka = 'Vodja ni dosegljiv: $e';
    }
    for (final u in ukazi) {
      _zapisi(u, knjiznica, napaka == null ? const ['vodja'] : const []);
    }
    notifyListeners();
    return brezNaprave;
  }

  void _zapisi(PoslaniUkaz u, KnjiznicaMidi? knjiznica, List<String> naprave) {
    if (naprave.isNotEmpty) aktivnostIzhoda.value++;
    final ime = u.ukaz.ime.isEmpty ? '' : '${u.ukaz.ime}: ';
    dnevnik.insert(
      0,
      Poslano(
        DateTime.now(),
        '$ime${u.ukaz.opis(knjiznica?.imeKanala(u.ukaz.kanal) ?? '')}',
        u.izhod,
        naprave,
        u.ukaz.kanal,
      ),
    );
    if (dnevnik.length > 50) dnevnik.removeRange(50, dnevnik.length);
    _vMonitor(ZapisMonitorja(DateTime.now(), false, dnevnik.first.opis, naprave));
  }

  /// Ukazi z iPada (prek vodje), ki jih vodja pošlje na svoje naprave. Vrne število ukazov brez naprave.
  Future<int> izIpada(List<dynamic> ukazi, KnjiznicaMidi knjiznica) => poslji([
    for (final u in ukazi)
      if (u is Map)
        if (razcleniUkaz(u['zapis']?.toString() ?? '') case final ukaz?)
          PoslaniUkaz(ukaz.kopija(ime: u['ime']?.toString() ?? ''), u['izhod']?.toString() ?? privzetiIzhod),
  ], knjiznica: knjiznica);

  /// Ob odprtju pesmi: najprej ukazi ob zaprtju prejšnje (če še ni zaprta), nato ukazi nove pesmi.
  /// [uvod]: ali gre zraven tudi MIDI za uvod (gumb Uvodi v orodni vrstici).
  Future<void> odprta(Pesem p, KnjiznicaMidi k, {bool uvod = true}) async {
    if (_odprta?.id == p.id || prekoVodje != null) return;
    final prejsnja = _odprta;
    final prejsnjaKnjiznica = _knjiznicaOdprte;
    _odprta = p;
    _knjiznicaOdprte = k;
    if (!obOdprtju) {
      if (tyros) await poslji(ukaziTyrosZa(p), knjiznica: k);
      return;
    }
    ustaviTakt();
    if (prejsnja != null) {
      await poslji(prejsnjaKnjiznica!.obZaprtju(prejsnja), knjiznica: prejsnjaKnjiznica, samodejno: true);
    }
    await poslji([...k.obOdprtju(p, uvod: uvod), if (tyros) ...ukaziTyrosZa(p)], knjiznica: k, samodejno: true);
    if (_odprta?.id == p.id) zacniTakt(p, k);
  }

  /// Ob zaprtju pesmi; če je medtem že odprta druga, so ukazi ob zaprtju že poslani.
  Future<void> zaprta(Pesem p) async {
    if (_odprta?.id != p.id) return;
    final k = _knjiznicaOdprte!;
    _odprta = null;
    _knjiznicaOdprte = null;
    ustaviTakt();
    if (obOdprtju) await poslji(k.obZaprtju(p), knjiznica: k, samodejno: true);
  }

  @override
  void dispose() {
    ustaviTakt();
    _ponovnoIsci?.cancel();
    _spremembe?.cancel();
    _vhodNarocnina?.cancel();
    super.dispose();
  }
}

/// Ovije zaslon, ki se odziva na dejanja MIDI (nožno stikalo), dokler je njegov zaslon na vrhu.
class NaMidi extends StatefulWidget {
  const NaMidi({super.key, required this.dejanje, required this.child});

  /// Vrne true, če je dejanje izvedel; sicer ga dobi zaslon pod njim.
  final bool Function(DejanjeMidi) dejanje;
  final Widget child;

  @override
  State<NaMidi> createState() => _NaMidiState();
}

class _NaMidiState extends State<NaMidi> {
  bool _prejmi(DejanjeMidi d) {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    return widget.dejanje(d);
  }

  @override
  void initState() {
    super.initState();
    Midi.aplikacija.dodajPrejemnika(_prejmi);
  }

  @override
  void dispose() {
    Midi.aplikacija.odstraniPrejemnika(_prejmi);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
