import 'dart:convert';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'api.dart';
import 'posodobitev_windows_web.dart' if (dart.library.io) 'posodobitev_windows_io.dart';

/// Preveri, ali je novejša različica aplikacije (Android z Drive, Windows z GitHub Releases), in jo namesti.
class Posodobitev extends ChangeNotifier {
  Posodobitev({this.github});

  /// Odjemalec za GitHub (v testih ponarejen).
  final http.Client? github;

  /// Javne gradnje (ZIP in APK sta prevelika za nalaganje prek skripte na Drive).
  static const izdaje = 'https://api.github.com/repos/tscek/spadni-besedila/releases?per_page=100';

  int? trenutna;
  int? nova;
  String? _url;

  /// Napredek prenosa v odstotkih, dokler poteka.
  int? napredek;
  String? napaka;

  /// Povezava za prenos najnovejše gradnje (po preveri/preveriGithub).
  String? get url => _url;

  bool get naVoljo => nova != null && trenutna != null && nova! > trenutna!;

  static bool get _windows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  Future<void> preveri(Api api) async {
    if (kIsWeb || (defaultTargetPlatform != TargetPlatform.android && !_windows)) return;
    try {
      trenutna = int.tryParse((await PackageInfo.fromPlatform()).buildNumber);
      if (await preveriGithub(windows: _windows)) return;
      final odg = await api.verzija(platforma: _windows ? 'windows' : null);
      // Stara skripta ne pozna Windows in vrne različico APK-ja.
      if (_windows && odg['platforma'] != 'windows') return;
      nova = (odg['verzija'] as num?)?.toInt();
      _url = odg['url'] as String?;
      notifyListeners();
    } catch (_) {
      // Brez interneta ali brez objavljene različice: poskusimo ob naslednji osvežitvi.
    }
  }

  /// Najnovejša gradnja s strani Releases na GitHubu: Windows (oznaka windows-<številka>, ZIP) ali
  /// Android (build-<številka>, manjši APK za arm64, sicer splošni). Vrne false, če GitHub ni dosegljiv
  /// (takrat vpraša skripto).
  Future<bool> preveriGithub({bool windows = true}) async {
    final predpona = windows ? 'windows-' : 'build-';
    final odjemalec = github ?? http.Client();
    try {
      final odg = await odjemalec
          .get(Uri.parse(izdaje), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (odg.statusCode != 200) return false;
      int? najvecja;
      String? url;
      for (final izdaja in jsonDecode(utf8.decode(odg.bodyBytes)) as List) {
        final oznaka = '${izdaja['tag_name']}';
        if (!oznaka.startsWith(predpona)) continue;
        final n = int.tryParse(oznaka.substring(predpona.length));
        final naslovi = ((izdaja['assets'] as List?) ?? const []).map((a) => '${a['browser_download_url']}');
        final zip = windows
            ? naslovi.where((u) => u.endsWith('.zip')).firstOrNull
            : naslovi.where((u) => u.endsWith('-arm64.apk')).firstOrNull ??
                  naslovi.where((u) => u.endsWith('.apk')).firstOrNull;
        if (n == null || zip == null || (najvecja != null && n <= najvecja)) continue;
        najvecja = n;
        url = zip;
      }
      if (najvecja == null) return false;
      nova = najvecja;
      _url = url;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    } finally {
      if (github == null) odjemalec.close();
    }
  }

  StreamSubscription<OtaEvent>? _ota;
  bool _preklici = false;

  /// Prekliče prenos, ki teče (križec ob napredku).
  Future<void> preklici() async {
    if (napredek == null) return;
    _preklici = true;
    napredek = null;
    napaka = null;
    notifyListeners();
    if (!_windows) {
      await _ota?.cancel();
      _ota = null;
      try {
        await OtaUpdate().cancel();
      } catch (_) {}
    }
  }

  void namesti() {
    final url = _url;
    if (url == null || napredek != null) return;
    napaka = null;
    napredek = 0;
    _preklici = false;
    notifyListeners();
    if (_windows) {
      namestiWindows(url, (n) {
        if (_preklici) return;
        napredek = n;
        notifyListeners();
      }, preklicano: () => _preklici).catchError((Object e) {
        if (_preklici) return;
        napredek = null;
        napaka = 'Posodobitev ni uspela: $e';
        notifyListeners();
      });
      return;
    }
    _ota = OtaUpdate()
        .execute(url, destinationFilename: 'spadni-besedila.apk')
        .listen(
          (dogodek) {
            switch (dogodek.status) {
              case OtaStatus.DOWNLOADING:
                napredek = int.tryParse(dogodek.value ?? '') ?? napredek;
              case OtaStatus.INSTALLING:
              case OtaStatus.INSTALLATION_DONE:
                napredek = null;
              default:
                napredek = null;
                napaka =
                    'Posodobitev ni uspela (${dogodek.status.name}${dogodek.value != null ? ': ${dogodek.value}' : ''})';
            }
            notifyListeners();
          },
          onError: (Object e) {
            napredek = null;
            napaka = 'Posodobitev ni uspela: $e';
            notifyListeners();
          },
        );
  }
}
