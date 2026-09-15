/// Cerchio avatar condiviso da feed, post detail, commenti, classifica,
/// profilo e mini profilo (N67/N270). Prima ogni schermata disegnava un
/// `Container` circolare vuoto e l'avatar caricato dall'utente si vedeva
/// solo nel proprio profilo, pur essendo già selezionato da `_kFeedSelect`
/// e restituito da `get_leaderboard` — egress pagato e mai mostrato.
///
/// Due regole di questo widget:
/// - **mai un cerchio muto**: senza url (o se l'immagine non carica) mostra
///   l'iniziale del nome, che è un dato reale, non un placeholder finto;
/// - **mai decodificare più del necessario**: `ResizeImage` limita la
///   decodifica a `size * devicePixelRatio` invece dei 512×512 (~1 MB RGBA)
///   del JPEG caricato dall'utente.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

class KiteAvatar extends StatelessWidget {
  const KiteAvatar({
    super.key,
    required this.colors,
    required this.avatarUrl,
    required this.name,
    this.size = 32,
    this.borderColor,
  });

  final KiteColors colors;
  final String? avatarUrl;

  /// Nome mostrato altrove nella riga — da qui esce l'iniziale del fallback.
  final String name;
  final double size;
  final Color? borderColor;

  String get _initial {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final Color? border = borderColor;
    final Widget fallback = Center(
      child: Text(
        _initial,
        style: TextStyle(
          fontFamily: 'Archivo',
          fontWeight: FontWeight.w600,
          fontSize: size * 0.42,
          color: colors.textTertiary,
        ),
      ),
    );

    final String? url = avatarUrl;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final int cacheSize = (size * dpr).round();

    // Puramente decorativo dal punto di vista dell'accessibilità: il nome
    // reale è già annunciato dal testo accanto (o dal `Semantics(label:
    // '$name — open profile')` di chi rende questo cerchio tappabile, come
    // `_CardHeader`/`_Header`). Senza `ExcludeSemantics` l'iniziale di
    // fallback (un `Text`) si fondeva in quel label ambientale e lo alterava
    // — rompendo ogni `find.bySemanticsLabel('$name — open profile')` nei
    // widget test (mini profile sheet).
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.bgRaised,
          border: border == null ? null : Border.all(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: url == null || url.isEmpty
            ? fallback
            : Image(
                image: ResizeImage(
                  NetworkImage(url),
                  width: cacheSize,
                  height: cacheSize,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.cover,
                width: size,
                height: size,
                errorBuilder: (BuildContext context, Object error, StackTrace? stack) => fallback,
                frameBuilder: (BuildContext context, Widget child, int? frame, bool sync) =>
                    frame == null && !sync ? fallback : child,
              ),
      ),
    );
  }
}
