import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'prenos.dart';

PrenosOsc? ustvariPrenosOsc() => _PrenosUdp();

class _PrenosUdp implements PrenosOsc {
  RawDatagramSocket? _vticnica;
  InternetAddress? _cilj;
  int _vrata = 10024;
  final _prejeto = StreamController<Uint8List>.broadcast();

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
    v.listen((d) {
      if (d != RawSocketEvent.read) return;
      Datagram? g;
      while ((g = v.receive()) != null) {
        _prejeto.add(g!.data);
      }
    });
  }

  @override
  void poslji(Uint8List bajti) {
    final v = _vticnica;
    final c = _cilj;
    if (v == null || c == null) return;
    try {
      v.send(bajti, c, _vrata);
    } catch (_) {}
  }

  @override
  Future<void> zapri() async {
    _vticnica?.close();
    _vticnica = null;
  }
}
