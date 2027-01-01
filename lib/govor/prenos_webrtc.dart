import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'govor.dart';

/// Zvok prek WebRTC: brez sprotnih kandidatov (ponudba in odgovor gresta vsak v enem sporočilu).
class PrenosWebRtc implements PrenosGovora {
  static const _nastavitve = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  Future<RTCPeerConnection> _nova() => createPeerConnection(_nastavitve);

  /// Počaka, da so zbrani vsi kandidati (na WiFi-ju hitro), največ 3 s.
  Future<String> _opis(RTCPeerConnection pc) async {
    final c = Completer<void>();
    pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !c.isCompleted) c.complete();
    };
    if (pc.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete) {
      return (await pc.getLocalDescription())!.sdp!;
    }
    await c.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    return (await pc.getLocalDescription())!.sdp!;
  }

  Future<void> _izberiVhod(String id) async {
    if (id.isEmpty || kIsWeb) return;
    try {
      await Helper.selectAudioInput(id);
    } catch (_) {}
  }

  Future<MediaStream> _mikrofon(String id) async {
    await _izberiVhod(id);
    final tok = await navigator.mediaDevices.getUserMedia({
      'audio': id.isEmpty
          ? true
          : {
              // Vhod izbere 'optional' sourceId (na Windows 'deviceId' pomeni IZHOD, brez sourceId pa vzame
              // privzeti mikrofon, zato je Poslušaj predvajal mikrofon računalnika).
              'optional': [
                {'sourceId': id},
              ],
              if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) 'deviceId': id,
              // Poslušanje glasbe in govora z mize: brez obdelave za klice.
              'echoCancellation': false,
              'noiseSuppression': false,
              'autoGainControl': false,
            },
      'video': false,
    });
    // Še enkrat po getUserMedia: na Windows ta brez sourceId izbere privzeti mikrofon.
    await _izberiVhod(id);
    return tok;
  }

  @override
  Future<(PovezavaGovora, String)> ponudi(VrstaGovora vrsta, {String mikrofon = ''}) async {
    final pc = await _nova();
    MediaStream? tok;
    try {
      if (vrsta == VrstaGovora.govori) {
        tok = await _mikrofon(mikrofon);
        for (final t in tok.getAudioTracks()) {
          await pc.addTrack(t, tok);
        }
      } else {
        await pc.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
          init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
        );
      }
      await pc.setLocalDescription(await pc.createOffer());
      return (_Povezava(pc, tok), await _opis(pc));
    } catch (_) {
      await _Povezava(pc, tok).zapri();
      rethrow;
    }
  }

  @override
  Future<void> odgovor(PovezavaGovora p, String sdp) =>
      (p as _Povezava).pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));

  @override
  Future<(PovezavaGovora, String)> sprejmi(VrstaGovora vrsta, String ponudba, {String vir = ''}) async {
    final pc = await _nova();
    MediaStream? tok;
    try {
      await pc.setRemoteDescription(RTCSessionDescription(ponudba, 'offer'));
      if (vrsta == VrstaGovora.poslusaj) {
        tok = await _mikrofon(vir);
        for (final t in tok.getAudioTracks()) {
          await pc.addTrack(t, tok);
        }
      }
      // Govor: prejeti zvok se predvaja sam (na izhod, izbran z izberiIzhod).
      await pc.setLocalDescription(await pc.createAnswer());
      final p = _Povezava(pc, tok, vir: vrsta == VrstaGovora.poslusaj ? vir : '');
      // Snemanje se na Windows začne šele, ko zveza steče; takrat vhod izberemo še enkrat.
      if (p.vir.isNotEmpty) {
        void ob() {
          if (p.zveza.value != 'povezano') return;
          p.zveza.removeListener(ob);
          _izberiVhod(p.vir);
          Future<void>.delayed(const Duration(seconds: 1), () => _izberiVhod(p.vir));
        }

        p.zveza.addListener(ob);
      }
      return (p, await _opis(pc));
    } catch (_) {
      await _Povezava(pc, tok).zapri();
      rethrow;
    }
  }

  @override
  Future<void> izberiIzhod(String id) => Helper.selectAudioOutput(id);

  @override
  Future<List<({String id, String ime})>> naprave(String vrsta) async {
    // Imena naprav so vidna šele po dovoljenju za mikrofon.
    try {
      final t = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
      for (final s in t.getTracks()) {
        await s.stop();
      }
      await t.dispose();
    } catch (_) {}
    final vse = await navigator.mediaDevices.enumerateDevices();
    return [
      for (final d in vse)
        if (d.kind == vrsta) (id: d.deviceId, ime: d.label.isEmpty ? d.deviceId : d.label),
    ];
  }
}

class _Povezava extends PovezavaGovora {
  _Povezava(this.pc, this.tok, {this.vir = ''}) {
    pc.onIceConnectionState = (s) {
      _zveza.value = switch (s) {
        RTCIceConnectionState.RTCIceConnectionStateChecking => 'povezujem',
        RTCIceConnectionState.RTCIceConnectionStateConnected ||
        RTCIceConnectionState.RTCIceConnectionStateCompleted => 'povezano',
        RTCIceConnectionState.RTCIceConnectionStateFailed ||
        RTCIceConnectionState.RTCIceConnectionStateDisconnected => 'ni zveze',
        _ => _zveza.value,
      };
    };
  }

  final RTCPeerConnection pc;
  final MediaStream? tok;

  /// Središče pri Poslušaj: izbrani vhod (za ponovno izbiro, ko zveza steče).
  final String vir;
  final _zveza = ValueNotifier('');

  @override
  ValueListenable<String> get zveza => _zveza;

  @override
  Future<String> opis() async {
    var prejeto = 0, poslano = 0;
    try {
      for (final r in await pc.getStats()) {
        if (r.type == 'inbound-rtp') prejeto += (r.values['bytesReceived'] as num?)?.toInt() ?? 0;
        if (r.type == 'outbound-rtp') poslano += (r.values['bytesSent'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {}
    final z = _zveza.value.isEmpty ? 'brez stanja' : _zveza.value;
    return '$z, prejeto ${prejeto ~/ 1024} kB, poslano ${poslano ~/ 1024} kB${vir.isEmpty ? '' : ', vir $vir'}';
  }

  @override
  Future<void> zapri() async {
    try {
      for (final t in tok?.getTracks() ?? const <MediaStreamTrack>[]) {
        await t.stop();
      }
      await tok?.dispose();
    } catch (_) {}
    try {
      await pc.close();
    } catch (_) {}
  }
}
