import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/models.dart';
import 'package:spadni_besedila/zasloni/iskalnik_pesmi.dart';

void main() {
  testWidgets('iskalnik: puščice ne premikajo fokusa po vrsticah, Enter doda samo eno pesem', (tester) async {
    final pesmi = [
      for (final n in ['A', 'B', 'C', 'D']) Pesem.izVrstice({'ID': n, 'Naslov': n}),
    ];
    final odprte = <String>[];
    final kljuc = GlobalKey<IzbiraPesmiState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const TextField(autofocus: true),
              Expanded(
                child: IzbiraPesmi(key: kljuc, pesmi: pesmi, odpri: (p) => odprte.add(p.id)),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Vrstice niso v verigi fokusa (Tab in puščice ne pridejo nanje).
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final fokus = FocusManager.instance.primaryFocus?.context;
    expect(fokus == null ? false : fokus.findAncestorWidgetOfExactType<ListTile>() != null, isFalse);

    kljuc.currentState!.premakni(1);
    kljuc.currentState!.premakni(1);
    // Bližnjica Enter in potrditev polja prideta skoraj hkrati.
    kljuc.currentState!.potrdi();
    kljuc.currentState!.potrdi();
    expect(odprte, ['B']);
    // Klik z miško še vedno deluje.
    await tester.tap(find.text('D'));
    expect(odprte, ['B', 'D']);
  });
}
