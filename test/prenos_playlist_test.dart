import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:spadni_besedila/api.dart';
import 'package:spadni_besedila/baza.dart';
import 'package:spadni_besedila/shramba/shramba.dart';

void main() {
  test('konec špila: najprej dnevnik na strežnik, nato prenos v Playlist', () async {
    final akcije = <String>[];
    var internet = true;
    final api = Api(
      () async => 'z',
      url: 'https://example.com/exec',
      client: MockClient((r) async {
        if (!internet) throw http.ClientException('brez povezave', r.url);
        final telo = jsonDecode(r.body) as Map<String, dynamic>;
        akcije.add(telo['akcija'] as String);
        return http.Response(jsonEncode(telo['akcija'] == 'prenesiPlaylist' ? {'preneseno': 3} : {'zapisano': 1}), 200);
      }),
    );
    final baza = Baza(shramba: ShrambaIdb(newIdbFactoryMemory()));
    await baza.zabelezi(null, {'pesem': 'a', 'vloga': 'Vodja', 'trajanje': 200});
    expect(await baza.koncajSpil(api), 3);
    expect(akcije, ['dnevnik', 'prenesiPlaylist']);
    expect(baza.dnevnik, isEmpty);

    // Brez interneta ni napake: prenos naredi skripta sama zjutraj, dnevnik počaka na napravi.
    internet = false;
    await baza.zabelezi(null, {'pesem': 'b', 'vloga': 'Vodja', 'trajanje': 200});
    expect(await baza.koncajSpil(api), isNull);
    expect(baza.dnevnik, hasLength(1));
  }, timeout: const Timeout(Duration(seconds: 60)));
}
