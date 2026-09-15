/// Semantica condivisa (E6.17). Due soli mattoni più il flag `isHeader` di
/// [MonoLabel] coprono tutti e quattro i difetti dell'audit:
///
/// - [KiteScreenTitle] marca i titoli come intestazioni, così il rotore
///   "Intestazioni" di VoiceOver smette di essere vuoto (N287);
/// - [SpokenAs] *sostituisce* il contenuto letterale del figlio con una
///   frase — glifi Unicode usati come icone (N282) e grafici che altrimenti
///   sono buchi muti nell'ordine di lettura (N272).
///
/// Regola valida in tutto il repo (vedi E6.16): `Semantics(excludeSemantics:
/// true)` scarta anche le azioni dei figli, quindi ogni nodo che esclude
/// dichiara la propria `onTap`. Per questo [SpokenAs] la accetta.
library;

import 'package:flutter/material.dart';

import '../typography.dart';

/// Titolo di schermata — identico a prima nel disegno (`titleLg`), marcato
/// `header: true` nell'albero semantico.
class KiteScreenTitle extends StatelessWidget {
  const KiteScreenTitle(
    this.text, {
    super.key,
    required this.color,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final Color color;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        maxLines: maxLines,
        overflow: overflow,
        style: KiteText.titleLg(color: color),
      ),
    );
  }
}

/// Legge [label] al posto di quel che il figlio disegna. Usare solo quando
/// la label dice *tutto* quel che il figlio comunica: se il contenuto porta
/// informazione che la label non ripete, va letto il contenuto (niente
/// `Semantics(label:)` sopra, altrimenti Flutter li concatena — N281).
class SpokenAs extends StatelessWidget {
  const SpokenAs({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
  });

  final String label;
  final Widget child;

  /// Presente solo se il nodo è attivabile: rende `button: true` e ridà
  /// l'azione che `excludeSemantics` avrebbe scartato.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: child,
    );
  }
}
