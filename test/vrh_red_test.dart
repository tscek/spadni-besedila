import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spadni_besedila/nastavitve.dart';

void main() {
  test('vrstni red gumbov zgoraj: shrani, manjkajoči na koncu, gre v nastavitve pogleda za vse', () async {
    SharedPreferences.setMockInitialValues({
      'vrh_red': ['spil', 'tehnik'],
    });
    final n = Nastavitve();
    await n.nalozi();
    expect(n.vrhRed.take(2), [GumbVrha.spil, GumbVrha.tehnik]);
    expect(n.vrhRed.length, GumbVrha.values.length);
    expect(n.poVrstnemRedu({GumbVrha.runda: 'R', GumbVrha.spil: 'S'}), ['S', 'R']);
    await n.nastaviVrhRed([GumbVrha.runda, GumbVrha.spil, GumbVrha.tehnik, GumbVrha.osvezi, GumbVrha.setliste]);
    final pogled = jsonDecode(await n.izvoziPogled()) as Map;
    expect(pogled['vrh_red'], ['runda', 'spil', 'tehnik', 'osvezi', 'setliste']);
  });
}
