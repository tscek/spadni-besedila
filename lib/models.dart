import 'dart:convert';

/// Vrstica iz preglednice Besedila baza, kot jo vrne skripta (ključ = ime stolpca).
typedef Zapis = Map<String, dynamic>;

String besedilo(dynamic v) {
  if (v == null) return '';
  if (v is double && v == v.truncateToDouble()) return v.toInt().toString();
  return v.toString().trim();
}

bool daNe(dynamic v) => v == true || besedilo(v).toUpperCase() == 'TRUE';

class Pesem {
  Pesem({
    required this.id,
    required this.koda,
    required this.naslov,
    this.izvajalec = '',
    this.avtorGlasbe = '',
    this.avtorBesedila = '',
    this.zvrst = '',
    this.vrsta = '',
    this.tonaliteta = '',
    this.midiObOdprtju = '',
    this.makro = '',
    this.aktivna = true,
    this.skupine = const [],
    this.vrstica = const {},
    this.mapa = '',
    this.status = StatusPesmi.narejen,
    this.harmonika = '',
    this.midiZaUvod = '',
    this.klicaji = 0,
    this.ocena = 0,
    this.pisava = 22,
  });

  /// Naslov, kot je vpisan v bazi (za shranjevanje; [naslov] je z velikimi tiskanimi).
  String get naslovVBazi => vrstica.containsKey('Naslov') ? besedilo(vrstica['Naslov']) : naslov;

  /// [klicaji] je število klicajev pesmi (list Klicaji).
  factory Pesem.izVrstice(Zapis r, {int klicaji = 0}) => Pesem(
    id: besedilo(r['ID']),
    koda: besedilo(r['Koda']),
    // Naslov se povsod prikaže z velikimi tiskanimi; v bazi (vrstica) ostane, kot je vpisan.
    naslov: besedilo(r['Naslov']).toUpperCase(),
    izvajalec: besedilo(r['Izvajalec']),
    avtorGlasbe: besedilo(r['Avtor glasbe']),
    avtorBesedila: besedilo(r['Avtor besedila']),
    zvrst: besedilo(r['Zvrst']),
    vrsta: besedilo(r['Vrsta']),
    tonaliteta: besedilo(r['Tonaliteta']),
    midiObOdprtju: besedilo(r['MIDI ob odprtju']),
    makro: besedilo(r['Makro ob odprtju']),
    aktivna: r['Aktivna'] == null || r['Aktivna'] == '' || daNe(r['Aktivna']),
    skupine: besedilo(r['Skupine']).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
    vrstica: r,
    mapa: besedilo(r['Mapa']),
    status: StatusPesmi.iz(besedilo(r['Status'])),
    harmonika: besedilo(r['Harmonika']),
    midiZaUvod: besedilo(r['MIDI za uvod']),
    klicaji: klicaji,
    ocena: (int.tryParse(besedilo(r['Ocena'])) ?? 0).clamp(0, 5),
    pisava: (double.tryParse(besedilo(r['Pisava']).replaceAll(',', '.')) ?? 22).clamp(12, 64).toDouble(),
  );

  final String id;
  final String koda;
  final String naslov;
  final String izvajalec;
  final String avtorGlasbe;
  final String avtorBesedila;
  final String zvrst;
  final String vrsta;
  final String tonaliteta;
  final String midiObOdprtju;
  final String makro;
  final bool aktivna;
  final List<String> skupine;

  /// ID mape (list Mape), npr. nz za narodno-zabavne.
  final String mapa;
  final StatusPesmi status;
  final String harmonika;

  /// MIDI ukaz za uvod (npr. »PC 1 23«), neposredno zapisan, brez imena iz knjižnice.
  final String midiZaUvod;

  /// Število rdečih klicajev (mesta, ki jih je treba ponoviti na vaji).
  final int klicaji;

  bool get zaVajo => klicaji > 0;

  /// Ocena 1 do 5 (0 = brez).
  final int ocena;

  /// Velikost pisave besedila na strani (skupna vsem, nastavi jo urednik).
  final double pisava;

  /// Arhivirana pesem ni vidna v mapah in iskalnikih (samo v arhivu).
  bool get vArhivu => status == StatusPesmi.arhiv;

  /// Celotna vrstica iz lista Pesmi, za urejanje stolpcev, ki jih prikaz ne potrebuje.
  final Zapis vrstica;

  /// Zvočni posnetek pesmi (uvod ali playback): Drive ID datoteke (prazno = ga ni) in MIME vrsta.
  String zvok(VrstaZvoka v) => besedilo(vrstica[v.stolpec]);
  String zvokVrsta(VrstaZvoka v) => besedilo(vrstica['${v.stolpec} vrsta']);

  /// Zvočni uvod: Drive ID, MIME vrsta ter začetek in konec predvajanja v sekundah.
  String get uvod => zvok(VrstaZvoka.uvod);
  String get uvodVrsta => zvokVrsta(VrstaZvoka.uvod);
  double get uvodOd => double.tryParse(besedilo(vrstica['Uvod od']).replaceAll(',', '.')) ?? 0;

  /// Konec uvoda; null = do konca posnetka.
  double? get uvodDo {
    final d = double.tryParse(besedilo(vrstica['Uvod do']).replaceAll(',', '.'));
    return d == null || d <= 0 ? null : d;
  }

  /// Playback (spremljava za ozvočenje).
  String get playback => zvok(VrstaZvoka.playback);

  /// posnet, naložen ali brez vokala.
  String get playbackVir => besedilo(vrstica['Playback vir']);

  /// Drive ID izvirnika (z vokalom), ko je vokal odstranjen.
  String get playbackIzvirnik => besedilo(vrstica['Playback izvirnik']);

  /// Prazno, »čaka« (odstranjevanje vokala teče) ali »napaka: …«.
  String get playbackStanje => besedilo(vrstica['Playback stanje']);

  /// Časi vrstic besedila v playbacku (za poudarjeno vrstico med predvajanjem).
  CasiVrstic get casiPlaybacka => CasiVrstic.izBesedila(besedilo(vrstica['Playback časi']));

  /// Transpozicija playbacka v poltonih (−6 do +6).
  int get playbackTranspozicija => (int.tryParse(besedilo(vrstica['Playback transpozicija'])) ?? 0).clamp(-6, 6);

  /// Preset na klaviaturi Yamaha Tyros (stolpec »Povezava Tyros«): banka in program, npr. »1 41« ali samo »41«.
  ({int banka, int? lsb, int program})? get tyros => povezavaTyros(besedilo(vrstica['Povezava Tyros']));

  /// Povezava na YouTube (stolpec »YouTube«) in ID videa iz nje; null, če povezave ni ali je ne razumemo.
  String get youtube => besedilo(vrstica['YouTube']).trim();
  String? get youtubeId => idYoutube(youtube);

  int get kodaStevilka => int.tryParse(koda) ?? 1 << 30;

  /// Iskanje po naslovu ali izvajalcu, brez razlike med velikimi in malimi črkami ter šumniki.
  bool ustreza(String iskanje) {
    final q = poenostavi(iskanje);
    if (q.isEmpty) return true;
    return poenostavi(naslov).contains(q) || poenostavi(izvajalec).contains(q);
  }
}

/// Časi začetkov vrstic besedila v playbacku: indeks vrstice (kot v ChordPro razčlenitvi) → milisekunde,
/// ter zamik celote (če je vse malo prezgodaj ali prepozno). Zapis v stolpcu »Playback časi«: {"v": [...], "z": ms}.
class CasiVrstic {
  const CasiVrstic(this.casi, {this.zamik = 0});

  factory CasiVrstic.izBesedila(String s) {
    if (s.trim().isEmpty) return const CasiVrstic([]);
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      return CasiVrstic([
        for (final c in (j['v'] as List? ?? const [])) (c as num?)?.toInt(),
      ], zamik: (j['z'] as num?)?.toInt() ?? 0);
    } catch (_) {
      return const CasiVrstic([]);
    }
  }

  /// Čas začetka vsake vrstice (null = vrstica nima časa, npr. prazna).
  final List<int?> casi;

  /// Zamik vseh časov v milisekundah (pozitiven = vrstice pridejo pozneje).
  final int zamik;

  bool get prazno => casi.every((c) => c == null);
  int get stevilo => casi.where((c) => c != null).length;

  /// Vrstica, ki se poje ob času [pozicija] (zadnja, ki se je že začela), ali null pred prvo.
  int? vrsticaOb(Duration pozicija) {
    final ms = pozicija.inMilliseconds - zamik;
    int? najboljsa;
    var cas = -1;
    for (var i = 0; i < casi.length; i++) {
      final c = casi[i];
      if (c != null && c <= ms && c >= cas) {
        najboljsa = i;
        cas = c;
      }
    }
    return najboljsa;
  }

  String vBesedilo() => prazno ? '' : jsonEncode({'v': casi, 'z': zamik});

  CasiVrstic kopija({List<int?>? casi, int? zamik}) => CasiVrstic(casi ?? this.casi, zamik: zamik ?? this.zamik);
}

/// Zvočni posnetek pri pesmi: uvod (v slušalke) ali playback (v ozvočenje).
enum VrstaZvoka {
  uvod('Uvod', 'uvodi', 'Uvod'),
  playback('Playback', 'playback', 'Playback');

  const VrstaZvoka(this.stolpec, this.kljuc, this.ime);

  /// Stolpec v Pesmi (in predpona stolpcev »… vrsta« itd.).
  final String stolpec;

  /// Predpona ključev v shrambi naprave in vrednost »kaj« za skripto.
  final String kljuc;
  final String ime;

  String get kaj => this == playback ? 'playback' : 'uvod';
}

enum StatusPesmi {
  predlog('Predlog'),
  vDelu('V delu'),
  narejen('Narejen'),
  arhiv('Arhiv');

  const StatusPesmi(this.ime);
  final String ime;

  /// Iz stolpca Status; prazno (starejše pesmi) pomeni narejeno.
  static StatusPesmi iz(String s) => values.where((v) => v.ime.toLowerCase() == s.toLowerCase()).firstOrNull ?? narejen;
}

/// Tonalitete, kot jih pišemo: dur z veliko, mol z malo začetnico (As in Es, ne Ab in Eb).
const tonalitete = [
  'C', 'Cis', 'Des', 'D', 'Es', 'E', 'F', 'Fis', 'G', 'As', 'A', 'B', 'H', //
  'c', 'cis', 'd', 'dis', 'es', 'e', 'f', 'fis', 'g', 'gis', 'as', 'a', 'b', 'h',
];

/// Podatek pesmi za prikaz v vrstici seznama, za razvrščanje in v čakalni vrsti.
enum PoljePesmi {
  koda('Koda'),
  naslov('Naslov'),
  izvajalec('Izvajalec'),
  avtorGlasbe('Avtor glasbe'),
  avtorBesedila('Avtor besedila'),
  vrsta('Vrsta'),
  tonaliteta('Tonaliteta'),
  harmonika('Harmonika'),
  tempo('Tempo (BPM)'),
  trajanje('Trajanje'),
  ocena('Ocena'),
  status('Status'),
  oznaka('Oznaka'),
  spremenjeno('Spremenjeno');

  const PoljePesmi(this.ime);

  /// Ime je tudi ime stolpca na listu Pesmi.
  final String ime;

  String vrednost(Pesem p) => switch (this) {
    koda => p.koda,
    naslov => p.naslov,
    izvajalec => p.izvajalec,
    avtorGlasbe => p.avtorGlasbe,
    avtorBesedila => p.avtorBesedila,
    vrsta => p.vrsta,
    tonaliteta => p.tonaliteta,
    harmonika => p.harmonika,
    status => p.status.ime,
    ocena => p.ocena == 0 ? '' : '★' * p.ocena,
    _ => besedilo(p.vrstica[ime]),
  };

  /// Primerjava za razvrščanje; prazne vrednosti so vedno na koncu.
  int primerjaj(Pesem a, Pesem b) {
    switch (this) {
      case koda:
        return a.kodaStevilka.compareTo(b.kodaStevilka);
      case ocena:
        return a.ocena.compareTo(b.ocena);
      case status:
        return a.status.index.compareTo(b.status.index);
      case tempo:
        return (num.tryParse(vrednost(a)) ?? 1 << 30).compareTo(num.tryParse(vrednost(b)) ?? 1 << 30);
      case tonaliteta:
        int i(Pesem p) => switch (tonalitete.indexOf(p.tonaliteta)) {
          -1 => p.tonaliteta.isEmpty ? 1 << 30 : 1 << 29,
          final x => x,
        };
        return i(a).compareTo(i(b));
      default:
        final x = poenostavi(vrednost(a));
        final y = poenostavi(vrednost(b));
        if (x.isEmpty != y.isEmpty) return x.isEmpty ? 1 : -1;
        return x.compareTo(y);
    }
  }
}

/// Mapa pesmi (list Mape), npr. Narodno-zabavne ali Vaje zabavne.
class Mapa {
  Mapa({
    required this.id,
    required this.ime,
    this.vrstniRed = 0,
    this.pavza = '',
    this.opis = '',
    this.barva = '',
    this.ikona = '',
    this.zasedba = '',
    this.makro = '',
  });

  factory Mapa.izVrstice(Zapis r) => Mapa(
    id: besedilo(r['ID']),
    ime: besedilo(r['Ime']),
    vrstniRed: int.tryParse(besedilo(r['Vrstni red'])) ?? 0,
    pavza: besedilo(r['Pavza']),
    opis: besedilo(r['Opis']),
    barva: besedilo(r['Barva']),
    ikona: besedilo(r['Ikona']),
    zasedba: besedilo(r['Zasedba']),
    makro: besedilo(r['Makro ob odprtju']),
  );

  final String id;
  final String ime;
  final int vrstniRed;

  /// Makro ali ukazi, ki gredo ob odprtju vsake pesmi v tej mapi (stolpec Makro ob odprtju).
  final String makro;

  /// ID zasedbe, ki ji mapa pripada (prazno: vsem).
  final String zasedba;

  /// ID pesmi, ki se odpre z izbiro »Pavza« v iskalniku.
  final String pavza;
  final String opis;

  /// Barva kot #RRGGBB (prazno: barva teme).
  final String barva;

  /// Ime ikone (glej ikoneMap v zaslonu map).
  final String ikona;

  /// Barva kot 0xAARRGGBB ali null, če ni nastavljena.
  int? get argb {
    final h = barva.replaceFirst('#', '');
    final v = int.tryParse(h, radix: 16);
    return v == null || h.length != 6 ? null : 0xFF000000 | v;
  }

  Zapis vVrstico() => {
    if (id.isNotEmpty) 'ID': id,
    'Ime': ime,
    'Vrstni red': vrstniRed,
    'Pavza': pavza,
    'Opis': opis,
    'Barva': barva,
    'Ikona': ikona,
    'Zasedba': zasedba,
    'Makro ob odprtju': makro,
  };
}

/// Barva #RRGGBB kot 0xAARRGGBB (null: ni barve).
int? argbIz(String barva) {
  final h = barva.trim().replaceFirst('#', '');
  final v = int.tryParse(h, radix: 16);
  return v == null || h.length != 6 ? null : 0xFF000000 | v;
}

/// Barva 0xAARRGGBB kot #RRGGBB (null: prazno).
String hexBarva(int? argb) =>
    argb == null ? '' : '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Klicaj na mestu v besedilu (stran 0) ali na strani PDF-ja; x in y sta relativna kot pri risbah.
class KlicajPesmi {
  KlicajPesmi({
    required this.id,
    required this.pesem,
    required this.stran,
    required this.x,
    required this.y,
    this.clan = '',
    this.cas,
  });

  factory KlicajPesmi.izVrstice(Zapis r) => KlicajPesmi(
    id: besedilo(r['ID']),
    pesem: besedilo(r['Pesem']),
    stran: int.tryParse(besedilo(r['Stran'])) ?? 0,
    x: double.tryParse(besedilo(r['X']).replaceAll(',', '.')) ?? 0,
    y: double.tryParse(besedilo(r['Y']).replaceAll(',', '.')) ?? 0,
    clan: besedilo(r['Član']),
    cas: DateTime.tryParse(besedilo(r['Čas']))?.toLocal(),
  );

  final String id;
  final String pesem;
  final int stran;
  final double x;
  final double y;

  /// ID člana, ki je klicaj dodal.
  final String clan;
  final DateTime? cas;

  Zapis vVrstico() => {
    'ID': id,
    'Pesem': pesem,
    'Stran': stran,
    'X': x,
    'Y': y,
    'Član': clan,
    'Čas': (cas ?? DateTime.now()).toUtc().toIso8601String(),
  };
}

/// Ime z barvo (list Harmonike, enako list Vrste).
class Harmonika {
  Harmonika({required this.id, required this.ime, this.barva = '', this.vrstniRed = 0});

  factory Harmonika.izVrstice(Zapis r) => Harmonika(
    id: besedilo(r['ID']),
    ime: besedilo(r['Ime']),
    barva: besedilo(r['Barva']),
    vrstniRed: int.tryParse(besedilo(r['Vrstni red'])) ?? 0,
  );

  final String id;
  final String ime;

  /// Barva kot #RRGGBB.
  final String barva;
  final int vrstniRed;

  /// Barva kot 0xAARRGGBB ali null, če ni nastavljena.
  int? get argb {
    final h = barva.replaceFirst('#', '');
    final v = int.tryParse(h, radix: 16);
    return v == null || h.length != 6 ? null : 0xFF000000 | v;
  }
}

class PdfDatoteka {
  PdfDatoteka({
    required this.id,
    required this.pesem,
    required this.vrsta,
    required this.driveId,
    this.vrstniRed = 1,
    this.imeDatoteke = '',
  });

  factory PdfDatoteka.izVrstice(Zapis r) => PdfDatoteka(
    id: besedilo(r['ID']),
    pesem: besedilo(r['Pesem']),
    vrsta: besedilo(r['Vrsta']),
    driveId: besedilo(r['Drive ID']),
    vrstniRed: int.tryParse(besedilo(r['Vrstni red'])) ?? 1,
    imeDatoteke: besedilo(r['Ime datoteke']),
  );

  final String id;
  final String pesem;
  final String vrsta;
  final String driveId;
  final int vrstniRed;
  final String imeDatoteke;
}

class BesediloPesmi {
  BesediloPesmi({required this.id, required this.pesem, required this.vrsta, required this.vsebina, this.opombe = ''});

  factory BesediloPesmi.izVrstice(Zapis r) => BesediloPesmi(
    id: besedilo(r['ID']),
    pesem: besedilo(r['Pesem']),
    vrsta: besedilo(r['Vrsta']),
    vsebina: r['Besedilo']?.toString() ?? '',
    opombe: besedilo(r['Opombe']),
  );

  static const vrste = ['Besedilo z akordi', 'Besedilo'];

  final String id;
  final String pesem;
  final String vrsta;
  final String vsebina;
  final String opombe;
}

class Setlista {
  Setlista({
    required this.id,
    required this.skupina,
    required this.ime,
    this.datum,
    this.nastop = '',
    this.opombe = '',
    this.mapa = '',
  });

  factory Setlista.izVrstice(Zapis r) => Setlista(
    id: besedilo(r['ID']),
    skupina: besedilo(r['Skupina']),
    ime: besedilo(r['Ime']),
    datum: datumIz(r['Datum']),
    nastop: besedilo(r['Nastop']),
    opombe: besedilo(r['Opombe']),
    mapa: besedilo(r['Mapa']),
  );

  final String id;
  final String skupina;

  /// Mapa, v kateri je playlista (prazno: vidna samo pod »Vse«).
  final String mapa;
  final String ime;
  final DateTime? datum;
  final String nastop;
  final String opombe;
}

class SetlistaPesem {
  SetlistaPesem({required this.setlista, required this.zaporedje, required this.pesem, this.opomba = ''});

  factory SetlistaPesem.izVrstice(Zapis r) => SetlistaPesem(
    setlista: besedilo(r['Setlista']),
    zaporedje: int.tryParse(besedilo(r['Zaporedje'])) ?? 0,
    pesem: besedilo(r['Pesem']),
    opomba: besedilo(r['Opomba']),
  );

  final String setlista;
  final int zaporedje;
  final String pesem;
  final String opomba;
}

/// Datum iz preglednice: ISO čas (datumska celica, v UTC) ali besedilo `yyyy-MM-dd`. Vrne lokalni dan.
DateTime? datumIz(dynamic v) {
  final s = besedilo(v);
  if (s.isEmpty) return null;
  final d = DateTime.tryParse(s);
  if (d == null) return null;
  final l = d.isUtc ? d.toLocal() : d;
  return DateTime(l.year, l.month, l.day);
}

String datumBesedilo(DateTime d) => '${d.day}. ${d.month}. ${d.year}';

String datumIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Skupina {
  Skupina({required this.id, required this.ime});

  factory Skupina.izVrstice(Zapis r) => Skupina(id: besedilo(r['ID']), ime: besedilo(r['Ime']));

  final String id;
  final String ime;
}

class Vloga {
  Vloga({required this.skupina, required this.vloga, required this.smeVoditi, this.tehnik = false});

  factory Vloga.izVrstice(Zapis r) => Vloga(
    skupina: besedilo(r['Skupina']),
    vloga: besedilo(r['Vloga']),
    smeVoditi: daNe(r['Sme voditi']),
    tehnik: daNe(r['Tonski tehnik']),
  );

  final String skupina;
  final String vloga;
  final bool smeVoditi;

  /// Stolpec Tonski tehnik na listu Vloge: član ima poleg svoje vloge še pogled tonskega tehnika.
  final bool tehnik;
}

String poenostavi(String s) {
  const zamenjave = {'č': 'c', 'š': 's', 'ž': 'z', 'ć': 'c', 'đ': 'd'};
  final mala = s.toLowerCase().trim();
  final b = StringBuffer();
  for (final ch in mala.split('')) {
    b.write(zamenjave[ch] ?? ch);
  }
  return b.toString();
}

/// Zvočni posnetek pesmi (list Posnetki): osebni ali skupni za vse.
class PosnetekPesmi {
  PosnetekPesmi({
    required this.id,
    required this.pesem,
    this.clan = '',
    this.skupno = false,
    this.ime = '',
    this.vrsta = 'audio/mp4',
    this.trajanje = 0,
    this.velikostKb = 0,
    this.driveId = '',
    this.cas,
    this.deljenoDo = '',
  });

  factory PosnetekPesmi.izVrstice(Zapis r) => PosnetekPesmi(
    id: besedilo(r['ID']),
    pesem: besedilo(r['Pesem']),
    clan: besedilo(r['Član']),
    skupno: daNe(r['Skupno']),
    ime: besedilo(r['Ime']),
    vrsta: besedilo(r['Vrsta']).isEmpty ? 'audio/mp4' : besedilo(r['Vrsta']),
    trajanje: int.tryParse(besedilo(r['Trajanje (s)'])) ?? 0,
    velikostKb: int.tryParse(besedilo(r['Velikost (KB)'])) ?? 0,
    driveId: besedilo(r['Drive ID']),
    cas: DateTime.tryParse(besedilo(r['Čas']))?.toLocal(),
    deljenoDo: besedilo(r['Deljeno do']),
  );

  final String id;
  final String pesem;

  /// ID člana, ki je posnel.
  final String clan;
  final bool skupno;
  final String ime;

  /// MIME vrsta zvoka (audio/mp4 = AAC, audio/webm = Opus iz brskalnika).
  final String vrsta;

  /// Dolžina v sekundah.
  final int trajanje;
  final int velikostKb;

  /// Prazno, dokler posnetek ni na strežniku.
  final String driveId;
  final DateTime? cas;

  /// Deljen s povezavo: do kdaj (ISO čas), »brez roka« ali prazno (ni deljen).
  final String deljenoDo;

  /// Povezava velja (rok še ni potekel).
  bool get deljen {
    if (deljenoDo.isEmpty) return false;
    final t = DateTime.tryParse(deljenoDo);
    return t == null || t.isAfter(DateTime.now());
  }

  Zapis vVrstico() => {
    'ID': id,
    'Pesem': pesem,
    'Član': clan,
    'Skupno': skupno,
    'Ime': ime,
    'Vrsta': vrsta,
    'Trajanje (s)': trajanje,
    'Velikost (KB)': velikostKb,
    'Drive ID': driveId,
    'Čas': cas?.toUtc().toIso8601String() ?? '',
    if (deljenoDo.isNotEmpty) 'Deljeno do': deljenoDo,
  };
}

/// Kos posnetka špila: zaporedna številka, začetek (prava ura) in dolžina.
typedef KosSnemanja = ({int i, DateTime zacetek, int sekund, String d});

/// Posneti špil (list Snemanja): naslov (nastop ali datum), stanje in video na YouTubu.
class Snemanje {
  Snemanje({
    required this.id,
    required this.naslov,
    this.nastop = '',
    this.zasedba = '',
    this.zacetek,
    this.konec,
    this.naprava = '',
    this.stanje = '',
    this.youtube = '',
    this.kosi = const [],
    this.video = '',
    this.spremenjeno,
  });

  factory Snemanje.izVrstice(Zapis r) {
    var kosi = <KosSnemanja>[];
    try {
      final j = jsonDecode(besedilo(r['Kosi']).isEmpty ? '[]' : besedilo(r['Kosi'])) as List;
      kosi = [
        for (final k in j.whereType<Map>())
          if (DateTime.tryParse(k['z']?.toString() ?? '') case final z?)
            (
              i: (k['i'] as num).toInt(),
              zacetek: z,
              sekund: (k['t'] as num? ?? 0).toInt(),
              d: k['d']?.toString() ?? '',
            ),
      ]..sort((a, b) => a.i.compareTo(b.i));
    } catch (_) {}
    return Snemanje(
      id: besedilo(r['ID']),
      naslov: besedilo(r['Naslov']),
      nastop: besedilo(r['Nastop']),
      zasedba: besedilo(r['Zasedba']),
      zacetek: DateTime.tryParse(besedilo(r['Začetek'])),
      konec: DateTime.tryParse(besedilo(r['Konec'])),
      naprava: besedilo(r['Naprava']),
      stanje: besedilo(r['Stanje']),
      youtube: besedilo(r['YouTube ID']),
      kosi: kosi,
      video: besedilo(r['Video']),
      spremenjeno: DateTime.tryParse(besedilo(r['Spremenjeno'])),
    );
  }

  /// Stanje izdelave videa (stolpec Video): zahtevan, obdelava ali »napaka: …«; prazno, ko čaka ali je narejen.
  final String video;
  final DateTime? spremenjeno;

  /// Skupna dolžina posnetka.
  Duration get trajanje => Duration(seconds: kosi.fold(0, (s, k) => s + k.sekund));

  /// Zahtevan ali v obdelavi več kot 3 ure: workflow se je verjetno ustavil, video se sme zahtevati znova.
  bool _obtical(DateTime zdaj) => spremenjeno != null && zdaj.difference(spremenjeno!) > const Duration(hours: 3);

  /// Opis stanja za seznam snemanj.
  String opisVidea([DateTime? zdaj]) {
    final z = zdaj ?? DateTime.now();
    if (youtube.isNotEmpty) return 'Na YouTubu';
    if (stanje == 'snema') return 'Snema';
    if (stanje != 'posneto') return stanje.isEmpty ? 'Ni posneto' : stanje;
    if (video == 'zadržano') return 'Zadržano: na YouTube gre, ko ga naložiš';
    if (video.startsWith('napaka')) {
      return 'Napaka pri videu (${video.substring(6).replaceFirst(RegExp(r'^:\s*'), '')})';
    }
    if ((video == 'zahtevan' || video == 'obdelava') && _obtical(z)) return 'Video se ni naredil, poskusi znova';
    if (video == 'zahtevan') return 'Video je zahtevan, kmalu se začne';
    if (video == 'obdelava') return 'Video se dela';
    return 'Posneto, čaka na video';
  }

  /// Samodejno nalaganje na YouTube je zadržano (novo snemanje, dokler ga vodja ne naloži ali spusti).
  bool get zadrzano => video == 'zadržano';

  /// Ali lahko vodja zahteva video zdaj.
  bool lahkoNarediVideo([DateTime? zdaj]) {
    if (youtube.isNotEmpty || stanje != 'posneto' || kosi.isEmpty) return false;
    if (video == 'zahtevan' || video == 'obdelava') return _obtical(zdaj ?? DateTime.now());
    return true;
  }

  final String id;
  final String naslov;
  final String nastop;
  final String zasedba;
  final DateTime? zacetek;
  final DateTime? konec;
  final String naprava;
  final String stanje;

  /// ID videa na YouTubu (ko je video narejen).
  final String youtube;
  final List<KosSnemanja> kosi;

  /// Ali je trenutek [t] znotraj tega snemanja (od začetka do konca, z nekaj minutami rezerve).
  bool vsebuje(DateTime t) {
    final z = zacetek;
    if (z == null || t.isBefore(z.subtract(const Duration(minutes: 1)))) return false;
    final k = konec ?? (kosi.isEmpty ? null : kosi.last.zacetek.add(Duration(seconds: kosi.last.sekund)));
    return k == null || !t.isAfter(k.add(const Duration(minutes: 1)));
  }

  /// Mesto v videu (sekunde), kjer je trenutek [t]: pavze so izpuščene, zato se šteje po kosih.
  int? odmik(DateTime t) {
    var pred = 0;
    for (final k in kosi) {
      final od = t.difference(k.zacetek).inSeconds;
      if (od < 0) return pred; // v pavzi pred tem kosom: začetek kosa
      if (od <= k.sekund) return pred + od;
      pred += k.sekund;
    }
    return kosi.isEmpty ? null : pred;
  }

  /// Povezava na YouTube na mestu [t] (ali na začetek videa).
  String? povezava([DateTime? t]) {
    if (youtube.isEmpty) return null;
    final s = t == null ? null : odmik(t);
    return 'https://youtu.be/$youtube${s == null || s == 0 ? '' : '?t=$s'}';
  }
}

/// Igranje pesmi na špilu (iz dnevnika vodje in sledilcev).
typedef Igranje = ({String pesem, DateTime cas, int sekund});

/// ID videa iz povezave na YouTube (watch?v=, youtu.be/, shorts/, embed/, live/) ali iz golega 11-znakovnega ID-ja.
String? idYoutube(String povezava) {
  final s = povezava.trim();
  if (s.isEmpty) return null;
  final id = RegExp(r'^[A-Za-z0-9_-]{11}$');
  if (id.hasMatch(s)) return s;
  final u = Uri.tryParse(s.contains('://') ? s : 'https://$s');
  if (u == null) return null;
  final host = u.host.toLowerCase().replaceFirst(RegExp(r'^(www|m|music)\.'), '');
  String? kandidat;
  if (host == 'youtu.be') {
    kandidat = u.pathSegments.firstOrNull;
  } else if (host == 'youtube.com' || host == 'youtube-nocookie.com') {
    final seg = u.pathSegments;
    kandidat =
        u.queryParameters['v'] ??
        (seg.length >= 2 && const {'shorts', 'embed', 'live', 'v'}.contains(seg[0]) ? seg[1] : null);
  }
  return kandidat != null && id.hasMatch(kandidat) ? kandidat : null;
}

/// Preset za Tyros: »MSB LSB program« (kot v SongBooku: Bank Select MSB, LSB in PG change),
/// »banka program« (samo MSB) ali samo »program« (banka 0); null, če zapis ni veljaven.
({int banka, int? lsb, int program})? povezavaTyros(String zapis) {
  final d = zapis.trim().split(RegExp(r'[\s/:.,-]+')).where((x) => x.isNotEmpty).toList();
  if (d.isEmpty || d.length > 3) return null;
  final st = [for (final x in d) int.tryParse(x)];
  if (st.any((x) => x == null || x < 0 || x > 127)) return null;
  return switch (st.length) {
    1 => (banka: 0, lsb: null, program: st[0]!),
    2 => (banka: st[0]!, lsb: null, program: st[1]!),
    _ => (banka: st[0]!, lsb: st[1]!, program: st[2]!),
  };
}
