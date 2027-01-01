import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/zasloni/pika_spila.dart';

void main() {
  testWidgets('vidnost gumba Špil: viden, odrinjen iz pomične vrstice, pod drugim zaslonom', (t) async {
    final pomik = ScrollController();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: SizedBox(
              width: 100,
              child: SingleChildScrollView(
                controller: pomik,
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: Row(
                  children: [
                    const SledenjeVidnosti(child: SizedBox(width: 40, height: 40)),
                    for (var i = 0; i < 5; i++) const SizedBox(width: 40, height: 40),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
    expect(VidnostSpila.skrit.value, isTrue); // levo, izven vidnega dela
    pomik.jumpTo(pomik.position.maxScrollExtent);
    await t.pump();
    await t.pump();
    expect(VidnostSpila.skrit.value, isFalse);
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await t.pumpAndSettle();
    expect(VidnostSpila.skrit.value, isTrue);
  });
}
