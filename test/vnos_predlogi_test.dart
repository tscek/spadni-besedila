import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/zasloni/vnos_predlogi.dart';

void main() {
  testWidgets('predlogi med pisanjem; izbira ne vzame fokusa; več vrednosti s ;', (t) async {
    final k = TextEditingController();
    final f = FocusNode();
    final izbrani = <String>[];
    var izgubilFokus = false;
    f.addListener(() {
      if (!f.hasFocus) izgubilFokus = true;
    });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: SizedBox(
              width: 140,
              child: VnosPredlogi(
                kontroler: k,
                fokus: f,
                vec: true,
                predlogi: const ['Luči pavza', 'Luči špilej', 'Ob zaprtju vsake pesmi'],
                ikona: (x) => const Icon(Icons.playlist_play),
                izbrano: izbrani.add,
                polje: (c, kk, ff, vsi) => TextField(
                  key: const ValueKey('vnos'),
                  controller: kk,
                  focusNode: ff,
                  decoration: InputDecoration(suffixIcon: vsi),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('vnos')));
    await t.enterText(find.byKey(const ValueKey('vnos')), 'luci');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('predlog-Luči pavza')), findsOneWidget);
    expect(find.byKey(const ValueKey('predlog-Ob zaprtju vsake pesmi')), findsNothing);
    await t.tap(find.byKey(const ValueKey('predlog-Luči špilej')));
    await t.pumpAndSettle();
    expect(k.text, 'Luči špilej');
    expect(izbrani, ['Luči špilej']);
    expect(izgubilFokus, isFalse);

    // Gumb »pokaži vse« doda ločilo in pokaže vse predloge; izbira doda drugo vrednost.
    await t.tap(find.byTooltip('Pokaži vse'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('predlog-Ob zaprtju vsake pesmi')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('predlog-Ob zaprtju vsake pesmi')));
    await t.pumpAndSettle();
    expect(k.text, 'Luči špilej; Ob zaprtju vsake pesmi');
  });
}
