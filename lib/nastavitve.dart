import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'midi/ukazi.dart';
import 'mikser/idca.dart';
import 'mikser/pogled.dart';
import 'models.dart';

/// Gumbi in prikazi v orodnih vrsticah pri pesmi.
enum Orodje {
  spil('Špil (vloga in povezava)', 'Špil', Mesto.zgoraj),
  bluetooth('Bluetooth (modra, ko je naprava povezana)', 'Bluetooth', Mesto.zgoraj),
  midi('MIDI IN / OUT (pikici zasvetita ob ukazu)', 'MIDI', Mesto.zgoraj),
  runda('Runda in pavza (čas)', 'Runda', Mesto.zgoraj),
  pisava('Gumba za manjšo in večjo pisavo (sicer s ščipom)', 'Pisava', Mesto.skrito),
  pdf('Besedilo / PDF', 'Besedilo / PDF', Mesto.zgoraj),
  uredi('Uredi pesem', 'Uredi', Mesto.skupina),
  ura('Ura', 'Ura', Mesto.skrito),
  uvodi('Uvodi ob odprtju pesmi: MIDI in zvok (vklop in izklop)', 'Uvodi', Mesto.skupina),
  xyPad('FX: zvočni efekti in XY pad', 'FX', Mesto.zgoraj),
  mikser('Mešalka XR18 (fejderji, mute, mix on, AUX)', 'Mešalka', Mesto.zgoraj),
  stikalo('Nožno stikalo (pogled gumbov in menijev)', 'Stikalo', Mesto.zgoraj),
  playback('Playback ▶/■ (če ga ima pesem)', 'Playback', Mesto.skupina),
  youtube('YouTube (če ima pesem povezavo)', 'YouTube', Mesto.skupina);

  const Orodje(this.opis, this.kratko, this.privzeto);
  final String opis;

  /// Kratko ime (pod gumbom v skupini »Več«).
  final String kratko;
  final Mesto privzeto;
}

/// Gumbi desno zgoraj (pred ⋮ oziroma ⌄), katerih vrstni red se ureja; administrator ga pošlje vsem.
enum GumbVrha {
  setliste('Setliste'),
  osvezi('Osveži iz baze'),
  tehnik('Tonski tehnik 🎧'),
  runda('Runda: ŠPILEJ!! / PAVZA'),
  spil('Špil (povezava, sledenje)');

  const GumbVrha(this.ime);
  final String ime;
}

enum Mesto {
  zgoraj('Zgoraj'),
  spodaj('Spodaj'),
  // Skupina: gumb ⌄ skrajno desno zgoraj odpre velike gumbe.
  skupina('V skupini'),
  skrito('Skrito');

  const Mesto(this.ime);
  final String ime;
}

/// Geste na pesmi (za vsako napravo posebej); vsaka sproži isto dejanje kot MIDI ali tipkovnica.
enum Gesta {
  dvaPrsta('Tap z dvema prstoma', DejanjeMidi.iskalnik),
  triPrsti('Tap s tremi prsti', DejanjeMidi.cakalnaVrsta),
  pridrzanjeDvaPrsta('Pridržanje z dvema prstoma', null),
  pridrzanjeTriPrsti('Pridržanje s tremi prsti', DejanjeMidi.intercom),
  leviRob('Tap na levi rob', null),
  desniRob('Tap na desni rob', null);

  const Gesta(this.ime, this.privzeto);
  final String ime;
  final DejanjeMidi? privzeto;
}

/// Tema aplikacije na tej napravi.
enum TemaAplikacije {
  samodejno('Samodejno (kot naprava)'),
  svetla('Svetla'),
  temna('Temna'),
  crna('Črna za oder');

  const TemaAplikacije(this.ime);
  final String ime;
}

/// Barve poudarka teme (ime → barva ARGB).
const barveTeme = <(String, int)>[
  ('Oranžna', 0xFFFFC107),
  ('Modra', 0xFF2196F3),
  ('Zelena', 0xFF4CAF50),
  ('Rdeča', 0xFFF44336),
  ('Vijolična', 0xFF673AB7),
  ('Turkizna', 0xFF009688),
];

/// Usmeritev zaslona na tej napravi (zaklep deluje na Androidu).
enum Usmeritev {
  samodejno('Samodejno'),
  pokoncno('Pokončno'),
  lezece('Ležeče');

  const Usmeritev(this.ime);
  final String ime;
}

/// Kaj je v posameznem delu spodnje vrstice pri pesmi.
enum InfoVrstice {
  nic('Nič'),
  naslov('Naslov'),
  izvajalec('Izvajalec'),
  avtorji('Avtorja glasbe in besedila'),
  tonaliteta('Tonaliteta'),
  harmonika('Harmonika'),
  tonalitetaHarmonika('Tonaliteta in harmonika'),
  vrsta('Vrsta'),
  tempo('Tempo (BPM)'),
  trajanje('Trajanje'),
  ocena('Ocena'),
  status('Status'),
  opombe('Opombe pesmi'),
  naslednja('Naslednja pesem'),
  ura('Ura'),
  runda('Čas runde ali pavze');

  const InfoVrstice(this.ime);
  final String ime;

  /// Daljši podatek, ki v vrstici dobi preostalo širino; kratki (npr. tonaliteta) vzamejo le svojo.
  bool get dolg => switch (this) {
    naslov || izvajalec || avtorji || opombe || naslednja => true,
    _ => false,
  };
}

/// Oblaček na besedilu pesmi: podatek, velikost, barva in kot (zlagajo se navzdol).
@immutable
class Oblacek {
  const Oblacek({required this.vsebina, this.velikost = 1, this.barva, this.levo = false});

  factory Oblacek.izJson(Map<String, dynamic> j) => Oblacek(
    vsebina: InfoVrstice.values.asNameMap()[j['v']] ?? InfoVrstice.tonaliteta,
    velikost: ((j['s'] as num?)?.toInt() ?? 1).clamp(0, 2),
    barva: (j['b'] as num?)?.toInt(),
    levo: j['l'] == true,
  );

  final InfoVrstice vsebina;

  /// 0 majhen, 1 srednji, 2 velik.
  final int velikost;

  /// Ozadje (ARGB); null = barva teme.
  final int? barva;

  /// Levi (sicer desni) zgornji kot.
  final bool levo;

  static const velikosti = ['Majhen', 'Srednji', 'Velik'];

  Map<String, dynamic> vJson() => {'v': vsebina.name, 's': velikost, 'b': ?barva, if (levo) 'l': true};

  Oblacek kopija({InfoVrstice? vsebina, int? velikost, int? Function()? barva, bool? levo}) => Oblacek(
    vsebina: vsebina ?? this.vsebina,
    velikost: velikost ?? this.velikost,
    barva: barva == null ? this.barva : barva(),
    levo: levo ?? this.levo,
  );

  @override
  bool operator ==(Object other) =>
      other is Oblacek &&
      other.vsebina == vsebina &&
      other.velikost == velikost &&
      other.barva == barva &&
      other.levo == levo;

  @override
  int get hashCode => Object.hash(vsebina, velikost, barva, levo);
}

/// Gumb v oknu runde: pavza ali igranje, z napisom, barvo in MIDI ukazom ob kliku.
class GumbRunde {
  const GumbRunde({required this.napis, required this.barva, this.midi = ''});

  final String napis;
  final int barva;

  /// Ukazi ali makri kot pri pesmi (npr. »PC 1 5« ali ime makra), ločeni s ;.
  final String midi;

  GumbRunde kopija({String? napis, int? barva, String? midi}) =>
      GumbRunde(napis: napis ?? this.napis, barva: barva ?? this.barva, midi: midi ?? this.midi);
}

/// Osebne nastavitve na tej napravi (vsak član ima svojo tablico oziroma iPad).
class Nastavitve extends ChangeNotifier {
  static Nastavitve aplikacija = Nastavitve();

  static const _pisava = 'velikost_pisave';
  static const _pdfNajprej = 'pdf_najprej';
  static const _pdfCelZaslon = 'pdf_cel_zaslon';
  static const _akordi = 'akordi';
  static const _skrijIgrane = 'skrij_igrane';
  static const _svetla = 'svetla_tema';
  static const _tema = 'tema';
  static const _barvaTeme = 'barva_teme';
  static const _sledenje = 'samodejno_sledenje';
  static const _nadzornaObPesmi = 'nadzorna_ob_pesmi';
  static const _posiljam = 'posiljam_obracanje';
  static const _sprejemam = 'sprejemam_obracanje';
  static const _rezerva = 'rezervni_vodja';
  static const _utripTempa = 'utrip_tempa';
  static const _zaslon = 'zaslon_prizgan';
  static const _velikostGumbov = 'velikost_gumbov';
  static const _gesta = 'gesta_';
  static const _usmeritev = 'usmeritev';
  static const _uvodi = 'uvodi';
  static const _hraniUvode = 'hrani_uvode';
  static const _predvajajUvode = 'predvajaj_uvode';
  static const _izhodZvoka = 'izhod_zvoka';
  static const _hraniPlayback = 'hrani_playback';
  static const _predvajajPlayback = 'predvajaj_playback';
  static const _izhodPlaybacka = 'izhod_playbacka';
  static const _hraniEfekte = 'hrani_efekte';
  static const _predvajajEfekte = 'predvajaj_efekte';
  static const _fxMidiTu = 'fx_midi_tu';
  static const _govorSredisce = 'govor_sredisce';
  static const _govorIzhod = 'govor_izhod';
  static const _govorVir = 'govor_vir';
  static const _govorMikrofon = 'govor_mikrofon';
  static const _govorPreizkus = 'govor_preizkus';
  static const _mikserIp = 'mikser_ip';
  static const _mikserTu = 'mikser_tu';
  static const _mikserTrakovi = 'mikser_trakovi';
  static const _mikserAux = 'mikser_aux';
  static const _mikserSamoAux = 'mikser_samo_aux';
  static const _mikserSkupine = 'mikser_skupine';
  static const _mikserPrehod = 'mikser_prehod';
  static const _tehnikDo = 'mikser_tehnik_do';
  static const _mikserPogledi = 'mikser_pogledi';
  static const _mikserSirina = 'mikser_sirina';
  static const _intercom = 'mikser_intercom';
  static const _glasbaTu = 'glasba_tu';
  static const _glasbaIzhod = 'glasba_izhod';
  static const _glasbaMono = 'glasba_mono';
  static const _glasbaIzenaci = 'glasba_izenaci';
  static const _glasbaCrossfade = 'glasba_crossfade';
  static const _glasbaFade = 'glasba_fade';
  static const _glasbaPlayliste = 'glasba_playliste';
  static const _glasbaZadnja = 'glasba_zadnja';
  static const _glasbaGlasnost = 'glasba_glasnost';
  static const _izhodEfektov = 'izhod_efektov';
  static const _playbackMedFx = 'playback_med_fx';
  static const _poljaSeznama = 'polja_seznama';
  static const _ikoneSeznama = 'ikone_seznama';
  static const _razvrsti = 'razvrsti';
  static const _padajoce = 'razvrsti_padajoce';
  static const _vrhRed = 'vrh_red';
  static const _minuteOdigrane = 'minute_odigrane';
  static const _spodaj = 'spodnja_vrstica';
  static const _poljaVrste = 'polja_cakalne_vrste';
  static const _zgoraj = 'zgornja_vrstica';
  static const _prelom = 'prelom_vrstic';
  static const _oblacek = 'oblacek_tonalitete';
  static const _oblacki = 'oblacki';
  static const _zasedba = 'zasedba';
  static const _barvaZgoraj = 'barva_zgoraj';
  static const _barvaSpodaj = 'barva_spodaj';
  static const _pogledPrevzet = 'pogled_prevzet';
  static const _poljaIskalnika = 'polja_iskalnika';
  static const _razvrstiIskalnik = 'razvrsti_iskalnik';
  static const _pisavaPesmi = 'pisava_pesmi_';
  static const _razvrstiMape = 'razvrsti_mape_';
  static const _padajoceMape = 'padajoce_mape_';
  static const _runda = 'runda_';

  /// Splošna velikost pisave besedila (pesem ima lahko svojo, glej [pisavaZa]).
  double pisava = 22;

  /// Velikost pisave, ki jo je član nastavil na posamezni pesmi (ščip ali gumba).
  final Map<String, double> pisavePesmi = {};

  double pisavaZa(String pesem) => pisavePesmi[pesem] ?? pisava;

  /// Besedilo se ob večji pisavi prelomi v novo vrstico (sicer je stran širša od zaslona).
  bool prelom = true;

  /// Barvi ozadja vrstice z naslovom zgoraj in spodnje vrstice pri pesmi (ARGB; null = barva teme).
  int? barvaZgoraj;
  int? barvaSpodaj;

  /// Nastavitve pogleda administratorja, ki jih je član že prevzel ali zavrnil (da ga ne sprašuje znova).
  String pogledPrevzet = '';

  Future<void> oznaciPogled(String vsebina) {
    pogledPrevzet = vsebina;
    return _shrani((p) => p.setString(_pogledPrevzet, vsebina));
  }

  /// Izbrana zasedba (ID), če je član v več zasedbah; prikažejo se njene pesmi in setliste.
  String zasedba = '';

  /// Stara nastavitev (samo tonaliteta v oblačku); ob nalaganju postane prvi oblaček.
  bool oblacekTonalitete = false;

  /// Oblački na besedilu pesmi (levo in desno zgoraj, zloženi navzdol).
  List<Oblacek> oblacki = const [];

  /// Pri pesmi z besedilom in PDF-jem najprej pokaži PDF.
  bool pdfNajprej = false;

  /// PDF čez cel zaslon: vrstici se skrijeta (dotik zgornjega roba ju pokaže), spodaj ostane naslednja pesem.
  bool pdfCelZaslon = true;

  /// Akordi nad besedilom (pevci jih lahko skrijejo).
  bool akordi = true;

  /// Iskalnik ob listanju ne kaže že igranih pesmi; z vpisano besedo jih najde.
  bool skrijIgrane = true;
  bool svetlaTema = false;

  /// Tema in barva poudarka (indeks v [barveTeme]).
  TemaAplikacije tema = TemaAplikacije.temna;
  int barvaTeme = 0;

  Future<void> nastaviTemo(TemaAplikacije t) => _nastavi(() {
    tema = t;
    svetlaTema = t == TemaAplikacije.svetla;
  }, (p) => p.setString(_tema, t.name));

  Future<void> nastaviBarvoTeme(int i) =>
      _nastavi(() => barvaTeme = i.clamp(0, barveTeme.length - 1), (p) => p.setInt(_barvaTeme, i));

  /// Sledilec: pesem, ki jo izbere vodja, se odpre sama.
  bool samodejnoSledenje = true;

  /// Ob odprtju pesmi (tudi ob obratu na špilu) se nad besedilom odpre nadzorna plošča.
  bool nadzornaObPesmi = false;

  /// Takt (MIDI clock ali ukaz na dobo) v tempu, zaznanem iz zvoka (AUX prek USB), namesto tempa pesmi.
  bool tempoIzZvoka = false;

  /// Zvočni vhod za tempo (id naprave, prazno = privzeti) in njegovo ime.
  String tempoVhod = '';
  String tempoVhodIme = '';

  /// Kanal vhoda: 0 levi, 1 desni, 2 oba.
  int tempoKanal = 0;

  /// Ta naprava (kamera) vodi gobo luč z obrazom, ko pride ukaz »LUCI obraz L/D«.
  bool kameraGobo = false;

  /// Obrni levo-desno (kamera gleda proti tebi, luč pa od odra).
  bool goboObrniX = false;

  /// Za koliko stopinj obrneš glavo levo ali desno do roba pada (gor-dol 60 % tega).
  double goboRazpon = 25;

  /// Glajenje gibanja gobo z obrazom: 0.05 zelo mehko, 1 brez glajenja.
  double goboGlajenje = 0.3;

  /// Ta naprava (če ji administrator dovoli) odpre pesem vsem; izklopljeno = pesmi odpira le zase.
  bool posiljamObracanje = true;

  /// Sledilec sprejme pesmi, ki jih za vse odprejo drugi sledilci; izklopljeno = sledi samo vodji.
  bool sprejemamObracanje = true;

  /// Rezervni vodja: ko vodja izpade (10 s), ta naprava sama prevzame vodenje z isto čakalno vrsto.
  bool rezervniVodja = false;

  /// Pri podatku »Tempo (BPM)« v vrstici pesmi utripa pika v tempu.
  bool utripTempa = true;

  /// Zaslon se med uporabo aplikacije ne ugasne.
  bool zaslonPrizgan = true;

  /// Dejanje vsake geste (null = nič).
  final Map<Gesta, DejanjeMidi?> geste = {for (final g in Gesta.values) g: g.privzeto};

  /// Velikost gumbov v orodni vrstici (1 = običajni), za lažje tapkanje na špilu.
  double velikostGumbov = 1;

  static final velikostiGumbov = <double, String>{1.0: 'Običajni', 1.25: 'Večji', 1.5: 'Največji'};

  /// Zaklep usmeritve zaslona.
  Usmeritev usmeritev = Usmeritev.samodejno;

  /// Uvodi MIDI se pošiljajo ob odprtju pesmi (gumb Uvodi v orodni vrstici).
  bool uvodi = true;

  /// Zvočni uvodi pesmi se ob osvežitvi prenesejo na napravo (sicer se predvajajo s spleta).
  bool hraniUvode = false;

  /// Ta naprava predvaja zvočne uvode (privzeto le računalnik, da ne igrajo vsi iPadi hkrati).
  bool predvajajUvode = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// Zvočni izhod za uvode (ime naprave; prazno = privzeti izhod sistema).
  String izhodZvoka = '';

  /// Playback pesmi: prenos na napravo, predvajanje na tej napravi in izhod (npr. ozvočenje).
  bool hraniPlayback = false;
  bool predvajajPlayback = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  String izhodPlaybacka = '';

  /// Zvočni efekti (FX panel): prenos na napravo, predvajanje na tej napravi (privzeto PC) in izhod.
  bool hraniEfekte = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool predvajajEfekte = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  String izhodEfektov = '';

  /// Glasnost playbacka pesmi (v %), dokler igra FX na tej napravi (100 = brez utišanja).
  int playbackMedFx = 50;

  /// Na špilu gre ves MIDI s FX (gumbi FX, XY pad in njegovi gumbi) z vseh naprav na to napravo (privzeto PC).
  bool fxMidiTu = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// Govori in Poslušaj gredo prek te naprave (Windows ob mešalki): govor na [govorIzhod], poslušanje z [govorVir].
  bool govorSredisce = false;

  /// Zvočna naprava (ID) za govor v in-ear (npr. USB izhod XR18); prazno = privzeta.
  String govorIzhod = '';

  /// Vhod (ID), ki ga slišijo tisti, ki poslušajo (npr. USB vhod XR18); prazno = privzeti.
  String govorVir = '';

  /// Mikrofon te naprave za Govori; prazno = privzeti.
  String govorMikrofon = '';

  Future<void> nastaviGovorSredisce(bool da) =>
      _nastavi(() => govorSredisce = da, (p) => p.setBool(_govorSredisce, da));
  Future<void> nastaviGovorIzhod(String id) => _nastavi(() => govorIzhod = id, (p) => p.setString(_govorIzhod, id));
  Future<void> nastaviGovorVir(String id) => _nastavi(() => govorVir = id, (p) => p.setString(_govorVir, id));
  Future<void> nastaviGovorMikrofon(String id) =>
      _nastavi(() => govorMikrofon = id, (p) => p.setString(_govorMikrofon, id));

  /// Zvočni gonilnik lahko ob odpiranju naprave obtiči ali sesuje računalnik. Pred tem se zapiše oznaka,
  /// po uspehu izbriše; če ob zagonu še obstaja, se središče in izhod za govor izklopita.
  Future<T> varnoZvok<T>(Future<T> Function() f) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_govorPreizkus, true);
    try {
      return await f();
    } finally {
      await p.remove(_govorPreizkus);
    }
  }

  /// Ob zagonu: zadnje odpiranje zvočne naprave za govor se ni končalo.
  bool govorSeJeSesul = false;

  Future<void> nastaviFxMidiTu(bool da) => _nastavi(() => fxMidiTu = da, (p) => p.setBool(_fxMidiTu, da));

  /// Naslov IP mešalke XR18 (vpiše se na vodji, npr. PC); prazno = brez mešalke.
  String mikserIp = '';

  /// Mešalko upravlja ta naprava, tudi ko na špilu sledi (rezerva); privzeto jo upravlja samo vodja.
  bool mikserTu = false;

  /// Trakovi v oknu mešalke (ID-ji, npr. ch01, fx1); prazno = vsi.
  List<String> mikserTrakovi = const [];

  /// Pogled, ki se odpre v oknu mešalke: 0 = glavni mix (LR), 1–6 = moj AUX (in-ear).
  int mikserAux = 0;

  /// V oknu mešalke samo moj AUX (brez izbire LR in drugih AUX-ov).
  bool mikserSamoAux = false;

  /// Virtualni DCA-ji (na napravi, ki upravlja mešalko).
  List<Idca> mikserSkupine = const [];

  /// Čas prehoda fejderjev in iDCA v ukazih XR (ms); 0 = takoj.
  int mikserPrehod = 1000;

  /// Do kdaj sme tonski tehnik urejati mizo (ms od 1970; 0 = ne sme). Velja na vodji.
  int mikserTehnikDo = 0;

  /// Zavihki v oknu mešalke (LR, AUX 1–6 in svoji), vsak s trakovi v svojem vrstnem redu.
  List<PogledMikserja> mikserPogledi = PogledMikserja.privzeti();

  /// Širina trakov v oknu mešalke: 0 = običajna, -1 = vsi na zaslon (fit), N = N trakov na zaslon.
  int mikserSirina = 0;

  Future<void> nastaviMikserPoglede(List<PogledMikserja> v) => _nastavi(
    () => mikserPogledi = List.unmodifiable(v),
    (p) => p.setString(_mikserPogledi, jsonEncode([for (final x in v) x.vJson()])),
  );
  Future<void> nastaviMikserSirino(int v) => _nastavi(() => mikserSirina = v, (p) => p.setInt(_mikserSirina, v));

  /// Ukazi XR (ali makri) za moj intercom: ob vklopu se izvedejo, ob izklopu se vrednosti vrnejo.
  String intercomUkazi = '';

  /// Ta naprava predvaja glasbo med pavzami (privzeto računalnik); druge jo upravljajo.
  bool glasbaTu = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// Zvočni izhod za glasbo (npr. USB mešalke); prazno = privzeti.
  String glasbaIzhod = '';

  /// Levi in desni kanal združena (glasba gre v en kanal mešalke).
  bool glasbaMono = true;

  /// Samodejno izenačena glasnost pesmi.
  bool glasbaIzenaci = true;

  /// Privzeti crossfade v sekundah.
  int glasbaCrossfade = 6;

  /// Fade in ob predvajaj in fade out ob pavzi (ms); v ukazu izjema, npr. »GLASBA pavza 0s«.
  int glasbaFade = 2000;

  /// Playliste (JSON), zadnja izbrana in običajna glasnost (0–1).
  String glasbaPlayliste = '[]';
  String glasbaZadnja = '';
  double glasbaGlasnost = 0.8;

  Future<void> nastaviGlasbaTu(bool v) => _nastavi(() => glasbaTu = v, (p) => p.setBool(_glasbaTu, v));
  Future<void> nastaviGlasbaIzhod(String v) => _nastavi(() => glasbaIzhod = v, (p) => p.setString(_glasbaIzhod, v));
  Future<void> nastaviGlasbaMono(bool v) => _nastavi(() => glasbaMono = v, (p) => p.setBool(_glasbaMono, v));
  Future<void> nastaviGlasbaIzenaci(bool v) => _nastavi(() => glasbaIzenaci = v, (p) => p.setBool(_glasbaIzenaci, v));
  Future<void> nastaviGlasbaCrossfade(int s) =>
      _nastavi(() => glasbaCrossfade = s.clamp(0, 20), (p) => p.setInt(_glasbaCrossfade, s));
  Future<void> nastaviGlasbaFade(int ms) =>
      _nastavi(() => glasbaFade = ms.clamp(0, 10000), (p) => p.setInt(_glasbaFade, ms));
  Future<void> nastaviGlasbaPlayliste(String json) =>
      _nastavi(() => glasbaPlayliste = json, (p) => p.setString(_glasbaPlayliste, json));
  Future<void> nastaviGlasbaZadnjo(String id) =>
      _nastavi(() => glasbaZadnja = id, (p) => p.setString(_glasbaZadnja, id));
  Future<void> nastaviGlasbaGlasnost(double g) =>
      _nastavi(() => glasbaGlasnost = g.clamp(0.0, 1.0), (p) => p.setDouble(_glasbaGlasnost, g));

  Future<void> nastaviMikserTehnikDo(int ms) => _nastavi(() => mikserTehnikDo = ms, (p) => p.setInt(_tehnikDo, ms));
  Future<void> nastaviMikserPrehod(int ms) =>
      _nastavi(() => mikserPrehod = ms.clamp(0, 10000), (p) => p.setInt(_mikserPrehod, ms));
  Future<void> nastaviIntercomUkazi(String v) =>
      _nastavi(() => intercomUkazi = v.trim(), (p) => p.setString(_intercom, v.trim()));

  Future<void> nastaviMikserIp(String v) =>
      _nastavi(() => mikserIp = v.trim(), (p) => p.setString(_mikserIp, v.trim()));
  Future<void> nastaviMikserTu(bool da) => _nastavi(() => mikserTu = da, (p) => p.setBool(_mikserTu, da));
  Future<void> nastaviMikserTrakove(List<String> v) =>
      _nastavi(() => mikserTrakovi = List.unmodifiable(v), (p) => p.setStringList(_mikserTrakovi, v));
  Future<void> nastaviMikserAux(int v) => _nastavi(() => mikserAux = v.clamp(0, 6), (p) => p.setInt(_mikserAux, v));
  Future<void> nastaviMikserSamoAux(bool da) =>
      _nastavi(() => mikserSamoAux = da, (p) => p.setBool(_mikserSamoAux, da));
  Future<void> nastaviMikserSkupine(List<Idca> v) => _nastavi(
    () => mikserSkupine = List.unmodifiable(v),
    (p) => p.setString(_mikserSkupine, jsonEncode([for (final s in v) s.vJson()])),
  );

  Future<void> nastaviHraniEfekte(bool da) => _nastavi(() => hraniEfekte = da, (p) => p.setBool(_hraniEfekte, da));
  Future<void> nastaviPredvajajEfekte(bool da) =>
      _nastavi(() => predvajajEfekte = da, (p) => p.setBool(_predvajajEfekte, da));
  Future<void> nastaviPlaybackMedFx(int v) =>
      _nastavi(() => playbackMedFx = v.clamp(0, 100), (p) => p.setInt(_playbackMedFx, v.clamp(0, 100)));
  Future<void> nastaviIzhodEfektov(String id) =>
      _nastavi(() => izhodEfektov = id, (p) => p.setString(_izhodEfektov, id));

  bool hrani(VrstaZvoka v) => v == VrstaZvoka.playback ? hraniPlayback : hraniUvode;
  bool predvajaj(VrstaZvoka v) => v == VrstaZvoka.playback ? predvajajPlayback : predvajajUvode;
  String izhod(VrstaZvoka v) => v == VrstaZvoka.playback ? izhodPlaybacka : izhodZvoka;

  Future<void> nastaviHrani(VrstaZvoka v, bool da) => v == VrstaZvoka.playback
      ? _nastavi(() => hraniPlayback = da, (p) => p.setBool(_hraniPlayback, da))
      : nastaviHraniUvode(da);
  Future<void> nastaviPredvajaj(VrstaZvoka v, bool da) => v == VrstaZvoka.playback
      ? _nastavi(() => predvajajPlayback = da, (p) => p.setBool(_predvajajPlayback, da))
      : nastaviPredvajajUvode(da);
  Future<void> nastaviIzhod(VrstaZvoka v, String id) => v == VrstaZvoka.playback
      ? _nastavi(() => izhodPlaybacka = id, (p) => p.setString(_izhodPlaybacka, id))
      : nastaviIzhodZvoka(id);

  Future<void> _nastavi(void Function() v, void Function(SharedPreferences) zapis) {
    v();
    return _shrani(zapis);
  }

  /// Podatki v vrstici seznama pesmi (naslov je vedno).
  List<PoljePesmi> poljaSeznama = const [PoljePesmi.izvajalec, PoljePesmi.tonaliteta];

  /// Ikoni besedila in PDF-ja v vrstici seznama.
  bool ikoneSeznama = true;

  /// Privzeto razvrščanje seznama; vsaka mapa si zapomni svoje ([razvrscanjeMape]).
  PoljePesmi razvrsti = PoljePesmi.koda;
  bool padajoce = false;
  final Map<String, (PoljePesmi, bool)> _razvrscanjeMap = {};

  (PoljePesmi, bool) razvrscanjeMape(String mapa) => _razvrscanjeMap[mapa] ?? (razvrsti, padajoce);

  /// Podatki pod naslovom v iskalniku pesmi.
  List<PoljePesmi> poljaIskalnika = const [PoljePesmi.izvajalec, PoljePesmi.tonaliteta];

  /// Razvrščanje v iskalniku; null = kot v mapi.
  PoljePesmi? razvrstiIskalnik;

  /// Po koliko minutah odprte pesmi se ta označi kot odigrana (0 = nikoli).
  int minuteOdigrane = 2;

  /// Levi, srednji in desni del spodnje vrstice pri pesmi.
  List<InfoVrstice> spodaj = const [InfoVrstice.tonalitetaHarmonika, InfoVrstice.naslednja, InfoVrstice.ura];

  /// Vrstica pod orodno vrstico pri pesmi (trije deli kot spodaj).
  List<InfoVrstice> zgoraj = const [InfoVrstice.naslov, InfoVrstice.tonaliteta, InfoVrstice.nic];

  /// Podatki pesmi v napisu čakalne vrste.
  List<PoljePesmi> poljaVrste = const [PoljePesmi.naslov, PoljePesmi.tonaliteta, PoljePesmi.harmonika];

  GumbRunde pavza = const GumbRunde(napis: 'PAVZA', barva: 0xFFD32F2F);
  GumbRunde igranje = const GumbRunde(napis: 'ŠPILEJ!!', barva: 0xFF2E7D32);

  /// Vrstni red gumbov desno zgoraj (seznam in pesem).
  List<GumbVrha> vrhRed = GumbVrha.values;

  /// Gumbi v nastavljenem vrstnem redu (le tisti, ki jih zaslon ima).
  List<T> poVrstnemRedu<T>(Map<GumbVrha, T> gumbi) => [for (final g in vrhRed) ?gumbi[g]];

  Future<void> nastaviVrhRed(List<GumbVrha> red) {
    vrhRed = List.unmodifiable(red);
    return _shrani((p) => p.setStringList(_vrhRed, [for (final g in red) g.name]));
  }

  /// Kje je posamezno orodje pri pesmi.
  final Map<Orodje, Mesto> orodja = {for (final o in Orodje.values) o: o.privzeto};

  Mesto mesto(Orodje o) => orodja[o] ?? o.privzeto;

  /// Orodja na [m] v vrstnem redu.
  List<Orodje> orodjaNa(Mesto m) => [
    for (final o in Orodje.values)
      if (mesto(o) == m) o,
  ];

  Future<void> nalozi() async {
    final p = await SharedPreferences.getInstance();
    // Privzete vrednosti za ključe, ki jih ni (npr. po prevzemu nastavitev administratorja).
    final d = Nastavitve();
    for (final o in Orodje.values) {
      orodja[o] = Mesto.values.asNameMap()[p.getString('orodje_${o.name}')] ?? o.privzeto;
    }
    pisava = p.getDouble(_pisava) ?? d.pisava;
    final red = [for (final ime in p.getStringList(_vrhRed) ?? const <String>[]) ?GumbVrha.values.asNameMap()[ime]];
    vrhRed = List.unmodifiable([...red, ...GumbVrha.values.where((g) => !red.contains(g))]);
    pdfNajprej = p.getBool(_pdfNajprej) ?? d.pdfNajprej;
    pdfCelZaslon = p.getBool(_pdfCelZaslon) ?? d.pdfCelZaslon;
    akordi = p.getBool(_akordi) ?? d.akordi;
    skrijIgrane = p.getBool(_skrijIgrane) ?? d.skrijIgrane;
    svetlaTema = p.getBool(_svetla) ?? d.svetlaTema;
    tema =
        TemaAplikacije.values.where((t) => t.name == p.getString(_tema)).firstOrNull ??
        (svetlaTema ? TemaAplikacije.svetla : TemaAplikacije.temna);
    barvaTeme = (p.getInt(_barvaTeme) ?? 0).clamp(0, barveTeme.length - 1);
    samodejnoSledenje = p.getBool(_sledenje) ?? d.samodejnoSledenje;
    nadzornaObPesmi = p.getBool(_nadzornaObPesmi) ?? d.nadzornaObPesmi;
    tempoIzZvoka = p.getBool('tempo_zvok') ?? false;
    tempoVhod = p.getString('tempo_vhod') ?? '';
    tempoVhodIme = p.getString('tempo_vhod_ime') ?? '';
    tempoKanal = (p.getInt('tempo_kanal') ?? 0).clamp(0, 2);
    kameraGobo = p.getBool('kamera_gobo') ?? false;
    goboObrniX = p.getBool('gobo_obrni_x') ?? false;
    goboRazpon = (p.getDouble('gobo_razpon') ?? 25).clamp(8, 45).toDouble();
    goboGlajenje = (p.getDouble('gobo_glajenje') ?? 0.3).clamp(0.05, 1).toDouble();
    posiljamObracanje = p.getBool(_posiljam) ?? d.posiljamObracanje;
    sprejemamObracanje = p.getBool(_sprejemam) ?? d.sprejemamObracanje;
    rezervniVodja = p.getBool(_rezerva) ?? d.rezervniVodja;
    utripTempa = p.getBool(_utripTempa) ?? d.utripTempa;
    zaslonPrizgan = p.getBool(_zaslon) ?? d.zaslonPrizgan;
    for (final g in Gesta.values) {
      final v = p.getString('$_gesta${g.name}');
      geste[g] = v == null ? g.privzeto : DejanjeMidi.values.where((d) => d.name == v).firstOrNull;
    }
    velikostGumbov = switch (p.getDouble(_velikostGumbov)) {
      final v? when velikostiGumbov.containsKey(v) => v,
      _ => d.velikostGumbov,
    };
    usmeritev = Usmeritev.values.asNameMap()[p.getString(_usmeritev)] ?? d.usmeritev;
    uvodi = p.getBool(_uvodi) ?? d.uvodi;
    hraniUvode = p.getBool(_hraniUvode) ?? d.hraniUvode;
    predvajajUvode = p.getBool(_predvajajUvode) ?? d.predvajajUvode;
    izhodZvoka = p.getString(_izhodZvoka) ?? d.izhodZvoka;
    hraniPlayback = p.getBool(_hraniPlayback) ?? d.hraniPlayback;
    predvajajPlayback = p.getBool(_predvajajPlayback) ?? d.predvajajPlayback;
    izhodPlaybacka = p.getString(_izhodPlaybacka) ?? d.izhodPlaybacka;
    hraniEfekte = p.getBool(_hraniEfekte) ?? d.hraniEfekte;
    predvajajEfekte = p.getBool(_predvajajEfekte) ?? d.predvajajEfekte;
    fxMidiTu = p.getBool(_fxMidiTu) ?? d.fxMidiTu;
    govorSredisce = p.getBool(_govorSredisce) ?? d.govorSredisce;
    govorIzhod = p.getString(_govorIzhod) ?? '';
    govorVir = p.getString(_govorVir) ?? '';
    govorMikrofon = p.getString(_govorMikrofon) ?? '';
    if (p.getBool(_govorPreizkus) ?? false) {
      govorSeJeSesul = true;
      govorSredisce = false;
      govorIzhod = '';
      await p.setBool(_govorSredisce, false);
      await p.setString(_govorIzhod, '');
      await p.remove(_govorPreizkus);
    }
    mikserIp = p.getString(_mikserIp) ?? d.mikserIp;
    mikserTu = p.getBool(_mikserTu) ?? d.mikserTu;
    mikserTrakovi = p.getStringList(_mikserTrakovi) ?? d.mikserTrakovi;
    mikserAux = (p.getInt(_mikserAux) ?? d.mikserAux).clamp(0, 6);
    mikserSamoAux = p.getBool(_mikserSamoAux) ?? d.mikserSamoAux;
    mikserPrehod = (p.getInt(_mikserPrehod) ?? d.mikserPrehod).clamp(0, 10000);
    mikserTehnikDo = p.getInt(_tehnikDo) ?? 0;
    intercomUkazi = p.getString(_intercom) ?? d.intercomUkazi;
    glasbaTu = p.getBool(_glasbaTu) ?? d.glasbaTu;
    glasbaIzhod = p.getString(_glasbaIzhod) ?? d.glasbaIzhod;
    glasbaMono = p.getBool(_glasbaMono) ?? d.glasbaMono;
    glasbaIzenaci = p.getBool(_glasbaIzenaci) ?? d.glasbaIzenaci;
    glasbaCrossfade = (p.getInt(_glasbaCrossfade) ?? d.glasbaCrossfade).clamp(0, 20);
    glasbaFade = (p.getInt(_glasbaFade) ?? d.glasbaFade).clamp(0, 10000);
    glasbaPlayliste = p.getString(_glasbaPlayliste) ?? d.glasbaPlayliste;
    glasbaZadnja = p.getString(_glasbaZadnja) ?? d.glasbaZadnja;
    glasbaGlasnost = (p.getDouble(_glasbaGlasnost) ?? d.glasbaGlasnost).clamp(0.0, 1.0);
    try {
      mikserSkupine = [
        for (final s in jsonDecode(p.getString(_mikserSkupine) ?? '[]') as List)
          if (s is Map) Idca.izJson(s.cast<String, dynamic>()),
      ];
    } catch (_) {
      mikserSkupine = const [];
    }
    mikserSirina = p.getInt(_mikserSirina) ?? d.mikserSirina;
    final pogledi = p.getString(_mikserPogledi);
    List<PogledMikserja>? prebrani;
    try {
      if (pogledi != null) {
        prebrani = [
          for (final x in jsonDecode(pogledi) as List)
            if (x is Map) PogledMikserja.izJson(x.cast<String, dynamic>()),
        ];
      }
    } catch (_) {
      prebrani = null;
    }
    mikserPogledi =
        prebrani ??
        PogledMikserja.privzeti(
          izbrani: mikserTrakovi,
          skupine: mikserSkupine,
          mojAux: mikserAux,
          samoMoj: mikserSamoAux,
        );
    izhodEfektov = p.getString(_izhodEfektov) ?? d.izhodEfektov;
    playbackMedFx = (p.getInt(_playbackMedFx) ?? d.playbackMedFx).clamp(0, 100);
    List<T>? seznam<T extends Enum>(String kljuc, List<T> vrednosti) {
      final s = p.getStringList(kljuc);
      if (s == null) return null;
      final imena = vrednosti.asNameMap();
      return [for (final x in s) ?imena[x]];
    }

    poljaSeznama = seznam(_poljaSeznama, PoljePesmi.values) ?? d.poljaSeznama;
    ikoneSeznama = p.getBool(_ikoneSeznama) ?? d.ikoneSeznama;
    razvrsti = PoljePesmi.values.asNameMap()[p.getString(_razvrsti)] ?? d.razvrsti;
    padajoce = p.getBool(_padajoce) ?? d.padajoce;
    _razvrscanjeMap.clear();
    pisavePesmi.clear();
    for (final k in p.getKeys()) {
      if (k.startsWith(_razvrstiMape)) {
        final mapa = k.substring(_razvrstiMape.length);
        final polje = PoljePesmi.values.asNameMap()[p.getString(k)];
        if (polje != null) _razvrscanjeMap[mapa] = (polje, p.getBool('$_padajoceMape$mapa') ?? false);
      }
      if (k.startsWith(_pisavaPesmi)) {
        final v = p.getDouble(k);
        if (v != null) pisavePesmi[k.substring(_pisavaPesmi.length)] = v;
      }
    }
    prelom = p.getBool(_prelom) ?? d.prelom;
    oblacekTonalitete = p.getBool(_oblacek) ?? d.oblacekTonalitete;
    final ob = p.getString(_oblacki);
    oblacki = ob == null
        ? (oblacekTonalitete ? const [Oblacek(vsebina: InfoVrstice.tonaliteta)] : const [])
        : [
            for (final o in (jsonDecode(ob) as List? ?? const []))
              if (o is Map) Oblacek.izJson(o.cast<String, dynamic>()),
          ];
    zasedba = p.getString(_zasedba) ?? d.zasedba;
    pogledPrevzet = p.getString(_pogledPrevzet) ?? '';
    barvaZgoraj = p.getInt(_barvaZgoraj);
    barvaSpodaj = p.getInt(_barvaSpodaj);
    poljaIskalnika = seznam(_poljaIskalnika, PoljePesmi.values) ?? d.poljaIskalnika;
    razvrstiIskalnik = PoljePesmi.values.asNameMap()[p.getString(_razvrstiIskalnik)];
    final zg = seznam(_zgoraj, InfoVrstice.values);
    zgoraj = zg != null && zg.length == 3 ? zg : d.zgoraj;
    minuteOdigrane = p.getInt(_minuteOdigrane) ?? d.minuteOdigrane;
    final sp = seznam(_spodaj, InfoVrstice.values);
    spodaj = sp != null && sp.length == 3 ? sp : d.spodaj;
    poljaVrste = seznam(_poljaVrste, PoljePesmi.values) ?? d.poljaVrste;
    GumbRunde gumb(String k, GumbRunde g) => GumbRunde(
      napis: p.getString('$_runda${k}_napis') ?? g.napis,
      barva: p.getInt('$_runda${k}_barva') ?? g.barva,
      midi: p.getString('$_runda${k}_midi') ?? g.midi,
    );
    pavza = gumb('pavza', d.pavza);
    igranje = gumb('igranje', d.igranje);
    notifyListeners();
  }

  /// Nastavitve pogleda, ki jih administrator lahko pošlje vsem (brez povečav pesmi, zasedbe ipd.).
  static bool _kljucPogleda(String k) =>
      const {
        _pisava, _pdfNajprej, _pdfCelZaslon, _akordi, _svetla, _poljaSeznama, _ikoneSeznama, _razvrsti, _padajoce, //
        _minuteOdigrane, _spodaj, _poljaVrste, _zgoraj, _prelom, _oblacek, _oblacki, _barvaZgoraj, _barvaSpodaj,
        _poljaIskalnika, _razvrstiIskalnik, _vrhRed,
      }.contains(k) ||
      k.startsWith('orodje_') ||
      k.startsWith(_runda) ||
      k.startsWith(_razvrstiMape) ||
      k.startsWith(_padajoceMape);

  /// Nastavitve pogleda te naprave kot JSON (ključi, ki niso shranjeni, imajo privzeto vrednost).
  Future<String> izvoziPogled() async {
    final p = await SharedPreferences.getInstance();
    return jsonEncode({
      for (final k in p.getKeys())
        if (_kljucPogleda(k)) k: p.get(k),
    });
  }

  /// Prevzame nastavitve pogleda (npr. od administratorja); ostale osebne nastavitve ostanejo.
  Future<void> uvoziPogled(String json) async {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().where(_kljucPogleda).toList()) {
      await p.remove(k);
    }
    for (final MapEntry(:key, :value) in j.entries) {
      if (!_kljucPogleda(key)) continue;
      switch (value) {
        // Splet v JSON-u zapiše 22.0 kot 22.
        case final num v when key == _pisava:
          await p.setDouble(key, v.toDouble());
        case final bool v:
          await p.setBool(key, v);
        case final int v:
          await p.setInt(key, v);
        case final double v:
          await p.setDouble(key, v);
        case final String v:
          await p.setString(key, v);
        case final List<dynamic> v:
          await p.setStringList(key, [for (final x in v) '$x']);
      }
    }
    await nalozi();
  }

  Future<void> _shrani(void Function(SharedPreferences p) zapisi) async {
    notifyListeners();
    zapisi(await SharedPreferences.getInstance());
  }

  Future<void> nastaviPisavo(double v) {
    pisava = v.clamp(12, 64);
    return _shrani((p) => p.setDouble(_pisava, pisava));
  }

  /// Pisava ene pesmi; null pomeni splošno.
  Future<void> nastaviPisavoPesmi(String pesem, double? v) {
    if (v == null) {
      pisavePesmi.remove(pesem);
      return _shrani((p) => p.remove('$_pisavaPesmi$pesem'));
    }
    final x = v.clamp(12, 64).toDouble();
    pisavePesmi[pesem] = x;
    return _shrani((p) => p.setDouble('$_pisavaPesmi$pesem', x));
  }

  /// Vse pesmi spet s splošno pisavo in privzeto povečavo PDF-ja.
  Future<void> ponastaviPovecavePesmi() async {
    pisavePesmi.clear();
    await _shrani((p) {
      for (final k in p.getKeys().toList()) {
        if (k.startsWith(_pisavaPesmi) || k.startsWith('pdf_zoom_')) p.remove(k);
      }
    });
  }

  Future<void> nastaviPrelom(bool v) {
    prelom = v;
    return _shrani((p) => p.setBool(_prelom, v));
  }

  Future<void> nastaviBarvoVrstice({required bool zgoraj, required int? barva}) {
    zgoraj ? barvaZgoraj = barva : barvaSpodaj = barva;
    final k = zgoraj ? _barvaZgoraj : _barvaSpodaj;
    return _shrani((p) => barva == null ? p.remove(k) : p.setInt(k, barva));
  }

  Future<void> nastaviZasedbo(String v) {
    zasedba = v;
    return _shrani((p) => p.setString(_zasedba, v));
  }

  Future<void> nastaviOblacekTonalitete(bool v) {
    oblacekTonalitete = v;
    return _shrani((p) => p.setBool(_oblacek, v));
  }

  Future<void> nastaviOblacke(List<Oblacek> v) {
    oblacki = List.unmodifiable(v);
    return _shrani((p) => p.setString(_oblacki, jsonEncode([for (final o in oblacki) o.vJson()])));
  }

  Future<void> nastaviZgoraj(int del, InfoVrstice v) {
    zgoraj = [...zgoraj]..[del] = v;
    return _shrani((p) => p.setStringList(_zgoraj, [for (final x in zgoraj) x.name]));
  }

  Future<void> nastaviPoljaIskalnika(List<PoljePesmi> v) {
    poljaIskalnika = List.unmodifiable(v);
    return _shrani((p) => p.setStringList(_poljaIskalnika, [for (final x in v) x.name]));
  }

  Future<void> nastaviRazvrscanjeIskalnika(PoljePesmi? v) {
    razvrstiIskalnik = v;
    return _shrani((p) => v == null ? p.remove(_razvrstiIskalnik) : p.setString(_razvrstiIskalnik, v.name));
  }

  Future<void> nastaviPdfCelZaslon(bool v) {
    pdfCelZaslon = v;
    return _shrani((p) => p.setBool(_pdfCelZaslon, v));
  }

  Future<void> nastaviPdfNajprej(bool v) {
    pdfNajprej = v;
    return _shrani((p) => p.setBool(_pdfNajprej, v));
  }

  Future<void> nastaviAkorde(bool v) {
    akordi = v;
    return _shrani((p) => p.setBool(_akordi, v));
  }

  Future<void> nastaviSkrijIgrane(bool v) {
    skrijIgrane = v;
    return _shrani((p) => p.setBool(_skrijIgrane, v));
  }

  Future<void> nastaviSvetloTemo(bool v) {
    svetlaTema = v;
    tema = v ? TemaAplikacije.svetla : TemaAplikacije.temna;
    return _shrani((p) => p.setBool(_svetla, v));
  }

  Future<void> nastaviPosiljamObracanje(bool v) {
    posiljamObracanje = v;
    return _shrani((p) => p.setBool(_posiljam, v));
  }

  Future<void> nastaviSprejemamObracanje(bool v) {
    sprejemamObracanje = v;
    return _shrani((p) => p.setBool(_sprejemam, v));
  }

  Future<void> nastaviUtripTempa(bool v) {
    utripTempa = v;
    return _shrani((p) => p.setBool(_utripTempa, v));
  }

  Future<void> nastaviRezervnegaVodjo(bool v) {
    rezervniVodja = v;
    return _shrani((p) => p.setBool(_rezerva, v));
  }

  Future<void> nastaviKameroGobo(bool v) {
    kameraGobo = v;
    return _shrani((p) => p.setBool('kamera_gobo', v));
  }

  Future<void> nastaviGoboObrniX(bool v) {
    goboObrniX = v;
    return _shrani((p) => p.setBool('gobo_obrni_x', v));
  }

  Future<void> nastaviGoboRazpon(double v) {
    goboRazpon = v;
    return _shrani((p) => p.setDouble('gobo_razpon', v));
  }

  Future<void> nastaviGoboGlajenje(double v) {
    goboGlajenje = v;
    return _shrani((p) => p.setDouble('gobo_glajenje', v));
  }

  Future<void> nastaviTempoIzZvoka(bool v) {
    tempoIzZvoka = v;
    return _shrani((p) => p.setBool('tempo_zvok', v));
  }

  Future<void> nastaviTempoVhod(String id, String ime, int kanal) {
    tempoVhod = id;
    tempoVhodIme = ime;
    tempoKanal = kanal.clamp(0, 2);
    return _shrani(
      (p) => p
        ..setString('tempo_vhod', id)
        ..setString('tempo_vhod_ime', ime)
        ..setInt('tempo_kanal', tempoKanal),
    );
  }

  Future<void> nastaviNadzornoObPesmi(bool v) {
    nadzornaObPesmi = v;
    return _shrani((p) => p.setBool(_nadzornaObPesmi, v));
  }

  Future<void> nastaviSamodejnoSledenje(bool v) {
    samodejnoSledenje = v;
    return _shrani((p) => p.setBool(_sledenje, v));
  }

  Future<void> nastaviOrodje(Orodje o, Mesto m) {
    orodja[o] = m;
    return _shrani((p) => p.setString('orodje_${o.name}', m.name));
  }

  Future<void> nastaviPoljaSeznama(List<PoljePesmi> v) {
    poljaSeznama = List.unmodifiable(v);
    return _shrani((p) => p.setStringList(_poljaSeznama, [for (final x in v) x.name]));
  }

  Future<void> nastaviIkoneSeznama(bool v) {
    ikoneSeznama = v;
    return _shrani((p) => p.setBool(_ikoneSeznama, v));
  }

  /// Razvrščanje seznama v [mapa]; brez mape (npr. v testih) se nastavi privzeto.
  Future<void> nastaviRazvrscanje(PoljePesmi polje, bool padajoce, {String? mapa}) {
    if (mapa != null) {
      _razvrscanjeMap[mapa] = (polje, padajoce);
      return _shrani((p) {
        p.setString('$_razvrstiMape$mapa', polje.name);
        p.setBool('$_padajoceMape$mapa', padajoce);
      });
    }
    razvrsti = polje;
    this.padajoce = padajoce;
    return _shrani((p) {
      p.setString(_razvrsti, polje.name);
      p.setBool(_padajoce, padajoce);
    });
  }

  Future<void> nastaviMinuteOdigrane(int v) {
    minuteOdigrane = v.clamp(0, 30);
    return _shrani((p) => p.setInt(_minuteOdigrane, minuteOdigrane));
  }

  Future<void> nastaviSpodaj(int del, InfoVrstice v) {
    spodaj = [...spodaj]..[del] = v;
    return _shrani((p) => p.setStringList(_spodaj, [for (final x in spodaj) x.name]));
  }

  Future<void> nastaviPoljaVrste(List<PoljePesmi> v) {
    poljaVrste = List.unmodifiable(v);
    return _shrani((p) => p.setStringList(_poljaVrste, [for (final x in v) x.name]));
  }

  /// Gumba runde iz baze (enotna za zasedbo, nastavi administrator); lokalni ostaneta kot rezerva.
  void prevzemiGumbeRunde(GumbRunde? p, GumbRunde? i) {
    if ((p == null || _enaka(p, pavza)) && (i == null || _enaka(i, igranje))) return;
    if (p != null) pavza = p;
    if (i != null) igranje = i;
    notifyListeners();
  }

  static bool _enaka(GumbRunde a, GumbRunde b) => a.napis == b.napis && a.barva == b.barva && a.midi == b.midi;

  /// [pavzo] true nastavi gumb za pavzo, sicer gumb za igranje.
  Future<void> nastaviGumbRunde(bool pavzo, GumbRunde g) {
    final k = pavzo ? 'pavza' : 'igranje';
    if (pavzo) {
      pavza = g;
    } else {
      igranje = g;
    }
    return _shrani((p) {
      p.setString('$_runda${k}_napis', g.napis);
      p.setInt('$_runda${k}_barva', g.barva);
      p.setString('$_runda${k}_midi', g.midi);
    });
  }

  /// Povečava PDF-ja pesmi, ki jo je član nastavil (null: cela stran na zaslonu).
  Future<double?> povecavaPdf(String pesem) async =>
      (await SharedPreferences.getInstance()).getDouble('pdf_zoom_$pesem');

  Future<void> nastaviPovecavoPdf(String pesem, double? v) async {
    final p = await SharedPreferences.getInstance();
    v == null ? await p.remove('pdf_zoom_$pesem') : await p.setDouble('pdf_zoom_$pesem', v);
  }

  Future<void> nastaviUsmeritev(Usmeritev v) {
    usmeritev = v;
    return _shrani((p) => p.setString(_usmeritev, v.name));
  }

  Future<void> nastaviUvode(bool v) {
    uvodi = v;
    return _shrani((p) => p.setBool(_uvodi, v));
  }

  Future<void> nastaviHraniUvode(bool v) {
    hraniUvode = v;
    return _shrani((p) => p.setBool(_hraniUvode, v));
  }

  Future<void> nastaviPredvajajUvode(bool v) {
    predvajajUvode = v;
    return _shrani((p) => p.setBool(_predvajajUvode, v));
  }

  Future<void> nastaviIzhodZvoka(String v) {
    izhodZvoka = v;
    return _shrani((p) => p.setString(_izhodZvoka, v));
  }

  Future<void> nastaviGesto(Gesta g, DejanjeMidi? d) {
    geste[g] = d;
    // Prazno besedilo = nič (drugače od nenastavljene geste, ki ima privzeto dejanje).
    return _shrani((p) => p.setString('$_gesta${g.name}', d?.name ?? ''));
  }

  Future<void> nastaviVelikostGumbov(double v) {
    velikostGumbov = v;
    return _shrani((p) => p.setDouble(_velikostGumbov, v));
  }

  Future<void> nastaviZaslonPrizgan(bool v) {
    zaslonPrizgan = v;
    return _shrani((p) => p.setBool(_zaslon, v));
  }
}
