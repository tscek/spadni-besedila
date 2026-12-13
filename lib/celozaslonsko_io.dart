import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

const _kljuc = 'celozaslonsko';

/// Celozaslonski način je na voljo samo v aplikaciji za Windows.
bool get celozaslonskoNaVoljo => Platform.isWindows;

/// Ob zagonu: okno se odpre tako, kot je bilo zadnjič (celozaslonsko ali ne); F11 ga preklopi.
Future<void> zacniCelozaslonsko() async {
  if (!celozaslonskoNaVoljo) return;
  await windowManager.ensureInitialized();
  if ((await SharedPreferences.getInstance()).getBool(_kljuc) ?? false) await windowManager.setFullScreen(true);
  HardwareKeyboard.instance.addHandler((e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.f11) return false;
    preklopiCelozaslonsko();
    return true;
  });
}

/// Preklopi celozaslonski način in si ga zapomni; vrne novo stanje.
Future<bool> preklopiCelozaslonsko() async {
  final da = !await windowManager.isFullScreen();
  await windowManager.setFullScreen(da);
  await (await SharedPreferences.getInstance()).setBool(_kljuc, da);
  return da;
}
