import 'package:flutter/material.dart';

/// Ikona traku po številki ikone na mizi XR18 (seznam kot v X Air Edit). Lastne ikone Material po skupinah
/// (bobni, bas, kitara, klaviature, pihala, godala, vokal, mikrofon, zvočniki …); 1 in neznane = brez ikone.
IconData? ikonaTraka(int st) => switch (st) {
  >= 2 && <= 16 => Icons.album, // bobni in tolkala
  >= 17 && <= 19 => Icons.graphic_eq, // bas
  >= 20 && <= 23 => Icons.music_note, // kitare
  >= 24 && <= 26 => Icons.speaker_group, // ojačevalniki
  >= 27 && <= 34 => Icons.piano, // klaviature, sintetizatorji
  >= 35 && <= 38 => Icons.campaign, // pihala
  >= 39 && <= 40 => Icons.queue_music, // godala
  >= 41 && <= 43 => Icons.record_voice_over, // vokal, zbor
  44 => Icons.front_hand,
  >= 45 && <= 46 => Icons.forum, // govor
  >= 47 && <= 53 => Icons.mic, // mikrofoni
  >= 54 && <= 59 => Icons.cable, // priključki
  60 => Icons.album,
  61 => Icons.auto_awesome, // FX
  62 => Icons.computer,
  63 => Icons.headphones, // monitor
  >= 64 && <= 68 => Icons.speaker,
  >= 69 && <= 73 => Icons.tune,
  74 => Icons.sentiment_satisfied,
  _ => null,
};
