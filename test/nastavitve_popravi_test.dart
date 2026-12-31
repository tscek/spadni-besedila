import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spadni_besedila/posodobitev_windows_io.dart';

void main() {
  test('pokvarjena datoteka nastavitev (same ničle) se umakne, dobra ostane', () async {
    final mapa = await Directory.systemTemp.createTemp('nast-');
    addTearDown(() => mapa.delete(recursive: true));
    final f = File('${mapa.path}${Platform.pathSeparator}shared_preferences.json');
    await f.writeAsString('{"flutter.a":1}');
    expect(await popraviNastavitve(mapa), isFalse);
    expect(await f.exists(), isTrue);
    await f.writeAsBytes(List.filled(7000, 0));
    expect(await popraviNastavitve(mapa), isTrue);
    expect(await f.exists(), isFalse);
    expect(mapa.listSync().single.path, contains('pokvarjena'));
  });
}
