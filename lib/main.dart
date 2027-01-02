import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'api.dart';
import 'config.dart';
import 'baza.dart';
import 'celozaslonsko_web.dart' if (dart.library.io) 'celozaslonsko_io.dart';
import 'posodobitev.dart';
import 'posodobitev_windows_web.dart' if (dart.library.io) 'posodobitev_windows_io.dart';
import 'prijava.dart';
import 'spil/spil.dart';
import 'efekti.dart';
import 'uvodi.dart';
import 'zvok_spila.dart';
import 'zasloni/intercom_okvir.dart';
import 'zasloni/nadzorna_plosca.dart';
import 'zasloni/ohranjevalnik.dart';
import 'zasloni/pesem_zaslon.dart';
import 'zasloni/prijava_zaslon.dart';
import 'midi/midi.dart';
import 'glasba/glasba.dart';
import 'midi/luci.dart';
import 'stikalo/nozno_stikalo.dart';
import 'zasloni/stikalo_zaslon.dart';
import 'midi/ukazi.dart' show DejanjeMidi, VrstaUkaza, privzetiIzhod, razdeliZapis;
import 'mikser/mikser.dart';
import 'nastavitve.dart';
import 'odigrane.dart';
import 'risbe.dart';
import 'runda.dart';
import 'snemanje.dart';
import 'tipkovnica.dart';
import 'zasloni/orodja.dart' show sproziRundo;
import 'govor/govor.dart';
import 'zasloni/mikser_okno.dart';
import 'zasloni/seznam_zaslon.dart';
import 'zasloni/tehnik_zaslon.dart';
import 'zasloni/spil_zaslon.dart';
import 'zasloni/nastavitve_gumbov.dart';
import 'zasloni/efekti_zaslon.dart' show EfektiZaslon;
import 'zasloni/mikser_nastavitve.dart' show MikserNastavitveZaslon;
import 'zasloni/midi_zaslon.dart' show MidiNastavitveZaslon;
import 'zasloni/pika_spila.dart';
import 'tempo/poslusanje_tempa.dart';
import 'luci/obraz_gobo.dart';
import 'zasloni/obraz_gobo_zaslon.dart' show ObrazGoboVrstica;
import 'casovnica.dart';

Future<void> main(List<String> argumenti) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Windows: nova različica iz začasne mape zamenja datoteke in zažene posodobljeno aplikacijo.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) await dokoncajNamestitev(argumenti);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) await popraviNastavitve();
  await zacniCelozaslonsko();
  final prijava = Prijava();
  final baza = Baza();
  final posodobitev = Posodobitev();
  final spil = Spil()..baza = baza;
  // Nastavitve najprej: lokalna kopija baze takoj upošteva izbrano zasedbo (mape in pesmi druge zasedbe skrite).
  await Nastavitve.aplikacija.nalozi();
  await baza.nalozi();
  await Odigrane.aplikacija.nalozi();
  await Predloge.aplikacija.nalozi();
  await Runda.aplikacija.nalozi();
  // Bližnjice tipkovnice (tudi nožno stikalo BT) sprožijo ista dejanja kot nožno stikalo MIDI.
  await Tipkovnica.aplikacija.nalozi();
  // Snemanje špila: kosi, ki še niso na Drivu, gredo, ko je član prijavljen.
  if (!Config.prekoVodje) {
    SnemanjeSpila.aplikacija
      ..baza = baza
      ..api = (() => prijava.prijavljen ? Api(prijava.zeton) : null)
      ..imeNaprave = kIsWeb ? 'Splet' : defaultTargetPlatform.name;
    await SnemanjeSpila.aplikacija.nalozi();
  }
  // Uho in playback na špilu: playback, ki ga zahteva druga naprava, igra tu (če ta naprava predvaja playback).
  ZvokSpila.aplikacija
    ..predvajajTu = (id) async {
      final p = baza.pesem(id);
      if (p != null) await Predvajanje.playback.preklopi(baza, prijava.prijavljen ? Api(prijava.zeton) : null, p);
    }
    ..povezi();
  // FX panel: efekte predvaja naprava z vklopljenimi efekti (PC); postavitev in XY pad sta skupna vsem.
  Api? apiZaEfekte() => prijava.prijavljen ? Api(prijava.zeton) : null;
  Efekti.aplikacija
    ..bajti = ((id) => baza.bajtiEfekta(apiZaEfekte(), id))
    ..postavitev = (() => baza.fx)
    ..knjiznica = (() => baza.efekti)
    // MIDI gumbov FX gre na špilu na napravo »FX MIDI iz te naprave«.
    ..midi = ((ukazi) => ZvokSpila.aplikacija.posljiMidiZapis(ukazi, baza.midi));
  ZvokSpila.aplikacija.knjiznica = () => baza.midi;
  // Gumba runde (ŠPILEJ!!, PAVZA) sta enotna za zasedbo: iz baze, nastavi ju administrator.
  void gumbaRunde() => Nastavitve.aplikacija.prevzemiGumbeRunde(baza.gumbRunde(true), baza.gumbRunde(false));
  baza.addListener(gumbaRunde);
  gumbaRunde();
  // Mešalka XR18: upravlja jo vodja (ali naprava z »Mešalka iz te naprave«), drugi prek vodje.
  Mikser.aplikacija.smeNeposredno = () =>
      !Config.prekoVodje && (spil.vloga != VlogaSpila.sledilec || Nastavitve.aplikacija.mikserTu);
  Midi.aplikacija.xr = (zapis, samodejno) {
    // Vse luči skupaj (XY pad, obraz) in vrnitev centra izvede naprava, ki pošilja MIDI.
    if (Midi.aplikacija.izvediLuci(zapis)) return;
    if (zapis.toUpperCase().startsWith('LUCI OBRAZ')) {
      // Gobo z obrazom: makro »LUCI obraz L|D|vse|stop«, s »preklop« vklop ali izklop (naprava s kamero).
      final b = zapis.substring(10).trim().toUpperCase().split(RegExp(r'\s+'));
      final kaj = b.first == 'STOP' ? 'stop' : b.first;
      final preklop = b.contains('PREKLOP');
      ZvokSpila.aplikacija.obraz(preklop && ZvokSpila.aplikacija.obrazVklopljen ? 'stop' : kaj);
      return;
    }
    if (zapis.toUpperCase().startsWith('GLASBA ')) {
      Glasba.aplikacija.izvediZapis(zapis, samodejno: samodejno);
      return;
    }
    if (zapis.toUpperCase().startsWith('FX ')) {
      // Efekt FX iz makra: kot pritisk gumba na FX panelu (samodejno samo na vodji, da ne igra večkrat).
      if (samodejno && (Config.prekoVodje || spil.vloga == VlogaSpila.sledilec)) return;
      final ime = zapis.substring(3).trim().toLowerCase();
      final g = Efekti.aplikacija.postavitev().gumbi.where((g) => g.ime.trim().toLowerCase() == ime).firstOrNull;
      if (g != null) Efekti.aplikacija.klik(g.id).ignore();
      return;
    }
    Mikser.aplikacija.izvediZapis(zapis, samodejno: samodejno);
  };
  MikserOkno.jeAdmin = () => baza.jeAdministrator;
  // Tempo iz zvoka (AUX prek USB) za takt MIDI, če je izbran v nastavitvah MIDI.
  Midi.aplikacija
    ..tempoIzZvoka = (() => Nastavitve.aplikacija.tempoIzZvoka)
    ..tempoZvoka = (() => PoslusanjeTempa.aplikacija.bpm)
    ..namigTempa = ((bpm) => PoslusanjeTempa.aplikacija.namig = bpm);
  PoslusanjeTempa.aplikacija.uskladi().ignore();
  // Časovnica pesmi: ukazi ob playbacku ali ob štartu z nožnim stikalom.
  IzvajanjeCasovnice.aplikacija
    ..pesem = baza.pesem
    ..knjiznica = (() => baza.midi)
    ..povezi();
  Midi.aplikacija.casovnica = () => IzvajanjeCasovnice.aplikacija.preklopiRocno(Midi.aplikacija.odprtaPesem?.id);
  // Gobo z obrazom: ukaz z nožnega stikala ali makra gre na napravo s kamero; preset luči ga izklopi.
  ObrazGobo.aplikacija.knjiznica = () => baza.midi;
  ZvokSpila.aplikacija.obrazTu = (kaj) => ObrazGobo.aplikacija.ukaz(kaj).ignore();
  Midi.aplikacija
    ..obraz = ZvokSpila.aplikacija.obraz
    ..obPresetuLuci = () {
      if (ZvokSpila.aplikacija.obrazVklopljen) ZvokSpila.aplikacija.obraz('stop');
    };
  // Nožna stikala s profili (meniji, dolg in dvojni pritisk, para): ukazi kot v makrih ali dejanja aplikacije.
  final stikala = NoznaStikala.aplikacija;
  Midi.aplikacija.noznoStikalo = stikala.prejmi;
  stikala
    ..izvedi = (zapis) {
      final midi = <String>[];
      void poslji() {
        if (midi.isEmpty) return;
        ZvokSpila.aplikacija.posljiMidiZapis(midi.join('; '), baza.midi).ignore();
        midi.clear();
      }

      for (final del in razdeliZapis(zapis)) {
        final b = del.split(RegExp(r'\s+'));
        if (b.first.toUpperCase() == 'DEJANJE' && b.length > 1) {
          poslji();
          final d = DejanjeMidi.values.where((x) => x.name.toLowerCase() == b[1].toLowerCase()).firstOrNull;
          if (d != null) Midi.aplikacija.sprozi(d);
        } else {
          midi.add(del);
        }
      }
      poslji();
    }
    ..obShrani = (j) => baza.shraniMojoNastavitev(apiZaEfekte(), NoznaStikala.kljuc, j).ignore();
  stikala.nalozi().then((_) {
    void izBaze() => stikala.prevzemi(baza.mojeNastavitve[NoznaStikala.kljuc] ?? '');
    baza.addListener(izBaze);
    izBaze();
  }).ignore();
  // Dolg pritisk na gumb zgoraj odpre njegove nastavitve.
  NastavitveGumbov.odpri = (context, kaj) {
    final api = prijava.prijavljen ? Api(prijava.zeton) : null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => switch (kaj) {
          NastavitevGumba.fx => EfektiZaslon(baza: baza, api: apiZaEfekte),
          NastavitevGumba.mikser => MikserNastavitveZaslon(baza: baza, api: api),
          NastavitevGumba.nadzorna => const NadzornaNastavitveZaslon(),
          NastavitevGumba.midi => MidiNastavitveZaslon(baza: baza),
          NastavitevGumba.stikalo => NastavitveStikalZaslon(baza: baza),
        },
      ),
    );
  };
  Govor.aplikacija.mojeIme = () => baza.imeClana;
  Mikser.aplikacija
    ..jeTehnik = (() => baza.jeTonskiTehnik)
    ..mojeIme = (() => baza.imeClana)
    // Intercom je nastavitev člana (velja na vseh njegovih napravah).
    ..intercomZapis = (() => baza.mojeNastavitve[Mikser.kljucIntercoma] ?? Nastavitve.aplikacija.intercomUkazi)
    ..razsiriXr = ((z) => [for (final u in baza.midi.razsiri(z)) ?u.ukaz.xr].join('; '));
  Midi.aplikacija.intercom = Mikser.aplikacija.intercom;
  Midi.aplikacija.runda = (pavzo) => sproziRundo(baza, pavzo);
  // Merilniki signala samo, ko je okno mešalke odprto.
  MikserPrikaz.odprt.addListener(() => Mikser.aplikacija.merilniki(MikserPrikaz.odprt.value));
  // Glasba med pavzami (predvaja računalnik).
  Glasba.aplikacija.pripravi();
  Midi.aplikacija.glasba = (d) =>
      d == DejanjeMidi.glasbaNaslednja ? Glasba.aplikacija.naslednjaPesem() : Glasba.aplikacija.preklopi();
  String? biloPlayback;
  ZvokSpila.aplikacija.addListener(() {
    final p = ZvokSpila.aplikacija.playback;
    // Playback pesmi (npr. prvi ples): glasba utihne.
    if (p != null && p != biloPlayback) Glasba.aplikacija.utisajZaPlayback();
    biloPlayback = p;
  });
  var nastavitveGlasbe = '';
  var playlisteGlasbe = Nastavitve.aplikacija.glasbaPlayliste;
  Nastavitve.aplikacija.addListener(() {
    final n = Nastavitve.aplikacija;
    if (n.glasbaPlayliste != playlisteGlasbe) {
      playlisteGlasbe = n.glasbaPlayliste;
      Glasba.aplikacija.playlisteSpremenjene();
    }
    final z = '${n.glasbaIzhod}|${n.glasbaMono}|${n.glasbaIzenaci}';
    if (z != nastavitveGlasbe) {
      if (nastavitveGlasbe.isNotEmpty) Glasba.aplikacija.osveziNastavitve().ignore();
      nastavitveGlasbe = z;
    }
  });
  // ŠPILEJ!!: intercomi se izklopijo, da noben mikrofon ne ostane brez ozvočenja.
  var bilaPavza = Runda.aplikacija.pavza;
  Runda.aplikacija.addListener(() {
    final p = Runda.aplikacija.pavza;
    if (p == false && bilaPavza != false) Mikser.aplikacija.izklopiIntercome();
    bilaPavza = p;
  });
  void preveriMikser() => Mikser.aplikacija.preveri().ignore();
  spil.addListener(preveriMikser);
  Nastavitve.aplikacija.addListener(preveriMikser);
  preveriMikser();
  Midi.aplikacija.nastavitveTyros = () => baza.tyros;
  Midi.aplikacija.obSpremembiXy = (n) async {
    final api = apiZaEfekte();
    if (api != null && baza.jeAdministrator) await baza.shraniFx(api, baza.fx.kopija(xy: n));
  };
  // Shranjeni položaji luči (1–10 in center) so skupni: shrani jih administrator v FX.
  String izhodLuci(int cc) {
    for (final u in baza.midi.ukazi) {
      if (u.kanal == ShranjeneLuci.kanal && u.vrsta == VrstaUkaza.cc && u.stevilka == cc && u.izhod.isNotEmpty) {
        return u.izhod;
      }
    }
    return privzetiIzhod;
  }

  Midi.aplikacija.izhodLuci = izhodLuci;
  Midi.aplikacija.obShraniLuci = (j) {
    final api = apiZaEfekte();
    if (api != null && baza.jeAdministrator) {
      baza.shraniFx(api, baza.fx.kopija(luci: j)).catchError((_) {}).ignore();
    }
  };
  var podpisFx = '';
  var xyPoslan = false;
  void obFx() {
    final fx = baza.fx;
    Midi.aplikacija.prevzemiLuci(fx.luci);
    if (fx.xy case final xy?) {
      Midi.aplikacija.prevzemiXy(xy);
    } else if (baza.jeAdministrator && Midi.aplikacija.xy.nastavljen && !xyPoslan) {
      // XY pad, nastavljen še pred skupnim FX (samo na napravi administratorja), se enkrat pošlje vsem.
      final api = apiZaEfekte();
      if (api != null) {
        xyPoslan = true;
        baza.shraniFx(api, fx.kopija(xy: Midi.aplikacija.xy)).catchError((_) => xyPoslan = false).ignore();
      }
    }
    final podpis = '${fx.vBesedilo()}|${baza.efekti.map((e) => '${e.id}:${e.datoteka}').join(',')}';
    if (podpis == podpisFx) return;
    podpisFx = podpis;
    if (Nastavitve.aplikacija.predvajajEfekte) {
      Efekti.aplikacija.pozabiNalozene();
      Efekti.aplikacija.pripravi().ignore();
    }
  }

  baza.addListener(obFx);
  obFx();
  Nastavitve.aplikacija.addListener(_zaslonPrizgan);
  Nastavitve.aplikacija.addListener(_usmeritev);
  _usmeritev();
  if (Config.samoKlicaji) {
    // iPad prek vodje MIDI nima in ga tudi ne sme pošiljati vodji (zaklenjeno za neprijavljene).
  } else {
    // MIDI naprave, če je MIDI na tej napravi vklopljen (Nastavitve → MIDI).
    // Nato skupni XY pad iz baze (lokalna kopija je le rezerva).
    Midi.aplikacija.nalozi().then((_) => obFx()).ignore();
  }
  // Risbe se pošiljajo na strežnik sproti, kadar je član prijavljen.
  // Ob prijavi preverimo tudi, ali je na voljo nova različica aplikacije.
  var prijavljen = false;
  prijava.addListener(() {
    if (Config.prekoVodje) return;
    final api = prijava.prijavljen ? Api(prijava.zeton) : null;
    baza.risbe.api = api;
    baza.risbeClanov.api = api;
    if (api != null && !prijavljen) {
      posodobitev.preveri(api);
      // Vodja: kar so člani narisali na zadnjem špilu, gre zdaj na Drive.
      if (baza.smeVoditi) baza.risbeClanov.posljiNeposlane().ignore();
      SnemanjeSpila.aplikacija.poslji().ignore();
      // Spremembe pesmi in besedil, shranjene brez interneta.
      if (baza.neposlano.isNotEmpty) baza.posljiNeposlano(api).ignore();
      // Ob zagonu (ali prijavi) osveži v ozadju; na novi napravi vedno, sicer ne med špilom.
      if (baza.pesmi.isEmpty || !spil.naSpilu) samodejnoOsvezi(baza, api);
    }
    prijavljen = api != null;
  });
  // Vrnitev v aplikacijo: osveži, če je od zadnje osvežitve minilo več kot 15 minut (ne med špilom).
  AppLifecycleListener(
    onResume: () {
      if (Config.prekoVodje || !prijava.prijavljen || spil.naSpilu) return;
      final z = _zadnjaSamodejna;
      if (z != null && DateTime.now().difference(z) < const Duration(minutes: 15)) return;
      samodejnoOsvezi(baza, Api(prijava.zeton));
    },
  );
  if (Config.prekoVodje) {
    // iPad na špilu: aplikacija in podatki pridejo od vodje, sledimo mu takoj.
    // Risbe člana, ki se je na tem iPadu že predstavil (izbira imena), pridejo od vodje.
    final api = apiNaSpilu(await clanNaSpilu());
    baza.risbe.api = api;
    baza.osvezi(api);
    spil.sledi(Uri.parse('ws://${Uri.base.host}:${Uri.base.port}/ws'));
  } else {
    // Stalna vloga naprave (vodja ali sledilec), nastavljena z gumbom Špil.
    zacniPrivzetoVlogo(spil, baza);
  }
  final navigator = GlobalKey<NavigatorState>();
  if (!Config.prekoVodje) SamodejnoSledenje(spil: spil, baza: baza, prijava: prijava, navigator: navigator);
  // Obvestila špila (npr. rezervni vodja je prevzel vodenje).
  // Vloga Auto: naprava se je sama povezala z vodjo; Prekini jo pusti samo do ponovnega zagona.
  // Ključ za internet pride s prvo osvežitvijo: Auto takrat začne iskati vodjo tudi prek interneta.
  baza.addListener(() {
    if (spil.ponujaj && spil.vloga == VlogaSpila.nic) spil.isciVodjoVOzadju();
  });
  // iPad je vprašal po risbah člana, za katerega vodja nima nobene.
  final opozorjeniBrezRisb = <String>{};
  RisbeClanov.brezRisb.addListener(() {
    final clan = RisbeClanov.brezRisb.value;
    if (clan == null) return;
    RisbeClanov.brezRisb.value = null;
    if (!opozorjeniBrezRisb.add(clan)) return; // enkrat na zagon
    sporocila.currentState?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          'Za člana ${baza.imeClanaZ(clan)} ta naprava nima risb. Osveži jo z internetom, da jih prenese '
          '(stanje: ⋮ → Stanje naprave).',
        ),
      ),
    );
  });
  // Ob povezavi z vodjo (tudi ob samodejnem preklopu WiFi ↔ internet) kratko obvestilo, ki izgine samo.
  String? prejsnjaPovezava;
  spil.ponujenVodja.addListener(() => spil.ponujenVodja.value = null);
  spil.addListener(() {
    final zdaj = spil.vloga == VlogaSpila.sledilec && spil.povezan ? (spil.prekInterneta ? 'internet' : 'wifi') : null;
    if (zdaj == prejsnjaPovezava) return;
    prejsnjaPovezava = zdaj;
    if (zdaj == null) return;
    sporocila.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('obvestilo-povezan'),
          persist: false,
          duration: const Duration(seconds: 4),
          content: Text(zdaj == 'internet' ? 'Povezan z vodjo prek interneta' : 'Povezan z vodjo prek WiFi-ja'),
          action: SnackBarAction(
            label: 'Prekini',
            onPressed: () {
              if (spil.vloga == VlogaSpila.sledilec) spil.ustavi();
            },
          ),
        ),
      );
  });
  // Naprava je bila sama in je spremenila čakalno vrsto: ob povezavi vpraša člana na njej, katera velja.
  spil.razlicnaVrsta.addListener(() {
    final r = spil.razlicnaVrsta.value;
    final c = navigator.currentContext;
    if (r == null || c == null) return;
    spil.razlicnaVrsta.value = null;
    vprasajZaVrsto(c, spil, moja: r.moja, vodjeva: r.vodjeva);
  });
  spil.obvestilo.addListener(() {
    final o = spil.obvestilo.value;
    if (o == null) return;
    sporocila.currentState?.showSnackBar(SnackBar(content: Text(o), duration: const Duration(seconds: 8)));
    spil.obvestilo.value = null;
  });
  // Kdo je odprl pesem za vse (sledilec s pravico obračanja): kratek napis pri vodji in sledilcih.
  spil.odprl.addListener(() {
    final o = spil.odprl.value;
    if (o == null) return;
    final naslov = baza.pesem(o.pesem)?.naslov ?? '';
    sporocila.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Odprl: ${o.kdo}${naslov.isEmpty ? '' : ' · $naslov'}'),
          duration: const Duration(seconds: 3),
        ),
      );
    spil.odprl.value = null;
  });
  // Vodja: sledilec s pravico je izbral pesem za vse; odpre se tudi pri vodji (in se tako pošlje vsem).
  spil.zahtevanaPesem.addListener(() {
    final s = spil.zahtevanaPesem.value;
    final p = s == null ? null : baza.pesem(s.pesem);
    if (p == null) return;
    spil.zahtevanaPesem.value = null;
    // Nadzorna plošča: besedila ne odpre, pesem le pokaže (in pošlje) vsem.
    if (NadzornaPlosca.odprtih.value > 0) return spil.prikazujem(s!);
    navigator.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => PesemZaslon(pesem: p, baza: baza, prijava: prijava, spil: spil, stanje: s),
      ),
    );
  });
  // Povezava s ?pesem=<ID> (spletna različica): ko je pesem v lokalni kopiji, se odpre.
  if (Config.pesemIzPovezave case final id? when !Config.prekoVodje) {
    void odpriIzPovezave() {
      final p = baza.pesem(id);
      final nav = navigator.currentState;
      if (p == null || nav == null) return;
      baza.removeListener(odpriIzPovezave);
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => PesemZaslon(pesem: p, baza: baza, prijava: prijava, spil: spil),
        ),
      );
    }

    baza.addListener(odpriIzPovezave);
    WidgetsBinding.instance.addPostFrameCallback((_) => odpriIzPovezave());
  }
  // Med igranjem se zaslon ne sme ugasniti: ob zagonu in ob vsaki vrnitvi v aplikacijo.
  _zaslonPrizgan();
  AppLifecycleListener(onResume: _zaslonPrizgan);
  runApp(SpadniBesedila(prijava: prijava, baza: baza, posodobitev: posodobitev, spil: spil, navigator: navigator));
  // Prijava se preveri v ozadju; seznam pesmi iz lokalne kopije je takoj na voljo tudi brez interneta.
  prijava.zacni();
}

/// Tema aplikacije; gumbi v orodni vrstici so lahko večji (Nastavitve → Velikost gumbov).
ThemeData _tema(Brightness svetlost) {
  final n = Nastavitve.aplikacija;
  final f = n.velikostGumbov;
  final ikone = IconThemeData(size: 24 * f);
  var barve = ColorScheme.fromSeed(seedColor: Color(barveTeme[n.barvaTeme].$2), brightness: svetlost);
  // Črna za oder: čisto črno ozadje, ki v temi manj sveti.
  final crna = svetlost == Brightness.dark && n.tema == TemaAplikacije.crna;
  if (crna) {
    barve = barve.copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF0A0A0A),
      surfaceContainer: const Color(0xFF111111),
      surfaceContainerHigh: const Color(0xFF181818),
      surfaceContainerHighest: const Color(0xFF222222),
    );
  }
  return ThemeData(
    colorScheme: barve,
    scaffoldBackgroundColor: crna ? Colors.black : null,
    fontFamily: 'Roboto',
    appBarTheme: f == 1
        ? null
        : AppBarTheme(toolbarHeight: kToolbarHeight * f, iconTheme: ikone, actionsIconTheme: ikone),
  );
}

/// Zaklep usmeritve (Android; drugje brez učinka).
Usmeritev? _zadnjaUsmeritev;
void _usmeritev() {
  final u = Nastavitve.aplikacija.usmeritev;
  if (u == _zadnjaUsmeritev) return;
  _zadnjaUsmeritev = u;
  SystemChrome.setPreferredOrientations(switch (u) {
    Usmeritev.samodejno => const [],
    Usmeritev.pokoncno => const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown],
    Usmeritev.lezece => const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
  }).catchError((_) {});
}

DateTime? _zadnjaSamodejna;

/// Osvežitev v ozadju (ob zagonu, vrnitvi v aplikacijo); napaka se pokaže le v stanju osveževanja.
void samodejnoOsvezi(Baza baza, Api api) {
  _zadnjaSamodejna = DateTime.now();
  baza.osvezi(api, samodejno: true).catchError((_) {});
}

void _zaslonPrizgan() => WakelockPlus.toggle(enable: Nastavitve.aplikacija.zaslonPrizgan).catchError((_) {});

/// Brskalnik (Safari) dovoli prižgan zaslon šele po dotiku, zato ga ob dotiku zahtevamo znova, če ga še nima.
Future<void> _zaslonPrizganObDotiku() async {
  try {
    if (Nastavitve.aplikacija.zaslonPrizgan && !await WakelockPlus.enabled) await WakelockPlus.enable();
  } catch (_) {}
}

/// Za sporočila, ki ne pripadajo enemu zaslonu (npr. zavrnjena sprememba, poslana v ozadju).
final sporocila = GlobalKey<ScaffoldMessengerState>();

class SpadniBesedila extends StatelessWidget {
  const SpadniBesedila({
    super.key,
    required this.prijava,
    required this.baza,
    required this.posodobitev,
    required this.spil,
    this.navigator,
  });

  final Prijava prijava;
  final Baza baza;
  final Posodobitev posodobitev;
  final Spil spil;
  final GlobalKey<NavigatorState>? navigator;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: kIsWeb ? (_) => _zaslonPrizganObDotiku() : null,
      child: ListenableBuilder(listenable: Nastavitve.aplikacija, builder: (context, _) => _aplikacija()),
    );
  }

  Widget _aplikacija() {
    baza.obZavrnjenem ??= (sporocilo) =>
        sporocila.currentState?.showSnackBar(SnackBar(content: Text(sporocilo), duration: const Duration(seconds: 8)));
    return MaterialApp(
      navigatorKey: navigator,
      scaffoldMessengerKey: sporocila,
      title: 'Špadni besedila',
      debugShowCheckedModeBanner: false,
      // Ob PAVZI ohranjevalnik zaslona z uro in nastopom čez vse zaslone.
      builder: (context, child) => Stack(
        children: [
          Ohranjevalnik(baza: baza, child: child ?? const SizedBox.shrink()),
          const Positioned.fill(child: IntercomOkvir()),
          // Stanje špila, ko gumb Špil ni viden (skrit levo v vrstici ali na zaslonu brez njega).
          Positioned(left: 0, top: 0, child: PikaSpila(spil: spil)),
          const Positioned(left: 0, right: 0, bottom: 0, child: Center(child: ObrazGoboVrstica())),
          // Pogled nožnega stikala spodaj (pripet ali za 5 s po pritisku).
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Center(
              child: PogledStikala(
                nastavitve: () => navigator?.currentState?.push(
                  MaterialPageRoute<void>(builder: (_) => NastavitveStikalZaslon(baza: baza)),
                ),
              ),
            ),
          ),
        ],
      ),
      themeMode: switch (Nastavitve.aplikacija.tema) {
        TemaAplikacije.samodejno => ThemeMode.system,
        TemaAplikacije.svetla => ThemeMode.light,
        _ => ThemeMode.dark,
      },
      theme: _tema(Brightness.light),
      darkTheme: _tema(Brightness.dark),
      home: ListenableBuilder(
        listenable: Listenable.merge([prijava, baza, posodobitev]),
        builder: (context, _) {
          if (Config.prekoVodje) {
            return ZahtevajClana(
              baza: baza,
              child: SledilecZaslon(spil: spil, baza: baza, prijava: prijava, koren: true),
            );
          }
          if (!prijava.prijavljen && baza.pesmi.isEmpty) {
            return PrijavaZaslon(prijava: prijava);
          }
          // Tonski tehnik: samo mešalka (in besedilo trenutne pesmi).
          if (baza.jeTonskiTehnik) return TehnikZaslon(baza: baza, prijava: prijava, spil: spil);
          return SeznamZaslon(prijava: prijava, baza: baza, posodobitev: posodobitev, spil: spil);
        },
      ),
    );
  }
}
