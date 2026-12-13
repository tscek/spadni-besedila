import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/models.dart';

void main() {
  PosnetekPesmi p(String deljenoDo) => PosnetekPesmi.izVrstice({'ID': 'p1', 'Pesem': 's1', 'Deljeno do': deljenoDo});

  test('deljen: prazno ni deljen, brez roka je deljen', () {
    expect(p('').deljen, isFalse);
    expect(p('brez roka').deljen, isTrue);
  });

  test('deljen: rok v prihodnosti velja, potekel ne', () {
    final jutri = DateTime.now().toUtc().add(const Duration(days: 1)).toIso8601String();
    final vceraj = DateTime.now().toUtc().subtract(const Duration(days: 1)).toIso8601String();
    expect(p(jutri).deljen, isTrue);
    expect(p(vceraj).deljen, isFalse);
  });

  test('vVrstico ohrani Deljeno do', () {
    expect(p('brez roka').vVrstico()['Deljeno do'], 'brez roka');
    expect(p('').vVrstico().containsKey('Deljeno do'), isFalse);
  });
}
