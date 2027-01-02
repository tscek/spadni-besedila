import 'package:flutter/material.dart';

/// Gumbi zgoraj, ki ob dolgem pritisku odprejo svoje nastavitve.
enum NastavitevGumba { fx, mikser, nadzorna, midi, stikalo }

/// Dolg pritisk na gumb v orodni vrstici odpre njegove nastavitve; zaslone poveže main (baza, prijava).
class NastavitveGumbov {
  static void Function(BuildContext context, NastavitevGumba kaj)? odpri;
}

/// Ovije gumb: dolg pritisk odpre nastavitve [kaj] (dotik ostane gumbu).
class DolgPritisk extends StatelessWidget {
  const DolgPritisk({super.key, required this.kaj, required this.child});

  final NastavitevGumba kaj;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: ValueKey('dolg-${kaj.name}'),
    onLongPress: NastavitveGumbov.odpri == null ? null : () => NastavitveGumbov.odpri!(context, kaj),
    child: child,
  );
}
