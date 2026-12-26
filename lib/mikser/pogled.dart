import 'idca.dart';
import 'mikser.dart';

/// Zavihek v oknu mešalke: ime, mix (0 = LR, 1–6 = AUX) in trakovi v izbranem vrstnem redu.
/// Trakovi so ID-ji trakov (ch01, fx1, fxs1, bus3, lr …) ali »idcaN« (iDCA po vrsti, od 1).
class PogledMikserja {
  const PogledMikserja({required this.id, this.ime = '', this.aux = 0, this.trakovi = const [], this.viden = true});

  factory PogledMikserja.izJson(Map<String, dynamic> j) => PogledMikserja(
    id: j['id']?.toString() ?? '',
    ime: j['ime']?.toString() ?? '',
    aux: ((j['aux'] as num?)?.toInt() ?? 0).clamp(0, 6),
    trakovi: [for (final t in (j['t'] as List?) ?? const []) t.toString()],
    viden: j['v'] != false,
  );

  final String id;

  /// Prazno = privzeto ime (LR ali ime AUX-a z mešalke).
  final String ime;
  final int aux;
  final List<String> trakovi;
  final bool viden;

  /// Privzeti zavihki LR in AUX 1–6 (ne dajo se izbrisati, le skriti).
  bool get privzet => id == 'lr' || RegExp(r'^aux[1-6]$').hasMatch(id);

  Map<String, dynamic> vJson() => {'id': id, 'ime': ime, 'aux': aux, 't': trakovi, 'v': viden};

  PogledMikserja kopija({String? ime, int? aux, List<String>? trakovi, bool? viden}) => PogledMikserja(
    id: id,
    ime: ime ?? this.ime,
    aux: aux ?? this.aux,
    trakovi: trakovi ?? this.trakovi,
    viden: viden ?? this.viden,
  );

  /// Številka iDCA iz ID-ja »idcaN« (null, če ni iDCA).
  static int? stIdca(String id) => id.startsWith('idca') ? int.tryParse(id.substring(4)) : null;

  /// Privzeti zavihki: iDCA za ta mix, izbrani viri (ali vsi) in master. Iz starih nastavitev
  /// (izbrani trakovi, »samo moj AUX«) se prenese, kar je bilo nastavljeno.
  static List<PogledMikserja> privzeti({
    List<String> izbrani = const [],
    List<Idca> skupine = const [],
    int mojAux = 0,
    bool samoMoj = false,
  }) {
    final viri = izbrani.isEmpty ? [for (final t in Trak.viri) t.id] : izbrani;
    final out = [
      for (var a = 0; a <= 6; a++)
        PogledMikserja(
          id: a == 0 ? 'lr' : 'aux$a',
          aux: a,
          viden: !samoMoj || mojAux == 0 || a == mojAux,
          trakovi: [
            for (var i = 0; i < skupine.length; i++)
              if (skupine[i].aux == a) 'idca${i + 1}',
            ...viri,
            a == 0 ? 'lr' : 'bus$a',
          ],
        ),
    ];
    // Moj AUX naj bo prvi, da se okno odpre na njem.
    if (mojAux > 0) out.insert(0, out.removeAt(mojAux));
    return out;
  }
}
