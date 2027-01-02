import 'package:flutter/material.dart';

/// Vrstica nastavitev kot ListTile: na širokem zaslonu je izbira desno, na ozkem (telefon pokončno) pod
/// besedilom, da je ime nastavitve vidno v celoti.
class VrsticaNastavitve extends StatelessWidget {
  const VrsticaNastavitve({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.dense,
    this.contentPadding,
    this.isThreeLine = false,
  });

  /// Pod to širino gre izbira pod besedilo.
  static const mejaOzko = 600.0;

  final Widget? leading;
  final Widget? title;
  final Widget? subtitle;
  final Widget? trailing;
  final GestureTapCallback? onTap;
  final bool enabled;
  final bool? dense;
  final EdgeInsetsGeometry? contentPadding;
  final bool isThreeLine;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, meje) {
      final t = trailing;
      if (t == null || meje.maxWidth >= mejaOzko) {
        return ListTile(
          leading: leading,
          title: title,
          subtitle: subtitle,
          trailing: t,
          onTap: onTap,
          enabled: enabled,
          dense: dense,
          contentPadding: contentPadding,
          isThreeLine: isThreeLine,
        );
      }
      return ListTile(
        leading: leading,
        title: title,
        onTap: onTap,
        enabled: enabled,
        dense: dense,
        contentPadding: contentPadding,
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ?subtitle,
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: t),
              ),
            ),
          ],
        ),
      );
    },
  );
}
