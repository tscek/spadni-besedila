import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spadni_besedila/posodobitev.dart';

void main() {
  test('Windows: najnovejša gradnja z GitHub Releases', () async {
    final p = Posodobitev(
      github: MockClient(
        (r) async => http.Response(
          jsonEncode([
            {
              'tag_name': 'android-120',
              'assets': [
                {'browser_download_url': 'https://x/a.apk'},
              ],
            },
            {
              'tag_name': 'windows-109',
              'assets': [
                {'browser_download_url': 'https://x/w109.zip'},
              ],
            },
            {
              'tag_name': 'windows-110',
              'assets': [
                {'browser_download_url': 'https://x/w110.zip'},
              ],
            },
            {'tag_name': 'windows-111', 'assets': []},
          ]),
          200,
        ),
      ),
    )..trenutna = 108;
    expect(await p.preveriGithub(), isTrue);
    expect(p.nova, 110);
    expect(p.naVoljo, isTrue);
  });

  test('Android: APK za arm64 z GitHub Releases', () async {
    final p = Posodobitev(
      github: MockClient(
        (r) async => http.Response(
          jsonEncode([
            {
              'tag_name': 'windows-110',
              'assets': [
                {'browser_download_url': 'https://x/w110.zip'},
              ],
            },
            {
              'tag_name': 'build-139',
              'assets': [
                {'browser_download_url': 'https://x/s-139.apk'},
                {'browser_download_url': 'https://x/s-139-arm64.apk'},
              ],
            },
            {
              'tag_name': 'build-138',
              'assets': [
                {'browser_download_url': 'https://x/s-138.apk'},
              ],
            },
          ]),
          200,
        ),
      ),
    )..trenutna = 138;
    expect(await p.preveriGithub(windows: false), isTrue);
    expect(p.nova, 139);
  });

  test('GitHub nedosegljiv: vpraša skripto', () async {
    final p = Posodobitev(github: MockClient((r) async => http.Response('', 403)));
    expect(await p.preveriGithub(), isFalse);
    expect(p.nova, isNull);
  });
}
