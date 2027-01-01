import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models.dart';

/// Vnos s predlogi, ki se pokažejo med pisanjem (prazno polje pokaže vse); z [vec] so vrednosti ločene s »;«
/// in predlogi veljajo za zadnjo. Izbira ne vzame fokusa (deluje tudi v celici hitrega urejanja).
class VnosPredlogi extends StatelessWidget {
  const VnosPredlogi({
    super.key,
    required this.kontroler,
    required this.fokus,
    required this.predlogi,
    required this.polje,
    this.ikona,
    this.vec = false,
    this.izbrano,
  });

  final TextEditingController kontroler;
  final FocusNode fokus;
  final List<String> predlogi;

  /// Ikona predloga (makro, ukaz, gumb …); null = brez.
  final Widget? Function(String)? ikona;
  final bool vec;

  /// Po izbiri predloga (besedilo je že vpisano).
  final void Function(String)? izbrano;

  /// Polje za vnos: dobi kontroler, fokus in gumb, ki pokaže vse predloge.
  final Widget Function(BuildContext context, TextEditingController kontroler, FocusNode fokus, Widget? vsi) polje;

  String _zadnji(String t) => (vec ? t.split(';').last : t).trim();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, meje) => RawAutocomplete<String>(
      textEditingController: kontroler,
      focusNode: fokus,
      optionsBuilder: (v) {
        final zadnji = _zadnji(v.text);
        final q = poenostavi(zadnji);
        return predlogi.where((x) => x != zadnji && (q.isEmpty || poenostavi(x).contains(q))).take(40);
      },
      displayStringForOption: (x) {
        if (!vec) return x;
        final deli = kontroler.text.split(';').map((d) => d.trim()).toList()..removeLast();
        return [...deli.where((d) => d.isNotEmpty), x].join('; ');
      },
      onSelected: (x) => izbrano?.call(x),
      fieldViewBuilder: (context, k, f, _) => polje(
        context,
        k,
        f,
        predlogi.isEmpty
            ? null
            : IconButton(
                padding: EdgeInsets.zero,
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                tooltip: 'Pokaži vse',
                icon: const Icon(Icons.arrow_drop_down),
                onPressed: () {
                  // Prazen zadnji del pokaže vse predloge.
                  final t = k.text.trim();
                  k.text = vec && t.isNotEmpty ? (t.endsWith(';') ? '$t ' : '$t; ') : '';
                  k.selection = TextSelection.collapsed(offset: k.text.length);
                  f.requestFocus();
                },
              ),
      ),
      optionsViewBuilder: (context, izberi, moznosti) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: 300, maxWidth: math.max(meje.maxWidth, 280)),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final m in moznosti)
                  ListTile(
                    key: ValueKey('predlog-$m'),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: ikona?.call(m),
                    title: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => izberi(m),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
