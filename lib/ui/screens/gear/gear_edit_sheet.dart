/// Editor del quiver (crea/modifica/elimina), aperto dal `+` dell'header,
/// dal CTA `+ ADD GEAR` dell'empty state e dal tap su una riga/featured card
/// di `gear_screen.dart` (A64: quei bottoni erano finti, nessun percorso
/// esisteva per popolare `GearItems` in release).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/kite_log.dart';
import '../../../data/db.dart';
import '../../../data/gear_dao.dart';
import '../../../data/providers.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../../data/sync/sync_service.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

Future<void> showGearEditSheet(
  BuildContext context,
  WidgetRef ref, {
  GearRow? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => GearEditSheet(existing: existing),
  );
}

class GearEditSheet extends ConsumerStatefulWidget {
  const GearEditSheet({super.key, this.existing});

  final GearRow? existing;

  @override
  ConsumerState<GearEditSheet> createState() => _GearEditSheetState();
}

class _GearEditSheetState extends ConsumerState<GearEditSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late final TextEditingController _size = TextEditingController(
    text: widget.existing?.sizeLabel ?? '',
  );

  /// I chip mostrati. Normalmente [kGearKinds]; se l'item in modifica ha un
  /// `kind` fuori da quella lista (la colonna Drift è testo libero, e
  /// `SessionDao.upsertPulledGear` scrive verbatim quello che arriva dal
  /// server) il valore sconosciuto diventa un chip in più invece di sparire.
  /// Review E4.4, rilievo 2: il vecchio `indexOf(...).clamp(0, …)` cadeva su
  /// `wing` per qualsiasi kind ignoto, e il Save lo persisteva anche a un
  /// utente che aveva toccato solo il nome — mutazione silenziosa di un dato
  /// suo.
  late final List<String> _kinds = _kindsFor(widget.existing?.kind);

  /// Sempre >= 0: [_kinds] contiene per costruzione il kind dell'item.
  late int _kindIndex = _kinds.indexOf(
    widget.existing?.kind ?? kGearKinds.first,
  );

  bool _busy = false;
  String? _error;

  static List<String> _kindsFor(String? existingKind) {
    if (existingKind == null || kGearKinds.contains(existingKind)) {
      return kGearKinds;
    }
    return <String>[...kGearKinds, existingKind];
  }

  /// Etichetta del chip. Un `kind` vuoto (possibile solo su una riga locale
  /// malformata: la colonna Drift non ha CHECK) si mostra come "—", il
  /// segno di "dato assente" del design system, invece che come un chip
  /// senza testo — e resta comunque selezionabile e riscritto verbatim.
  static String _kindLabel(String kind) =>
      kind.isEmpty ? '—' : kind.toUpperCase();

  @override
  void dispose() {
    _name.dispose();
    _size.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final String name = _name.text.trim();
    final String size = _size.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give it a name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final GearDao dao = ref.read(kiteDbProvider).gearDao;
      final GearRow? existing = widget.existing;
      if (existing == null) {
        await dao.insertGear(
          id: const Uuid().v4(),
          kind: _kinds[_kindIndex],
          name: name,
          sizeLabel: size,
        );
      } else {
        await dao.updateGear(
          id: existing.id,
          kind: _kinds[_kindIndex],
          name: name,
          sizeLabel: size,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e, st) {
      KiteLog.w('gear', 'salvataggio gear fallito', error: e, stackTrace: st);
      if (mounted) setState(() => _error = 'Could not save. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final GearRow? existing = widget.existing;
    if (existing == null) return;
    final KiteColors colors = context.kiteColors;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext d) => AlertDialog(
        backgroundColor: colors.bgRaised,
        title: Text(
          'Delete ${existing.name}?',
          style: KiteText.titleSm(color: colors.textPrimary),
        ),
        content: Text(
          // Onestà della copy (review E4.4, rilievo 1): la cancellazione non
          // è più solo locale — la riga remota e i link `session_gear` se ne
          // vanno con lei, quindi anche una sessione già pubblicata smette
          // di mostrare l'attrezzo. Quello che resta intatto sono i dati
          // della sessione (metriche, note, traccia).
          'It leaves your quiver and every session that used it, published '
          'ones included. Those sessions keep all their own data.',
          style: KiteText.body(color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: Text(
              'Cancel',
              style: KiteText.body(color: colors.textMuted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: Text('Delete', style: KiteText.body(color: colors.alert)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      // `syncServiceProvider` è `null` solo a backend non configurato
      // (offline-only): lì la riga locale è l'unica copia esistente e il DAO
      // basta. Altrimenti passa sempre da `SyncService.deleteGear`, che
      // cancella in locale **e** accoda la cancellazione remota — senza,
      // il primo pull dopo un evento auth rimetteva il gear nel quiver.
      final SyncService? sync = ref.read(syncServiceProvider);
      if (sync != null) {
        await sync.deleteGear(existing.id);
      } else {
        await ref.read(kiteDbProvider).gearDao.deleteGear(existing.id);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e, st) {
      KiteLog.w('gear', 'cancellazione gear fallita', error: e, stackTrace: st);
      if (mounted) setState(() => _error = 'Could not delete. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null ? 'Add gear' : 'Edit gear',
              style: KiteText.titleSm(color: colors.textPrimary),
            ),
            const SizedBox(height: KiteSpacing.s4),
            KiteFilterRow(
              colors: colors,
              labels: [for (final String k in _kinds) _kindLabel(k)],
              selectedIndex: _kindIndex,
              onChanged: (int i) => setState(() => _kindIndex = i),
            ),
            const SizedBox(height: KiteSpacing.s4),
            _Field(
              colors: colors,
              label: 'Name',
              hint: 'Duotone Slick',
              controller: _name,
              fieldKey: const ValueKey('gear-name-field'),
            ),
            const SizedBox(height: KiteSpacing.s3),
            _Field(
              colors: colors,
              label: 'Size',
              hint: '5.0 / 1120 / 65L',
              controller: _size,
              fieldKey: const ValueKey('gear-size-field'),
            ),
            if (_error != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Text(_error!, style: KiteText.note(color: colors.alert)),
            ],
            const SizedBox(height: KiteSpacing.s5),
            KitePrimaryButton(
              key: const ValueKey('gear-save-button'),
              colors: colors,
              label: _busy ? 'Saving…' : 'Save',
              onPressed: _busy ? null : _save,
            ),
            if (widget.existing != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Semantics(
                button: true,
                label: 'Delete gear',
                child: InkWell(
                  key: const ValueKey('gear-delete-button'),
                  onTap: _busy ? null : _delete,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    // "Delete gear", non "Delete": la conferma che segue ha
                    // la sua azione `Delete` e due testi identici nello
                    // stesso albero renderebbero ambiguo il tap (sheet e
                    // dialog restano montati insieme).
                    child: Text(
                      'Delete gear',
                      style: KiteText.body(color: colors.alert),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.colors,
    required this.label,
    required this.hint,
    required this.controller,
    required this.fieldKey,
  });

  final KiteColors colors;
  final String label;
  final String hint;
  final TextEditingController controller;
  final Key fieldKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MonoLabel(label, color: colors.textMuted),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            // Campo di testo: confine di controllo (WCAG 1.4.11, ≥3:1).
            border: Border.all(color: colors.hairlineStrong),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: TextField(
            key: fieldKey,
            controller: controller,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontSize: 13.5,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 13),
              border: InputBorder.none,
              hintText: hint,
              hintStyle: TextStyle(
                fontFamily: 'Archivo',
                fontSize: 13.5,
                color: colors.textMuted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
