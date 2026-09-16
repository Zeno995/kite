/// Sheet di proposta di uno spot mancante (Task 9). L'utente ci arriva in
/// due modi distinti (Task 10 sceglie quale):
///
/// - **dalla ricerca** (`lat`/`lon` nulli): non sappiamo dov'è, si parte dal
///   geocoding (Nominatim, via [geocodeSearchProvider]);
/// - **dalla sessione** (`lat`/`lon` noti): il posto è già reale — una
///   traccia GPS registrata — manca solo il nome, quindi il geocoding si
///   salta del tutto.
///
/// In entrambi i casi, prima di lasciar scrivere, si controllano i
/// duplicati entro [kProposalDuplicateRadiusM]: la maggior parte delle
/// proposte doppie nasce da chi non trova un nome che esiste già.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../core/kite_log.dart';
import '../../../data/community/spot_proposal_repository.dart';
import '../../../domain/community_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spot_picker_sheet.dart' show SpotSearchField;

/// Ritorna lo spot creato, quello esistente riconosciuto come duplicato, o
/// `null` (sheet chiusa senza scelta).
///
/// Stesso `showModalBottomSheet` di `showSpotPickerSheet`: `bgRaised`,
/// `isScrollControlled`, raggio `KiteRadii.r3`. Dismissibile (swipe/barrier/
/// back di sistema): non c'è nessuna scrittura in corso finché l'utente non
/// tocca il pulsante di conferma, quindi niente da proteggere chiudendo
/// prima.
Future<SpotInfo?> showProposeSpotSheet(
  BuildContext context,
  WidgetRef ref, {
  required String initialName,
  double? lat,
  double? lon,
}) {
  return showModalBottomSheet<SpotInfo>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => ProposeSpotSheet(
      initialName: initialName,
      lat: lat,
      lon: lon,
    ),
  );
}

/// Le tre fasi (brief Task 9, step 3). `checkingDuplicates` è uno stato a
/// sé e non un sotto-stato di [duplicate]: senza, il primo frame dopo aver
/// risolto le coordinate (dalla sessione o dal geocoding) mostrerebbe per
/// un istante la fase sbagliata invece di un caricamento onesto.
enum _Phase { where, checkingDuplicates, duplicate, confirm }

class ProposeSpotSheet extends ConsumerStatefulWidget {
  const ProposeSpotSheet({super.key, required this.initialName, this.lat, this.lon});

  final String initialName;
  final double? lat;
  final double? lon;

  @override
  ConsumerState<ProposeSpotSheet> createState() => _ProposeSpotSheetState();
}

class _ProposeSpotSheetState extends ConsumerState<ProposeSpotSheet> {
  late final TextEditingController _nameController;
  late _Phase _phase;

  /// Query del campo di ricerca luogo (fase `where`); vuota finché l'utente
  /// non digita nulla — stesso schema di `SpotPickerSheet._query`.
  String _query = '';

  double? _lat;
  double? _lon;
  String? _adminArea;

  /// Candidati trovati entro il raggio anti-duplicato (fase `duplicate`).
  List<SpotMatch> _duplicates = const [];

  bool _busy = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    final double? lat = widget.lat;
    final double? lon = widget.lon;
    if (lat != null && lon != null) {
      _lat = lat;
      _lon = lon;
      _phase = _Phase.checkingDuplicates;
      unawaited(_checkDuplicates());
    } else {
      _phase = _Phase.where;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// Cerca candidati vicini alle coordinate correnti e passa alla fase
  /// giusta. Un `candidatesNear` fallito (rete, backend non configurato) non
  /// deve bloccare indefinitamente chi vuole proporre un posto vero: la
  /// guardia anti-duplicato è una difesa in più, non un cancello che può
  /// impedire per sempre di procedere — si tratta quindi come "nessun
  /// candidato trovato", non come un errore da mostrare.
  Future<void> _checkDuplicates() async {
    final double lat = _lat!;
    final double lon = _lon!;
    final SpotProposalRepository? repo = ref.read(spotProposalRepositoryProvider);
    List<SpotMatch> matches = const <SpotMatch>[];
    if (repo != null) {
      try {
        matches = await repo.candidatesNear(lat: lat, lon: lon);
      } catch (e, st) {
        KiteLog.w(
          'spot',
          'candidatesNear fallita: si procede come se non ci fossero duplicati',
          error: e,
          stackTrace: st,
        );
        matches = const <SpotMatch>[];
      }
    }
    if (!mounted) return;
    setState(() {
      _duplicates = matches;
      _phase = matches.isEmpty ? _Phase.confirm : _Phase.duplicate;
    });
  }

  void _selectGeocodeResult(GeocodeResult result) {
    setState(() {
      _lat = result.lat;
      _lon = result.lon;
      _adminArea = result.adminArea;
      _phase = _Phase.checkingDuplicates;
    });
    unawaited(_checkDuplicates());
  }

  bool _canConfirm() {
    // `.characters.length` (grafemi veri), non `.length` (unità UTF-16):
    // Postgres conta caratteri con `char_length()`, e per un'emoji fuori dal
    // BMP i due contano diverso — un nome di una sola emoji è lungo 2 per
    // Dart's `String.length` e 1 per `char_length()`. Con `.length` il
    // pulsante si accendeva per un nome che il server avrebbe comunque
    // rifiutato con un messaggio ambiguo (review finale M4).
    final int length = _nameController.text.trim().characters.length;
    // Stesso intervallo della policy DB (`spots_propose`, 2-60 caratteri):
    // il pulsante si spegne prima che l'utente possa mai vedere un 42501.
    return length >= 2 && length <= 60;
  }

  Future<void> _confirm() async {
    if (_busy || !_canConfirm()) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String name = _nameController.text.trim();
    final double lat = _lat!;
    final double lon = _lon!;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      // `!` deliberato: un backend non configurato è un caso limite mai
      // atteso qui (il bottone che apre questa sheet — Task 10 — resta
      // spento offline), e se capitasse va comunque nel ramo di errore
      // generico sotto — non in quello "utente non loggato", che è un
      // `StateError` diverso e specifico di [SpotProposalRepository].
      final SpotProposalRepository repo = ref.read(spotProposalRepositoryProvider)!;
      final String id = await repo.propose(
        name: name,
        lat: lat,
        lon: lon,
        adminArea: _adminArea,
      );
      if (!mounted) return;
      final SpotInfo created = SpotInfo(
        id: id,
        name: name,
        cityRegion: _adminArea ?? '—',
        status: 'pending',
        adminArea: _adminArea,
      );
      Navigator.of(context).pop(created);
      messenger.showSnackBar(SnackBar(content: Text(l10n.spotProposeSent)));
    } on StateError catch (e, st) {
      // Atteso quando l'utente non è loggato (nessun bug da indagare), ma
      // resta un'eccezione ingoiata: un log, non un warning.
      KiteLog.i('spot', 'propose senza utente autenticato', error: e, stackTrace: st);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMessage = l10n.spotProposeSignInRequired;
      });
    } catch (e, st) {
      // `P0001` è il trigger di constraint che fa rispettare il limite di 5
      // proposte in attesa: quello sì riguarda solo il limite.
      //
      // `42501` invece è generico ("negato da RLS") e la policy
      // `spots_propose` lo alza per DUE motivi distinti — il limite di 5
      // *oppure* `contains_banned_word(name)`, che il client non valida mai
      // (la lista delle parole bandite vive sul server apposta, una copia
      // qui andrebbe fuori sincrono). Non potendo distinguerli, il messaggio
      // resta onestamente ambiguo: dire solo "hai già 5 proposte" quando la
      // causa vera è il nome manderebbe l'utente a cercare un problema che
      // non ha (fix round 1, rilievo 2).
      final String? code = e is PostgrestException ? e.code : null;
      final bool limitReached = code == 'P0001';
      final bool nameOrLimit = code == '42501';
      if (!limitReached && !nameOrLimit) {
        KiteLog.w('spot', 'propose fallita', error: e, stackTrace: st);
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMessage = limitReached
            ? l10n.spotProposeLimitReached
            : (nameOrLimit ? l10n.spotProposeCheckNameOrLimit : l10n.spotProposeError);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final bool sessionPath = widget.lat != null && widget.lon != null;
    final String title = sessionPath ? l10n.spotSessionUnknownTitle : l10n.spotProposeTitle;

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
            Text(title, style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s4),
            switch (_phase) {
              _Phase.where => _buildWherePhase(l10n, colors),
              _Phase.checkingDuplicates => const Padding(
                  padding: EdgeInsets.symmetric(vertical: KiteSpacing.s6),
                  child: Center(child: CircularProgressIndicator()),
                ),
              _Phase.duplicate => _buildDuplicatePhase(l10n, colors),
              _Phase.confirm => _buildConfirmPhase(l10n, colors),
            },
          ],
        ),
      ),
    );
  }

  Widget _buildWherePhase(AppLocalizations l10n, KiteColors colors) {
    final AsyncValue<List<GeocodeResult>>? results =
        _query.isEmpty ? null : ref.watch(geocodeSearchProvider(_query));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoLabel(l10n.spotProposeWhereLabel, color: colors.textMuted, uppercase: false),
        const SizedBox(height: KiteSpacing.s2),
        SpotSearchField(
          colors: colors,
          autofocus: true,
          onQueryChanged: (String query) => setState(() => _query = query),
        ),
        const SizedBox(height: KiteSpacing.s4),
        // Errore e lista vuota sono due cose diverse (audit 9): un
        // geocoding fallito non è "nessun luogo trovato". `results` resta
        // `null` finché non si è digitato nulla — nessun messaggio, il
        // campo appena aperto non è un errore.
        if (results != null && results.hasError)
          Text(l10n.spotProposeGeocodeError, style: KiteText.note(color: colors.alert))
        else if (results != null && !results.isLoading && (results.valueOrNull ?? const []).isEmpty)
          Text(l10n.spotProposeGeocodeEmpty, style: KiteText.note(color: colors.textMuted))
        else if (results != null && (results.valueOrNull ?? const []).isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: ListView(
              key: const ValueKey('propose-geocode-result'),
              shrinkWrap: true,
              children: [
                for (final GeocodeResult r in results.valueOrNull!)
                  _placeRow(colors, label: r.label, subtitle: r.adminArea, onTap: () => _selectGeocodeResult(r)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildDuplicatePhase(AppLocalizations l10n, KiteColors colors) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // `nearby_spots` può tornare fino a 10 righe: senza un tetto e uno
        // scroll la sheet va in overflow su schermi piccoli (fix round 1,
        // rilievo 4) — stesso pattern della lista di geocoding qui sopra e
        // di `SpotPickerSheet`.
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final SpotMatch candidate in _duplicates)
                _duplicateCandidateCard(l10n, colors, candidate),
            ],
          ),
        ),
        // Via d'uscita mancante nella prima stesura (fix round 1, rilievo
        // 1 — spec §7.3): senza questo bottone, chi ha davvero uno spot
        // nuovo vicino a uno esistente non poteva proporlo per nessuna via
        // (12/89 spot curati hanno un vicino entro 3 km). Nome/coordinate
        // già raccolti restano intatti: si passa solo alla fase successiva.
        KiteOutlineButton(
          key: const ValueKey('propose-duplicate-none'),
          colors: colors,
          label: l10n.spotProposeDuplicateNone,
          onPressed: () => setState(() => _phase = _Phase.confirm),
        ),
      ],
    );
  }

  /// Un candidato duplicato, in una card a sé. Il bottone non è mai
  /// fratello diretto di un altro con la stessa key — Flutter confronta le
  /// chiavi solo fra i figli diretti di uno stesso genitore, mai sull'intero
  /// albero — quindi resta sicuro anche quando `_duplicates` ne contiene
  /// più di uno (fix round 1, rilievo 4: prima viveva come spread diretto
  /// nei `children` del Column esterno, dove due candidati avrebbero
  /// prodotto due bottoni con la stessa key allo stesso livello).
  Widget _duplicateCandidateCard(AppLocalizations l10n, KiteColors colors, SpotMatch candidate) {
    return Padding(
      padding: const EdgeInsets.only(bottom: KiteSpacing.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.spotProposeDuplicateQuestion(
              candidate.info.name,
              candidate.distanceKm.toStringAsFixed(1),
            ),
            style: KiteText.body(color: colors.textSecondary),
          ),
          const SizedBox(height: KiteSpacing.s2),
          KiteOutlineButton(
            key: const ValueKey('propose-duplicate-use'),
            colors: colors,
            label: l10n.spotProposeDuplicateUse,
            onPressed: () => Navigator.of(context).pop(candidate.info),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmPhase(AppLocalizations l10n, KiteColors colors) {
    final String? error = _errorMessage;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoLabel(l10n.spotProposeNameLabel, color: colors.textMuted, uppercase: false),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairlineStrong),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: TextField(
            key: const ValueKey('propose-name-field'),
            controller: _nameController,
            enabled: !_busy,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textPrimary),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: 13),
              border: InputBorder.none,
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: KiteSpacing.s3),
          Text(error, style: KiteText.note(color: colors.alert)),
        ],
        const SizedBox(height: KiteSpacing.s5),
        KitePrimaryButton(
          key: const ValueKey('propose-confirm'),
          colors: colors,
          label: l10n.spotProposeConfirm,
          onPressed: (_busy || !_canConfirm()) ? null : _confirm,
        ),
      ],
    );
  }

  /// Riga di risultato geocoding — stesso schema della riga di
  /// `SpotPickerSheet`: icona + testo, bersaglio tattile ≥48 pt.
  Widget _placeRow(
    KiteColors colors, {
    required String label,
    required String? subtitle,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              KiteIcon.spot(color: colors.textMuted, size: 18),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: KiteText.body(color: colors.textPrimary)),
                    if (subtitle != null && subtitle.trim().isNotEmpty)
                      Text(subtitle.toUpperCase(), style: KiteText.note(color: colors.textMuted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
