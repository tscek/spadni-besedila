import 'dart:typed_data';

export 'prenos_stub.dart' if (dart.library.io) 'prenos_io.dart';

/// Povezava do mešalke (UDP); v testih jo nadomesti simulator.
abstract class PrenosOsc {
  /// Odpre povezavo do [ip]:[vrata]; vrže napako, če ne gre.
  Future<void> odpri(String ip, int vrata);

  void poslji(Uint8List bajti);

  /// Prejeti paketi z mešalke.
  Stream<Uint8List> get prejeto;

  Future<void> zapri();
}
