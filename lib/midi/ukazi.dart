import '../models.dart';

/// Izhod, na katerega gre ukaz, ki nima izbranega svojega (vsaka naprava ga preslika na pravo MIDI napravo).
const privzetiIzhod = 'Privzeti';

enum VrstaUkaza {
  pc('PC'),
  cc('CC'),
  nota('Nota');

  const VrstaUkaza(this.oznaka);
  final String oznaka;

  static VrstaUkaza? iz(String s) {
    final m = s.trim().toUpperCase();
    for (final v in values) {
      if (v.oznaka.toUpperCase() == m) return v;
    }
    return null;
  }
}

/// En MIDI ukaz: Program Change, Control Change ali nota. Kanal je 1–16 (kot na napravah).
class MidiUkaz {
  MidiUkaz({
    this.id = '',
    this.skupina = '',
    this.ime = '',
    required this.vrsta,
    required this.kanal,
    required this.stevilka,
    this.vrednost = 127,
    this.izhod = '',
    this.opombe = '',
    this.xr,
  });

  /// Kopija z novim imenom in brez ID-ja (shrani se kot nov ukaz).
  MidiUkaz podvojen(String novoIme) => MidiUkaz(
    skupina: skupina,
    ime: novoIme,
    vrsta: vrsta,
    kanal: kanal,
    stevilka: stevilka,
    vrednost: vrednost,
    izhod: izhod,
    opombe: opombe,
    xr: xr,
  );

  /// Ukaz za mešalko XR18 (»XR mute 5 on«): ne gre na MIDI, ampak mešalki prek OSC.
  factory MidiUkaz.xr(String zapis, {String ime = ''}) =>
      MidiUkaz(ime: ime, vrsta: VrstaUkaza.cc, kanal: 1, stevilka: 0, xr: zapis.trim());

  factory MidiUkaz.izVrstice(Zapis r) => MidiUkaz(
    id: besedilo(r['ID']),
    skupina: besedilo(r['Skupina']),
    ime: besedilo(r['Ime']),
    vrsta: VrstaUkaza.iz(besedilo(r['Vrsta'])) ?? VrstaUkaza.cc,
    kanal: _stevilo(r['Kanal'], 1).clamp(1, 16),
    stevilka: _stevilo(r['Številka'], 0).clamp(0, 127),
    vrednost: _stevilo(r['Vrednost'], 127).clamp(0, 127),
    izhod: besedilo(r['Izhod']),
    opombe: besedilo(r['Opombe']),
  );

  final String id;
  final String skupina;
  final String ime;
  final VrstaUkaza vrsta;
  final int kanal;
  final int stevilka;
  final int vrednost;
  final String izhod;
  final String opombe;

  /// Zapis ukaza za mešalko (null pri MIDI ukazih).
  final String? xr;

  Zapis vVrstico() => {
    if (id.isNotEmpty) 'ID': id,
    'Skupina': skupina,
    'Ime': ime,
    'Vrsta': vrsta.oznaka,
    'Kanal': kanal,
    'Številka': stevilka,
    'Vrednost': vrsta == VrstaUkaza.pc ? '' : vrednost,
    'Izhod': izhod,
    'Opombe': opombe,
  };

  /// Bajti za pošiljanje (nota: samo Note On; Note Off pošlje pošiljatelj malo kasneje).
  List<int> get bajti {
    final k = kanal - 1;
    return switch (vrsta) {
      VrstaUkaza.pc => [0xC0 | k, stevilka],
      VrstaUkaza.cc => [0xB0 | k, stevilka, vrednost],
      VrstaUkaza.nota => [0x90 | k, stevilka, vrednost],
    };
  }

  List<int>? get bajtiKonca => vrsta == VrstaUkaza.nota && vrednost > 0 ? [0x80 | (kanal - 1), stevilka, 0] : null;

  /// Kratek zapis, ki ga razume [razcleniUkaz], npr. "CC 9 12 127".
  String get zapis =>
      xr ??
      switch (vrsta) {
        VrstaUkaza.pc => 'PC $kanal $stevilka',
        _ => '${vrsta.oznaka} $kanal $stevilka $vrednost',
      };

  /// Berljiv opis za zaslon; [imeKanala] doda ime naprave na kanalu.
  String opis([String imeKanala = '']) {
    if (xr case final x?) {
      final v = x.toUpperCase();
      if (v.startsWith('GLASBA ')) return 'Glasba · ${x.substring(7).trim()}';
      return v.startsWith('FX ') ? 'Efekt FX · ${x.substring(3).trim()}' : 'Mešalka · $x';
    }
    final k = imeKanala.isEmpty ? 'kanal $kanal' : 'kanal $kanal ($imeKanala)';
    return switch (vrsta) {
      VrstaUkaza.pc => 'PC · $k · program $stevilka',
      VrstaUkaza.cc => 'CC · $k · kontroler $stevilka = $vrednost',
      VrstaUkaza.nota => 'Nota · $k · nota $stevilka, hitrost $vrednost',
    };
  }

  MidiUkaz kopija({String? ime, String? izhod}) => MidiUkaz(
    id: id,
    skupina: skupina,
    ime: ime ?? this.ime,
    vrsta: vrsta,
    kanal: kanal,
    stevilka: stevilka,
    vrednost: vrednost,
    izhod: izhod ?? this.izhod,
    opombe: opombe,
    xr: xr,
  );
}

/// Makro: zaporedje ukazov in drugih makrov (po imenih).
class Makro {
  Makro({this.id = '', this.skupina = '', required this.ime, required this.koraki, this.izhod = ''});

  factory Makro.izVrstice(Zapis r) => Makro(
    id: besedilo(r['ID']),
    skupina: besedilo(r['Skupina']),
    ime: besedilo(r['Ime']),
    koraki: razdeliZapis(besedilo(r['Ukazi'])),
    izhod: besedilo(r['Izhod']),
  );

  final String id;
  final String skupina;
  final String ime;
  final List<String> koraki;
  final String izhod;

  Zapis vVrstico() => {
    if (id.isNotEmpty) 'ID': id,
    'Skupina': skupina,
    'Ime': ime,
    'Ukazi': koraki.join('; '),
    'Izhod': izhod,
  };
}

/// Gumb na zaslonu pesmi, ki pošlje ukaze (imena ukazov in makrov, ločena s ;).
/// Gumb brez pesmi je pri vseh pesmih.
class MidiGumb {
  MidiGumb({
    this.id = '',
    this.skupina = '',
    this.pesem = '',
    required this.ime,
    required this.ukazi,
    this.barva = '',
    this.zaporedje = 0,
  });

  factory MidiGumb.izVrstice(Zapis r) => MidiGumb(
    id: besedilo(r['ID']),
    skupina: besedilo(r['Skupina']),
    pesem: besedilo(r['Pesem']),
    ime: besedilo(r['Ime']),
    ukazi: besedilo(r['Makro']),
    barva: besedilo(r['Barva']),
    zaporedje: _stevilo(r['Zaporedje'], 0),
  );

  final String id;
  final String skupina;

  /// ID pesmi; prazno pomeni pri vseh pesmih.
  final String pesem;
  final String ime;
  final String ukazi;
  final String barva;
  final int zaporedje;

  static const barve = ['rdeča', 'oranžna', 'rumena', 'zelena', 'modra', 'vijolična'];

  Zapis vVrstico() => {
    if (id.isNotEmpty) 'ID': id,
    'Skupina': skupina,
    'Pesem': pesem,
    'Ime': ime,
    'Makro': ukazi,
    'Barva': barva,
    'Zaporedje': zaporedje,
  };
}

/// Ukazi za preset na klaviaturi Tyros: Bank Select MSB (CC 0), LSB (CC 32, če je zapisan) in Program Change
/// na izbranem kanalu.
List<PoslaniUkaz> ukaziTyros(({int banka, int? lsb, int program}) t, {required int kanal, bool banka = true}) => [
  if (banka)
    PoslaniUkaz(
      MidiUkaz(ime: 'Tyros banka MSB', vrsta: VrstaUkaza.cc, kanal: kanal, stevilka: 0, vrednost: t.banka),
      privzetiIzhod,
    ),
  if (banka && t.lsb != null)
    PoslaniUkaz(
      MidiUkaz(ime: 'Tyros banka LSB', vrsta: VrstaUkaza.cc, kanal: kanal, stevilka: 32, vrednost: t.lsb!),
      privzetiIzhod,
    ),
  PoslaniUkaz(MidiUkaz(ime: 'Tyros program', vrsta: VrstaUkaza.pc, kanal: kanal, stevilka: t.program), privzetiIzhod),
];

/// Ukaz, pripravljen za pošiljanje, z izhodom, na katerega gre.
class PoslaniUkaz {
  const PoslaniUkaz(this.ukaz, this.izhod);
  final MidiUkaz ukaz;
  final String izhod;
}

List<String> razdeliZapis(String s) => [
  for (final d in s.split(';'))
    if (d.trim().isNotEmpty) d.trim(),
];

/// Ukaz, zapisan neposredno: "CC 9 12 127", "PC 7 1", "Nota 10 20 1" ali po SongBooku "3|7|9|12|127".
/// Vrne null, če zapis ni ukaz (torej je ime ukaza ali makra).
MidiUkaz? razcleniUkaz(String t) {
  final s = t.trim();
  // Ukazi za mešalko (»XR …«) in efekti FX (»FX ime gumba«) ne gredo na MIDI.
  if (s.length > 3 && const ['XR ', 'FX '].contains(s.substring(0, 3).toUpperCase())) return MidiUkaz.xr(s);
  if (s.length > 7 && s.substring(0, 7).toUpperCase() == 'GLASBA ') return MidiUkaz.xr(s);
  // Shranjeni položaji luči QLC+ (»LUCI shrani 3«, »LUCI poklici 3«) izvede naprava, ki pošilja MIDI.
  if (s.length > 5 && s.substring(0, 5).toUpperCase() == 'LUCI ') return MidiUkaz.xr(s);
  if (s.startsWith('3|')) {
    final d = s.split('|');
    if (d.length < 4) return null;
    final vrsta = switch (d[1]) {
      '7' => VrstaUkaza.cc,
      '5' => VrstaUkaza.pc,
      '4' => VrstaUkaza.nota,
      _ => null,
    };
    if (vrsta == null) return null;
    final kanal = int.tryParse(d[2]);
    final st = int.tryParse(d[3]);
    if (kanal == null || st == null) return null;
    return MidiUkaz(
      vrsta: vrsta,
      kanal: kanal.clamp(1, 16),
      stevilka: st.clamp(0, 127),
      vrednost: (d.length > 4 ? int.tryParse(d[4]) ?? 127 : 127).clamp(0, 127),
    );
  }
  final d = s.split(RegExp(r'\s+'));
  final vrsta = VrstaUkaza.iz(d.first);
  if (vrsta == null || d.length < 3) return null;
  final kanal = int.tryParse(d[1]);
  final st = int.tryParse(d[2]);
  if (kanal == null || st == null) return null;
  return MidiUkaz(
    vrsta: vrsta,
    kanal: kanal.clamp(1, 16),
    stevilka: st.clamp(0, 127),
    vrednost: (d.length > 3 ? int.tryParse(d[3]) ?? 127 : 127).clamp(0, 127),
  );
}

/// Zapis ukazov v berljivi obliki: kode iz SongBooka (npr. 3|7|15|0|1) postanejo »CC 15 0 1«,
/// klic makra (3|10|Ime) postane ime makra; ostalo ostane, kot je.
String berljivZapis(String zapis) => [
  for (final k in razdeliZapis(zapis))
    if (k.startsWith('3|10|')) k.substring(5) else if (k.startsWith('3|')) razcleniUkaz(k)?.zapis ?? k else k,
].join('; ');

/// Vsi ukazi, makri in imena kanalov zasedbe.
class KnjiznicaMidi {
  KnjiznicaMidi({
    this.ukazi = const [],
    this.makri = const [],
    this.kanali = const {},
    this.gumbi = const [],
    this.barveKanalov = const {},
    this.makriMap = const {},
  });

  factory KnjiznicaMidi.izTabel(Map<String, dynamic> tabele) {
    List<Zapis> t(String ime) => ((tabele[ime] as List?) ?? []).cast<Map<String, dynamic>>();
    return KnjiznicaMidi(
      ukazi: [
        for (final r in t('MIDI ukazi'))
          if (besedilo(r['Ime']).isNotEmpty) MidiUkaz.izVrstice(r),
      ]..sort((a, b) => a.ime.toLowerCase().compareTo(b.ime.toLowerCase())),
      makri: [
        // Stari zapis Makrov (brez ID) ima ukaze po SongBooku; tudi te razumemo.
        for (final r in t('Makri'))
          if (besedilo(r['Ime']).isNotEmpty) Makro.izVrstice(r),
      ]..sort((a, b) => a.ime.toLowerCase().compareTo(b.ime.toLowerCase())),
      kanali: {
        for (final r in t('MIDI kanali'))
          if (int.tryParse(besedilo(r['Kanal'])) case final k? when besedilo(r['Ime']).isNotEmpty)
            k: besedilo(r['Ime']),
      },
      barveKanalov: {
        for (final r in t('MIDI kanali')) ?int.tryParse(besedilo(r['Kanal'])): ?argbIz(besedilo(r['Barva'])),
      },
      gumbi: [
        for (final r in t('MIDI gumbi'))
          if (besedilo(r['Ime']).isNotEmpty) MidiGumb.izVrstice(r),
      ]..sort((a, b) => a.zaporedje.compareTo(b.zaporedje)),
      makriMap: {
        for (final r in t('Mape'))
          if (besedilo(r['Makro ob odprtju']).isNotEmpty) besedilo(r['ID']): besedilo(r['Makro ob odprtju']),
      },
    );
  }

  final List<MidiUkaz> ukazi;
  final List<Makro> makri;
  final Map<int, String> kanali;
  final List<MidiGumb> gumbi;

  /// Barva kanala (0xAARRGGBB), če je nastavljena.
  final Map<int, int> barveKanalov;

  /// Makro ob odprtju vsake pesmi v mapi (ID mape → makro ali ukazi).
  final Map<String, String> makriMap;

  /// Gumbi pri pesmi: najprej splošni, nato gumbi te pesmi.
  List<MidiGumb> gumbiZa(String pesem) => [
    ...gumbi.where((g) => g.pesem.isEmpty),
    ...gumbi.where((g) => g.pesem == pesem),
  ];

  String imeKanala(int kanal) => kanali[kanal] ?? '';

  MidiUkaz? ukaz(String ime) => _najdi(ukazi, ime, (u) => u.ime);
  Makro? makro(String ime) => _najdi(makri, ime, (m) => m.ime);

  static T? _najdi<T>(List<T> s, String ime, String Function(T) imeOd) {
    final i = ime.trim();
    return s.where((x) => imeOd(x) == i).firstOrNull ??
        s.where((x) => imeOd(x).toLowerCase() == i.toLowerCase()).firstOrNull;
  }

  /// Vsa imena, ki jih lahko uporabiš v makru ali pri pesmi.
  List<String> get imena =>
      {...makri.map((m) => m.ime), ...ukazi.map((u) => u.ime)}.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  /// Vsi izhodi, ki jih uporabljajo ukazi in makri (vsaka naprava jih preslika na svoje MIDI naprave).
  List<String> get izhodi => {
    privzetiIzhod,
    ...ukazi.map((u) => u.izhod).where((i) => i.isNotEmpty),
    ...makri.map((m) => m.izhod).where((i) => i.isNotEmpty),
  }.toList();

  /// Razširi zapis (imena in ukaze, ločene s ;) v zaporedje ukazov za pošiljanje.
  /// Ukaz s svojim izhodom gre tja, sicer na izhod makra, sicer na privzetega.
  List<PoslaniUkaz> razsiri(String zapis, {String izhod = ''}) {
    final out = <PoslaniUkaz>[];
    // Makri, ki se trenutno razširjajo: makro, ki kliče samega sebe (tudi posredno), se preskoči.
    final aktivni = <String>{};
    void dodaj(String korak, String podedovan) {
      final s = korak.trim();
      if (s.startsWith('3|10|')) {
        dodaj(s.substring(5), podedovan);
        return;
      }
      final neposredni = razcleniUkaz(s);
      if (neposredni != null) {
        out.add(PoslaniUkaz(neposredni, podedovan.isEmpty ? privzetiIzhod : podedovan));
        return;
      }
      final m = makro(s);
      if (m != null) {
        if (!aktivni.add(m.ime)) return;
        for (final k in m.koraki) {
          dodaj(k, m.izhod.isNotEmpty ? m.izhod : podedovan);
        }
        aktivni.remove(m.ime);
        return;
      }
      final u = ukaz(s);
      if (u != null) {
        out.add(PoslaniUkaz(u, u.izhod.isNotEmpty ? u.izhod : (podedovan.isEmpty ? privzetiIzhod : podedovan)));
      }
    }

    for (final k in razdeliZapis(zapis)) {
      dodaj(k, izhod);
    }
    return out;
  }

  /// Makra s tema imenoma veljata za vse pesmi.
  static const makroOdprtja = 'Ob odprtju vsake pesmi';
  static const makroZaprtja = 'Ob zaprtju vsake pesmi';

  /// Ukazi ob odprtju pesmi: najprej splošni makro, makro mape, nato ukaz pesmi (MIDI ob odprtju),
  /// uvod (MIDI za uvod) in makro ob odprtju.
  /// Brez [uvod] (gumb Uvodi izklopljen) gre vse razen MIDI za uvod.
  List<PoslaniUkaz> obOdprtju(Pesem p, {bool uvod = true}) => razsiri(
    '${makro(makroOdprtja)?.ime ?? ''}; ${makriMap[p.mapa] ?? ''}; '
    '${besedilo(p.vrstica['MIDI ob odprtju'])}; ${uvod ? p.midiZaUvod : ''}; '
    '${besedilo(p.vrstica['Makro ob odprtju'])}',
  );

  /// Ukazi ob zaprtju pesmi: najprej makro pesmi, nato splošni makro.
  List<PoslaniUkaz> obZaprtju(Pesem p) =>
      razsiri('${besedilo(p.vrstica['Makro ob zaprtju'])}; ${makro(makroZaprtja)?.ime ?? ''}');
}

int _stevilo(dynamic v, int privzeto) =>
    v is num ? v.toInt() : int.tryParse(besedilo(v)) ?? double.tryParse(besedilo(v))?.toInt() ?? privzeto;

/// Kaj naredi aplikacija, ko prejme MIDI (npr. z nožnega stikala).
enum DejanjeMidi {
  naslednja('Naslednja pesem'),
  prejsnja('Prejšnja pesem'),
  gor('Gor po seznamu'),
  dol('Dol po seznamu'),
  potrdi('Izberi / potrdi'),
  iskalnik('Odpri iskalnik'),
  cakalnaVrsta('Odpri čakalno vrsto'),
  izbrana('Na izbrano pesem (seznamček)'),
  uvod('MIDI za uvod pesmi'),
  playback('Playback ▶/■'),
  gumb1('Gumb 1 na pesmi', 1),
  gumb2('Gumb 2 na pesmi', 2),
  gumb3('Gumb 3 na pesmi', 3),
  gumb4('Gumb 4 na pesmi', 4),
  gumb5('Gumb 5 na pesmi', 5),
  gumb6('Gumb 6 na pesmi', 6),
  gumb7('Gumb 7 na pesmi', 7),
  gumb8('Gumb 8 na pesmi', 8),
  fx1('FX gumb 1 (izbrana stran)', 0, 1),
  fx2('FX gumb 2', 0, 2),
  fx3('FX gumb 3', 0, 3),
  fx4('FX gumb 4', 0, 4),
  fx5('FX gumb 5', 0, 5),
  fx6('FX gumb 6', 0, 6),
  fx7('FX gumb 7', 0, 7),
  fx8('FX gumb 8', 0, 8),
  fxUstavi('FX: ustavi vse'),
  intercom('Intercom vklop/izklop'),
  intercomDrzi('Intercom: drži za govor (pritisk vklopi, spust izklopi)'),
  intercomVklop('Intercom vklop'),
  intercomIzklop('Intercom izklop'),
  spilej('ŠPILEJ!!'),
  pavza('PAVZA'),
  glasbaPreklopi('Glasba ▶/❚❚'),
  glasbaNaslednja('Glasba: naslednja pesem'),
  obrazLevi('Gobo z obrazom: levi gobo'),
  obrazDesni('Gobo z obrazom: desni gobo'),
  obrazVse('Obraz: vse luči skupaj'),
  obrazIzklop('Gobo z obrazom: izklop'),
  casovnica('Časovnica pesmi ▶/■ (brez playbacka)');

  const DejanjeMidi(this.oznaka, [this.gumb = 0, this.fx = 0]);
  final String oznaka;

  /// Zaporedna številka gumba FX na izbrani strani panela (1 je levo zgoraj), 0 pri ostalih dejanjih.
  final int fx;

  /// Zaporedna številka gumba na trenutni pesmi (1 je prvi z leve), 0 pri ostalih dejanjih.
  final int gumb;
}

/// Spuščena tipka ali pedal (Note Off, nota s hitrostjo 0, CC z vrednostjo 0) kot isti zapis kot sprožilec,
/// npr. "CC 1 64"; za dejanja, ki ob spustu naredijo drugo (intercom: drži za govor). Sicer null.
String? spustIz(List<int> b) {
  if (b.length < 3) return null;
  final vrsta = b[0] & 0xF0;
  final kanal = (b[0] & 0x0F) + 1;
  return switch (vrsta) {
    0x80 => 'Nota $kanal ${b[1]}',
    0x90 when b[2] == 0 => 'Nota $kanal ${b[1]}',
    0xB0 when b[2] == 0 => 'CC $kanal ${b[1]}',
    _ => null,
  };
}

/// Prejeti ukaz kot sprožilec brez vrednosti, npr. "CC 1 64", "Nota 10 20", "PC 1 3".
/// Spuščena tipka (Note Off, nota s hitrostjo 0, CC z vrednostjo 0) ni sprožilec.
String? sprozilecIz(List<int> b) {
  if (b.length < 2) return null;
  final vrsta = b[0] & 0xF0;
  final kanal = (b[0] & 0x0F) + 1;
  return switch (vrsta) {
    0x90 when b.length > 2 && b[2] > 0 => 'Nota $kanal ${b[1]}',
    0xB0 when b.length > 2 && b[2] > 0 => 'CC $kanal ${b[1]}',
    0xC0 => 'PC $kanal ${b[1]}',
    _ => null,
  };
}
