import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'prenos.dart';

PrenosOsc? ustvariPrenosOsc() => _PrenosUdp();

class _PrenosUdp implements PrenosOsc {
  RawDatagramSocket? _vticnica;
  InternetAddress? _cilj;
  int _vrata = 10024;
  final _prejeto = StreamController<Uint8List>.broadcast();

  /// Paketi, ki še niso šli: na Windows send vrne 0, dokler prejšnje pošiljanje ni končano,
  /// zato bi se ukazi v navalu (makro, branje mize) sicer tiho izgubili.
  final _vrsta = Queue<Uint8List>();
  Timer? _znova;

  @override
  Stream<Uint8List> get prejeto => _prejeto.stream;

  @override
  Future<void> odpri(String ip, int vrata) async {
    await zapri();
    final naslov = InternetAddress.tryParse(ip) ?? (await InternetAddress.lookup(ip)).first;
    _cilj = naslov;
    _vrata = vrata;
    final v = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    _vticnica = v;
    // Večji sprejemni medpomnilnik: ob branju mize pride na stotine odgovorov naenkrat.
    try {
      final so = Platform.isWindows || Platform.isMacOS || Platform.isIOS ? 0x1002 : 8;
      v.setRawOption(RawSocketOption.fromInt(RawSocketOption.levelSocket, so, 1 << 20));
    } catch (_) {}
    v.listen(
      (d) {
        if (d == RawSocketEvent.write) {
          _pisi();
          return;
        }
        if (d != RawSocketEvent.read) return;
        Datagram? g;
        while ((g = v.receive()) != null) {
          _prejeto.add(g!.data);
        }
      },
      onError: (Object _) {},
      onDone: () {
        // Vtičnico je zaprl sistem (npr. izpad omrežja): mikser jo ob naslednjem utripu odpre znova.
        if (_vticnica == v) _vticnica = null;
      },
    );
  }

  @override
  void poslji(Uint8List bajti) {
    if (_vticnica == null || _cilj == null) return;
    // Zaščita: če mešalke ni, se vrsta ne sme večati v nedogled.
    if (_vrsta.length > 2000) _vrsta.removeFirst();
    _vrsta.add(bajti);
    _pisi();
  }

  void _pisi() {
    final v = _vticnica;
    final c = _cilj;
    if (v == null || c == null) {
      _vrsta.clear();
      return;
    }
    while (_vrsta.isNotEmpty) {
      int n;
      try {
        n = v.send(_vrsta.first, c, _vrata);
      } catch (_) {
        n = -1; // napaka omrežja: paket zavrži, ne ponavljaj
      }
      if (n == 0) {
        // Ni šlo: poskusi ob dogodku »write« ali najkasneje čez 2 ms.
        v.writeEventsEnabled = true;
        _znova ??= Timer(const Duration(milliseconds: 2), () {
          _znova = null;
          _pisi();
        });
        return;
      }
      _vrsta.removeFirst();
    }
  }

  /// Koliko paketov še čaka (za teste in diagnostiko).
  int get cakajo => _vrsta.length;

  @override
  Future<void> zapri() async {
    _znova?.cancel();
    _znova = null;
    _vrsta.clear();
    _vticnica?.close();
    _vticnica = null;
  }
}
