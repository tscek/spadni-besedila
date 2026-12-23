/// Virtualni DCA (iDCA): skupina trakov, ki jih en fejder premika relativno (za enako število dB).
/// [cilj] je 'lr' (glavni fejderji trakov) ali 'aux1'–'aux6' (pošiljanje trakov na ta AUX).
class Idca {
  const Idca({required this.ime, this.cilj = 'lr', this.trakovi = const []});

  factory Idca.izJson(Map<String, dynamic> j) => Idca(
    ime: j['ime']?.toString() ?? '',
    cilj: j['cilj']?.toString() ?? 'lr',
    trakovi: [for (final t in (j['t'] as List?) ?? const []) t.toString()],
  );

  final String ime;
  final String cilj;

  /// ID-ji trakov (npr. ch01, fx1).
  final List<String> trakovi;

  /// Številka AUX-a za cilj 'auxN', 0 za glavni (LR).
  int get aux => cilj.startsWith('aux') ? int.tryParse(cilj.substring(3)) ?? 0 : 0;

  Map<String, dynamic> vJson() => {'ime': ime, 'cilj': cilj, 't': trakovi};

  Idca kopija({String? ime, String? cilj, List<String>? trakovi}) =>
      Idca(ime: ime ?? this.ime, cilj: cilj ?? this.cilj, trakovi: trakovi ?? this.trakovi);
}
