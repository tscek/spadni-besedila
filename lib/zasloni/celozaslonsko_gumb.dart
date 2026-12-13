import 'package:flutter/material.dart';

import '../celozaslonsko_web.dart' if (dart.library.io) '../celozaslonsko_io.dart';

/// Gumb v orodni vrstici za celozaslonski način (samo Windows; drugje ga ni).
class CelozaslonskoGumb extends StatefulWidget {
  const CelozaslonskoGumb({super.key});

  @override
  State<CelozaslonskoGumb> createState() => _CelozaslonskoGumbState();
}

class _CelozaslonskoGumbState extends State<CelozaslonskoGumb> {
  bool _da = false;

  @override
  Widget build(BuildContext context) {
    if (!celozaslonskoNaVoljo) return const SizedBox.shrink();
    return IconButton(
      key: const ValueKey('celozaslonsko'),
      tooltip: _da ? 'Izhod iz celozaslonskega načina (F11)' : 'Celozaslonski način (F11)',
      icon: Icon(_da ? Icons.fullscreen_exit : Icons.fullscreen),
      onPressed: () async {
        final da = await preklopiCelozaslonsko();
        if (mounted) setState(() => _da = da);
      },
    );
  }
}
