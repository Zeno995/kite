// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'db.dart';

// ignore_for_file: type=lint
class $SessionsTable extends Sessions
    with TableInfo<$SessionsTable, SessionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<Sport, String> sport =
      GeneratedColumn<String>(
        'sport',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<Sport>($SessionsTable.$convertersport);
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<DateTime> startedAt = GeneratedColumn<DateTime>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationSMeta = const VerificationMeta(
    'durationS',
  );
  @override
  late final GeneratedColumn<int> durationS = GeneratedColumn<int>(
    'duration_s',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _spotNameMeta = const VerificationMeta(
    'spotName',
  );
  @override
  late final GeneratedColumn<String> spotName = GeneratedColumn<String>(
    'spot_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _metricsJsonMeta = const VerificationMeta(
    'metricsJson',
  );
  @override
  late final GeneratedColumn<String> metricsJson = GeneratedColumn<String>(
    'metrics_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _trackJsonMeta = const VerificationMeta(
    'trackJson',
  );
  @override
  late final GeneratedColumn<String> trackJson = GeneratedColumn<String>(
    'track_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _spotIdMeta = const VerificationMeta('spotId');
  @override
  late final GeneratedColumn<String> spotId = GeneratedColumn<String>(
    'spot_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _visibilityMeta = const VerificationMeta(
    'visibility',
  );
  @override
  late final GeneratedColumn<String> visibility = GeneratedColumn<String>(
    'visibility',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('private'),
  );
  static const VerificationMeta _publishedAtMeta = const VerificationMeta(
    'publishedAt',
  );
  @override
  late final GeneratedColumn<DateTime> publishedAt = GeneratedColumn<DateTime>(
    'published_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _clientUpdatedAtMeta = const VerificationMeta(
    'clientUpdatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> clientUpdatedAt =
      GeneratedColumn<DateTime>(
        'client_updated_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('local'),
  );
  static const VerificationMeta _syncErrorMeta = const VerificationMeta(
    'syncError',
  );
  @override
  late final GeneratedColumn<String> syncError = GeneratedColumn<String>(
    'sync_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _publishedByUserIdMeta = const VerificationMeta(
    'publishedByUserId',
  );
  @override
  late final GeneratedColumn<String> publishedByUserId =
      GeneratedColumn<String>(
        'published_by_user_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _conditionsJsonMeta = const VerificationMeta(
    'conditionsJson',
  );
  @override
  late final GeneratedColumn<String> conditionsJson = GeneratedColumn<String>(
    'conditions_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _feelingMeta = const VerificationMeta(
    'feeling',
  );
  @override
  late final GeneratedColumn<int> feeling = GeneratedColumn<int>(
    'feeling',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _metricsVersionMeta = const VerificationMeta(
    'metricsVersion',
  );
  @override
  late final GeneratedColumn<int> metricsVersion = GeneratedColumn<int>(
    'metrics_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _trackVersionMeta = const VerificationMeta(
    'trackVersion',
  );
  @override
  late final GeneratedColumn<int> trackVersion = GeneratedColumn<int>(
    'track_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _rawPayloadJsonMeta = const VerificationMeta(
    'rawPayloadJson',
  );
  @override
  late final GeneratedColumn<String> rawPayloadJson = GeneratedColumn<String>(
    'raw_payload_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _cropFromMsMeta = const VerificationMeta(
    'cropFromMs',
  );
  @override
  late final GeneratedColumn<int> cropFromMs = GeneratedColumn<int>(
    'crop_from_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _cropToMsMeta = const VerificationMeta(
    'cropToMs',
  );
  @override
  late final GeneratedColumn<int> cropToMs = GeneratedColumn<int>(
    'crop_to_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _deviceModelMeta = const VerificationMeta(
    'deviceModel',
  );
  @override
  late final GeneratedColumn<String> deviceModel = GeneratedColumn<String>(
    'device_model',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sport,
    startedAt,
    durationS,
    spotName,
    notes,
    metricsJson,
    trackJson,
    spotId,
    visibility,
    publishedAt,
    clientUpdatedAt,
    syncStatus,
    syncError,
    publishedByUserId,
    conditionsJson,
    feeling,
    metricsVersion,
    trackVersion,
    rawPayloadJson,
    cropFromMs,
    cropToMs,
    deviceModel,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sessions';
  @override
  VerificationContext validateIntegrity(
    Insertable<SessionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('duration_s')) {
      context.handle(
        _durationSMeta,
        durationS.isAcceptableOrUnknown(data['duration_s']!, _durationSMeta),
      );
    } else if (isInserting) {
      context.missing(_durationSMeta);
    }
    if (data.containsKey('spot_name')) {
      context.handle(
        _spotNameMeta,
        spotName.isAcceptableOrUnknown(data['spot_name']!, _spotNameMeta),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('metrics_json')) {
      context.handle(
        _metricsJsonMeta,
        metricsJson.isAcceptableOrUnknown(
          data['metrics_json']!,
          _metricsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_metricsJsonMeta);
    }
    if (data.containsKey('track_json')) {
      context.handle(
        _trackJsonMeta,
        trackJson.isAcceptableOrUnknown(data['track_json']!, _trackJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_trackJsonMeta);
    }
    if (data.containsKey('spot_id')) {
      context.handle(
        _spotIdMeta,
        spotId.isAcceptableOrUnknown(data['spot_id']!, _spotIdMeta),
      );
    }
    if (data.containsKey('visibility')) {
      context.handle(
        _visibilityMeta,
        visibility.isAcceptableOrUnknown(data['visibility']!, _visibilityMeta),
      );
    }
    if (data.containsKey('published_at')) {
      context.handle(
        _publishedAtMeta,
        publishedAt.isAcceptableOrUnknown(
          data['published_at']!,
          _publishedAtMeta,
        ),
      );
    }
    if (data.containsKey('client_updated_at')) {
      context.handle(
        _clientUpdatedAtMeta,
        clientUpdatedAt.isAcceptableOrUnknown(
          data['client_updated_at']!,
          _clientUpdatedAtMeta,
        ),
      );
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('sync_error')) {
      context.handle(
        _syncErrorMeta,
        syncError.isAcceptableOrUnknown(data['sync_error']!, _syncErrorMeta),
      );
    }
    if (data.containsKey('published_by_user_id')) {
      context.handle(
        _publishedByUserIdMeta,
        publishedByUserId.isAcceptableOrUnknown(
          data['published_by_user_id']!,
          _publishedByUserIdMeta,
        ),
      );
    }
    if (data.containsKey('conditions_json')) {
      context.handle(
        _conditionsJsonMeta,
        conditionsJson.isAcceptableOrUnknown(
          data['conditions_json']!,
          _conditionsJsonMeta,
        ),
      );
    }
    if (data.containsKey('feeling')) {
      context.handle(
        _feelingMeta,
        feeling.isAcceptableOrUnknown(data['feeling']!, _feelingMeta),
      );
    }
    if (data.containsKey('metrics_version')) {
      context.handle(
        _metricsVersionMeta,
        metricsVersion.isAcceptableOrUnknown(
          data['metrics_version']!,
          _metricsVersionMeta,
        ),
      );
    }
    if (data.containsKey('track_version')) {
      context.handle(
        _trackVersionMeta,
        trackVersion.isAcceptableOrUnknown(
          data['track_version']!,
          _trackVersionMeta,
        ),
      );
    }
    if (data.containsKey('raw_payload_json')) {
      context.handle(
        _rawPayloadJsonMeta,
        rawPayloadJson.isAcceptableOrUnknown(
          data['raw_payload_json']!,
          _rawPayloadJsonMeta,
        ),
      );
    }
    if (data.containsKey('crop_from_ms')) {
      context.handle(
        _cropFromMsMeta,
        cropFromMs.isAcceptableOrUnknown(
          data['crop_from_ms']!,
          _cropFromMsMeta,
        ),
      );
    }
    if (data.containsKey('crop_to_ms')) {
      context.handle(
        _cropToMsMeta,
        cropToMs.isAcceptableOrUnknown(data['crop_to_ms']!, _cropToMsMeta),
      );
    }
    if (data.containsKey('device_model')) {
      context.handle(
        _deviceModelMeta,
        deviceModel.isAcceptableOrUnknown(
          data['device_model']!,
          _deviceModelMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SessionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SessionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sport: $SessionsTable.$convertersport.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}sport'],
        )!,
      ),
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}started_at'],
      )!,
      durationS: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_s'],
      )!,
      spotName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}spot_name'],
      ),
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      metricsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metrics_json'],
      )!,
      trackJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_json'],
      )!,
      spotId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}spot_id'],
      ),
      visibility: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}visibility'],
      )!,
      publishedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}published_at'],
      ),
      clientUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}client_updated_at'],
      ),
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      syncError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_error'],
      ),
      publishedByUserId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}published_by_user_id'],
      ),
      conditionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conditions_json'],
      ),
      feeling: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}feeling'],
      ),
      metricsVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}metrics_version'],
      )!,
      trackVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}track_version'],
      )!,
      rawPayloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}raw_payload_json'],
      ),
      cropFromMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}crop_from_ms'],
      ),
      cropToMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}crop_to_ms'],
      ),
      deviceModel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_model'],
      ),
    );
  }

  @override
  $SessionsTable createAlias(String alias) {
    return $SessionsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<Sport, String, String> $convertersport =
      const EnumNameConverter<Sport>(Sport.values);
}

class SessionRow extends DataClass implements Insertable<SessionRow> {
  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;
  final String? spotName;
  final String? notes;
  final String metricsJson;
  final String trackJson;

  /// Id dello spot remoto (Supabase) collegato alla sessione. `null` finché
  /// la sessione resta locale o non è associata a uno spot noto.
  final String? spotId;

  /// Visibilità della sessione una volta pubblicata: `private` (default,
  /// mai vista da altri), `followers` o `public`.
  final String visibility;

  /// Timestamp della prima pubblicazione; `null` finché la sessione non è
  /// mai stata pubblicata. Dopo la pubblicazione la sessione è immutabile
  /// salvo i metadati (spec §4.2) — metriche e traccia non vengono mai
  /// riscritte.
  final DateTime? publishedAt;

  /// Timestamp lato client dell'ultima modifica ai metadati, usato per il
  /// last-write-wins della RPC di sync metadati (spec §4.2).
  final DateTime? clientUpdatedAt;

  /// Stato di sincronizzazione con Supabase: `local` (mai inviata),
  /// `queued` (in coda in [SyncOutbox]), `synced` o `failed` (dead-letter:
  /// tentativi esauriti o errore permanente — vedi [syncError]).
  final String syncStatus;

  /// Ultimo errore di sync leggibile dall'utente; valorizzato solo con
  /// [syncStatus] = `failed`, azzerato da un nuovo tentativo.
  final String? syncError;

  /// Id dell'utente Supabase che ha pubblicato la sessione, catturato al
  /// momento dell'enqueue e non a drain time: una coda accumulata da A non
  /// può mai essere caricata a nome di B.
  final String? publishedByUserId;

  /// Snapshot delle condizioni meteo all'ora di inizio (JSON di
  /// `SessionConditions`), `null` finché l'arricchimento non è riuscito.
  final String? conditionsJson;

  /// Feeling soggettivo post-sessione, opzionale.
  final int? feeling;

  /// Versione dello schema del blob [metricsJson], per far evolvere il
  /// formato delle metriche senza rompere le sessioni già salvate (backlog
  /// fase1b-vincoli-da-review, punto 5).
  final int metricsVersion;

  /// Versione dello schema del blob [trackJson], analogo a [metricsVersion].
  final int trackVersion;

  /// JSON del `WatchPayload` originale (track grezza, finestre IMU, salti
  /// on-device). Serve al crop post-sessione (spec §8): senza le finestre
  /// IMU un ricalcolo su un intervallo non potrebbe rifare `refineJumps`.
  /// `null` per le sessioni importate prima dello schema v4 e per quelle
  /// scaricate dal server (per loro il crop non è disponibile, mai stimato).
  final String? rawPayloadJson;

  /// Finestra [from, to] in ms (relativa al raw) dell'ultimo crop applicato;
  /// `null` = sessione intera. Solo per pre-popolare l'editor.
  final int? cropFromMs;
  final int? cropToMs;

  /// Modello del Watch che ha registrato la sessione (E5.8); `null` per
  /// righe precedenti alla v5 o payload senza il campo.
  final String? deviceModel;
  const SessionRow({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    this.spotName,
    this.notes,
    required this.metricsJson,
    required this.trackJson,
    this.spotId,
    required this.visibility,
    this.publishedAt,
    this.clientUpdatedAt,
    required this.syncStatus,
    this.syncError,
    this.publishedByUserId,
    this.conditionsJson,
    this.feeling,
    required this.metricsVersion,
    required this.trackVersion,
    this.rawPayloadJson,
    this.cropFromMs,
    this.cropToMs,
    this.deviceModel,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    {
      map['sport'] = Variable<String>(
        $SessionsTable.$convertersport.toSql(sport),
      );
    }
    map['started_at'] = Variable<DateTime>(startedAt);
    map['duration_s'] = Variable<int>(durationS);
    if (!nullToAbsent || spotName != null) {
      map['spot_name'] = Variable<String>(spotName);
    }
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['metrics_json'] = Variable<String>(metricsJson);
    map['track_json'] = Variable<String>(trackJson);
    if (!nullToAbsent || spotId != null) {
      map['spot_id'] = Variable<String>(spotId);
    }
    map['visibility'] = Variable<String>(visibility);
    if (!nullToAbsent || publishedAt != null) {
      map['published_at'] = Variable<DateTime>(publishedAt);
    }
    if (!nullToAbsent || clientUpdatedAt != null) {
      map['client_updated_at'] = Variable<DateTime>(clientUpdatedAt);
    }
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || syncError != null) {
      map['sync_error'] = Variable<String>(syncError);
    }
    if (!nullToAbsent || publishedByUserId != null) {
      map['published_by_user_id'] = Variable<String>(publishedByUserId);
    }
    if (!nullToAbsent || conditionsJson != null) {
      map['conditions_json'] = Variable<String>(conditionsJson);
    }
    if (!nullToAbsent || feeling != null) {
      map['feeling'] = Variable<int>(feeling);
    }
    map['metrics_version'] = Variable<int>(metricsVersion);
    map['track_version'] = Variable<int>(trackVersion);
    if (!nullToAbsent || rawPayloadJson != null) {
      map['raw_payload_json'] = Variable<String>(rawPayloadJson);
    }
    if (!nullToAbsent || cropFromMs != null) {
      map['crop_from_ms'] = Variable<int>(cropFromMs);
    }
    if (!nullToAbsent || cropToMs != null) {
      map['crop_to_ms'] = Variable<int>(cropToMs);
    }
    if (!nullToAbsent || deviceModel != null) {
      map['device_model'] = Variable<String>(deviceModel);
    }
    return map;
  }

  SessionsCompanion toCompanion(bool nullToAbsent) {
    return SessionsCompanion(
      id: Value(id),
      sport: Value(sport),
      startedAt: Value(startedAt),
      durationS: Value(durationS),
      spotName: spotName == null && nullToAbsent
          ? const Value.absent()
          : Value(spotName),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      metricsJson: Value(metricsJson),
      trackJson: Value(trackJson),
      spotId: spotId == null && nullToAbsent
          ? const Value.absent()
          : Value(spotId),
      visibility: Value(visibility),
      publishedAt: publishedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(publishedAt),
      clientUpdatedAt: clientUpdatedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(clientUpdatedAt),
      syncStatus: Value(syncStatus),
      syncError: syncError == null && nullToAbsent
          ? const Value.absent()
          : Value(syncError),
      publishedByUserId: publishedByUserId == null && nullToAbsent
          ? const Value.absent()
          : Value(publishedByUserId),
      conditionsJson: conditionsJson == null && nullToAbsent
          ? const Value.absent()
          : Value(conditionsJson),
      feeling: feeling == null && nullToAbsent
          ? const Value.absent()
          : Value(feeling),
      metricsVersion: Value(metricsVersion),
      trackVersion: Value(trackVersion),
      rawPayloadJson: rawPayloadJson == null && nullToAbsent
          ? const Value.absent()
          : Value(rawPayloadJson),
      cropFromMs: cropFromMs == null && nullToAbsent
          ? const Value.absent()
          : Value(cropFromMs),
      cropToMs: cropToMs == null && nullToAbsent
          ? const Value.absent()
          : Value(cropToMs),
      deviceModel: deviceModel == null && nullToAbsent
          ? const Value.absent()
          : Value(deviceModel),
    );
  }

  factory SessionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SessionRow(
      id: serializer.fromJson<String>(json['id']),
      sport: $SessionsTable.$convertersport.fromJson(
        serializer.fromJson<String>(json['sport']),
      ),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      durationS: serializer.fromJson<int>(json['durationS']),
      spotName: serializer.fromJson<String?>(json['spotName']),
      notes: serializer.fromJson<String?>(json['notes']),
      metricsJson: serializer.fromJson<String>(json['metricsJson']),
      trackJson: serializer.fromJson<String>(json['trackJson']),
      spotId: serializer.fromJson<String?>(json['spotId']),
      visibility: serializer.fromJson<String>(json['visibility']),
      publishedAt: serializer.fromJson<DateTime?>(json['publishedAt']),
      clientUpdatedAt: serializer.fromJson<DateTime?>(json['clientUpdatedAt']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      syncError: serializer.fromJson<String?>(json['syncError']),
      publishedByUserId: serializer.fromJson<String?>(
        json['publishedByUserId'],
      ),
      conditionsJson: serializer.fromJson<String?>(json['conditionsJson']),
      feeling: serializer.fromJson<int?>(json['feeling']),
      metricsVersion: serializer.fromJson<int>(json['metricsVersion']),
      trackVersion: serializer.fromJson<int>(json['trackVersion']),
      rawPayloadJson: serializer.fromJson<String?>(json['rawPayloadJson']),
      cropFromMs: serializer.fromJson<int?>(json['cropFromMs']),
      cropToMs: serializer.fromJson<int?>(json['cropToMs']),
      deviceModel: serializer.fromJson<String?>(json['deviceModel']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sport': serializer.toJson<String>(
        $SessionsTable.$convertersport.toJson(sport),
      ),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'durationS': serializer.toJson<int>(durationS),
      'spotName': serializer.toJson<String?>(spotName),
      'notes': serializer.toJson<String?>(notes),
      'metricsJson': serializer.toJson<String>(metricsJson),
      'trackJson': serializer.toJson<String>(trackJson),
      'spotId': serializer.toJson<String?>(spotId),
      'visibility': serializer.toJson<String>(visibility),
      'publishedAt': serializer.toJson<DateTime?>(publishedAt),
      'clientUpdatedAt': serializer.toJson<DateTime?>(clientUpdatedAt),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'syncError': serializer.toJson<String?>(syncError),
      'publishedByUserId': serializer.toJson<String?>(publishedByUserId),
      'conditionsJson': serializer.toJson<String?>(conditionsJson),
      'feeling': serializer.toJson<int?>(feeling),
      'metricsVersion': serializer.toJson<int>(metricsVersion),
      'trackVersion': serializer.toJson<int>(trackVersion),
      'rawPayloadJson': serializer.toJson<String?>(rawPayloadJson),
      'cropFromMs': serializer.toJson<int?>(cropFromMs),
      'cropToMs': serializer.toJson<int?>(cropToMs),
      'deviceModel': serializer.toJson<String?>(deviceModel),
    };
  }

  SessionRow copyWith({
    String? id,
    Sport? sport,
    DateTime? startedAt,
    int? durationS,
    Value<String?> spotName = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    String? metricsJson,
    String? trackJson,
    Value<String?> spotId = const Value.absent(),
    String? visibility,
    Value<DateTime?> publishedAt = const Value.absent(),
    Value<DateTime?> clientUpdatedAt = const Value.absent(),
    String? syncStatus,
    Value<String?> syncError = const Value.absent(),
    Value<String?> publishedByUserId = const Value.absent(),
    Value<String?> conditionsJson = const Value.absent(),
    Value<int?> feeling = const Value.absent(),
    int? metricsVersion,
    int? trackVersion,
    Value<String?> rawPayloadJson = const Value.absent(),
    Value<int?> cropFromMs = const Value.absent(),
    Value<int?> cropToMs = const Value.absent(),
    Value<String?> deviceModel = const Value.absent(),
  }) => SessionRow(
    id: id ?? this.id,
    sport: sport ?? this.sport,
    startedAt: startedAt ?? this.startedAt,
    durationS: durationS ?? this.durationS,
    spotName: spotName.present ? spotName.value : this.spotName,
    notes: notes.present ? notes.value : this.notes,
    metricsJson: metricsJson ?? this.metricsJson,
    trackJson: trackJson ?? this.trackJson,
    spotId: spotId.present ? spotId.value : this.spotId,
    visibility: visibility ?? this.visibility,
    publishedAt: publishedAt.present ? publishedAt.value : this.publishedAt,
    clientUpdatedAt: clientUpdatedAt.present
        ? clientUpdatedAt.value
        : this.clientUpdatedAt,
    syncStatus: syncStatus ?? this.syncStatus,
    syncError: syncError.present ? syncError.value : this.syncError,
    publishedByUserId: publishedByUserId.present
        ? publishedByUserId.value
        : this.publishedByUserId,
    conditionsJson: conditionsJson.present
        ? conditionsJson.value
        : this.conditionsJson,
    feeling: feeling.present ? feeling.value : this.feeling,
    metricsVersion: metricsVersion ?? this.metricsVersion,
    trackVersion: trackVersion ?? this.trackVersion,
    rawPayloadJson: rawPayloadJson.present
        ? rawPayloadJson.value
        : this.rawPayloadJson,
    cropFromMs: cropFromMs.present ? cropFromMs.value : this.cropFromMs,
    cropToMs: cropToMs.present ? cropToMs.value : this.cropToMs,
    deviceModel: deviceModel.present ? deviceModel.value : this.deviceModel,
  );
  SessionRow copyWithCompanion(SessionsCompanion data) {
    return SessionRow(
      id: data.id.present ? data.id.value : this.id,
      sport: data.sport.present ? data.sport.value : this.sport,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      durationS: data.durationS.present ? data.durationS.value : this.durationS,
      spotName: data.spotName.present ? data.spotName.value : this.spotName,
      notes: data.notes.present ? data.notes.value : this.notes,
      metricsJson: data.metricsJson.present
          ? data.metricsJson.value
          : this.metricsJson,
      trackJson: data.trackJson.present ? data.trackJson.value : this.trackJson,
      spotId: data.spotId.present ? data.spotId.value : this.spotId,
      visibility: data.visibility.present
          ? data.visibility.value
          : this.visibility,
      publishedAt: data.publishedAt.present
          ? data.publishedAt.value
          : this.publishedAt,
      clientUpdatedAt: data.clientUpdatedAt.present
          ? data.clientUpdatedAt.value
          : this.clientUpdatedAt,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      syncError: data.syncError.present ? data.syncError.value : this.syncError,
      publishedByUserId: data.publishedByUserId.present
          ? data.publishedByUserId.value
          : this.publishedByUserId,
      conditionsJson: data.conditionsJson.present
          ? data.conditionsJson.value
          : this.conditionsJson,
      feeling: data.feeling.present ? data.feeling.value : this.feeling,
      metricsVersion: data.metricsVersion.present
          ? data.metricsVersion.value
          : this.metricsVersion,
      trackVersion: data.trackVersion.present
          ? data.trackVersion.value
          : this.trackVersion,
      rawPayloadJson: data.rawPayloadJson.present
          ? data.rawPayloadJson.value
          : this.rawPayloadJson,
      cropFromMs: data.cropFromMs.present
          ? data.cropFromMs.value
          : this.cropFromMs,
      cropToMs: data.cropToMs.present ? data.cropToMs.value : this.cropToMs,
      deviceModel: data.deviceModel.present
          ? data.deviceModel.value
          : this.deviceModel,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SessionRow(')
          ..write('id: $id, ')
          ..write('sport: $sport, ')
          ..write('startedAt: $startedAt, ')
          ..write('durationS: $durationS, ')
          ..write('spotName: $spotName, ')
          ..write('notes: $notes, ')
          ..write('metricsJson: $metricsJson, ')
          ..write('trackJson: $trackJson, ')
          ..write('spotId: $spotId, ')
          ..write('visibility: $visibility, ')
          ..write('publishedAt: $publishedAt, ')
          ..write('clientUpdatedAt: $clientUpdatedAt, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncError: $syncError, ')
          ..write('publishedByUserId: $publishedByUserId, ')
          ..write('conditionsJson: $conditionsJson, ')
          ..write('feeling: $feeling, ')
          ..write('metricsVersion: $metricsVersion, ')
          ..write('trackVersion: $trackVersion, ')
          ..write('rawPayloadJson: $rawPayloadJson, ')
          ..write('cropFromMs: $cropFromMs, ')
          ..write('cropToMs: $cropToMs, ')
          ..write('deviceModel: $deviceModel')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    sport,
    startedAt,
    durationS,
    spotName,
    notes,
    metricsJson,
    trackJson,
    spotId,
    visibility,
    publishedAt,
    clientUpdatedAt,
    syncStatus,
    syncError,
    publishedByUserId,
    conditionsJson,
    feeling,
    metricsVersion,
    trackVersion,
    rawPayloadJson,
    cropFromMs,
    cropToMs,
    deviceModel,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SessionRow &&
          other.id == this.id &&
          other.sport == this.sport &&
          other.startedAt == this.startedAt &&
          other.durationS == this.durationS &&
          other.spotName == this.spotName &&
          other.notes == this.notes &&
          other.metricsJson == this.metricsJson &&
          other.trackJson == this.trackJson &&
          other.spotId == this.spotId &&
          other.visibility == this.visibility &&
          other.publishedAt == this.publishedAt &&
          other.clientUpdatedAt == this.clientUpdatedAt &&
          other.syncStatus == this.syncStatus &&
          other.syncError == this.syncError &&
          other.publishedByUserId == this.publishedByUserId &&
          other.conditionsJson == this.conditionsJson &&
          other.feeling == this.feeling &&
          other.metricsVersion == this.metricsVersion &&
          other.trackVersion == this.trackVersion &&
          other.rawPayloadJson == this.rawPayloadJson &&
          other.cropFromMs == this.cropFromMs &&
          other.cropToMs == this.cropToMs &&
          other.deviceModel == this.deviceModel);
}

class SessionsCompanion extends UpdateCompanion<SessionRow> {
  final Value<String> id;
  final Value<Sport> sport;
  final Value<DateTime> startedAt;
  final Value<int> durationS;
  final Value<String?> spotName;
  final Value<String?> notes;
  final Value<String> metricsJson;
  final Value<String> trackJson;
  final Value<String?> spotId;
  final Value<String> visibility;
  final Value<DateTime?> publishedAt;
  final Value<DateTime?> clientUpdatedAt;
  final Value<String> syncStatus;
  final Value<String?> syncError;
  final Value<String?> publishedByUserId;
  final Value<String?> conditionsJson;
  final Value<int?> feeling;
  final Value<int> metricsVersion;
  final Value<int> trackVersion;
  final Value<String?> rawPayloadJson;
  final Value<int?> cropFromMs;
  final Value<int?> cropToMs;
  final Value<String?> deviceModel;
  final Value<int> rowid;
  const SessionsCompanion({
    this.id = const Value.absent(),
    this.sport = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.durationS = const Value.absent(),
    this.spotName = const Value.absent(),
    this.notes = const Value.absent(),
    this.metricsJson = const Value.absent(),
    this.trackJson = const Value.absent(),
    this.spotId = const Value.absent(),
    this.visibility = const Value.absent(),
    this.publishedAt = const Value.absent(),
    this.clientUpdatedAt = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.syncError = const Value.absent(),
    this.publishedByUserId = const Value.absent(),
    this.conditionsJson = const Value.absent(),
    this.feeling = const Value.absent(),
    this.metricsVersion = const Value.absent(),
    this.trackVersion = const Value.absent(),
    this.rawPayloadJson = const Value.absent(),
    this.cropFromMs = const Value.absent(),
    this.cropToMs = const Value.absent(),
    this.deviceModel = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SessionsCompanion.insert({
    required String id,
    required Sport sport,
    required DateTime startedAt,
    required int durationS,
    this.spotName = const Value.absent(),
    this.notes = const Value.absent(),
    required String metricsJson,
    required String trackJson,
    this.spotId = const Value.absent(),
    this.visibility = const Value.absent(),
    this.publishedAt = const Value.absent(),
    this.clientUpdatedAt = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.syncError = const Value.absent(),
    this.publishedByUserId = const Value.absent(),
    this.conditionsJson = const Value.absent(),
    this.feeling = const Value.absent(),
    this.metricsVersion = const Value.absent(),
    this.trackVersion = const Value.absent(),
    this.rawPayloadJson = const Value.absent(),
    this.cropFromMs = const Value.absent(),
    this.cropToMs = const Value.absent(),
    this.deviceModel = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sport = Value(sport),
       startedAt = Value(startedAt),
       durationS = Value(durationS),
       metricsJson = Value(metricsJson),
       trackJson = Value(trackJson);
  static Insertable<SessionRow> custom({
    Expression<String>? id,
    Expression<String>? sport,
    Expression<DateTime>? startedAt,
    Expression<int>? durationS,
    Expression<String>? spotName,
    Expression<String>? notes,
    Expression<String>? metricsJson,
    Expression<String>? trackJson,
    Expression<String>? spotId,
    Expression<String>? visibility,
    Expression<DateTime>? publishedAt,
    Expression<DateTime>? clientUpdatedAt,
    Expression<String>? syncStatus,
    Expression<String>? syncError,
    Expression<String>? publishedByUserId,
    Expression<String>? conditionsJson,
    Expression<int>? feeling,
    Expression<int>? metricsVersion,
    Expression<int>? trackVersion,
    Expression<String>? rawPayloadJson,
    Expression<int>? cropFromMs,
    Expression<int>? cropToMs,
    Expression<String>? deviceModel,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sport != null) 'sport': sport,
      if (startedAt != null) 'started_at': startedAt,
      if (durationS != null) 'duration_s': durationS,
      if (spotName != null) 'spot_name': spotName,
      if (notes != null) 'notes': notes,
      if (metricsJson != null) 'metrics_json': metricsJson,
      if (trackJson != null) 'track_json': trackJson,
      if (spotId != null) 'spot_id': spotId,
      if (visibility != null) 'visibility': visibility,
      if (publishedAt != null) 'published_at': publishedAt,
      if (clientUpdatedAt != null) 'client_updated_at': clientUpdatedAt,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (syncError != null) 'sync_error': syncError,
      if (publishedByUserId != null) 'published_by_user_id': publishedByUserId,
      if (conditionsJson != null) 'conditions_json': conditionsJson,
      if (feeling != null) 'feeling': feeling,
      if (metricsVersion != null) 'metrics_version': metricsVersion,
      if (trackVersion != null) 'track_version': trackVersion,
      if (rawPayloadJson != null) 'raw_payload_json': rawPayloadJson,
      if (cropFromMs != null) 'crop_from_ms': cropFromMs,
      if (cropToMs != null) 'crop_to_ms': cropToMs,
      if (deviceModel != null) 'device_model': deviceModel,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SessionsCompanion copyWith({
    Value<String>? id,
    Value<Sport>? sport,
    Value<DateTime>? startedAt,
    Value<int>? durationS,
    Value<String?>? spotName,
    Value<String?>? notes,
    Value<String>? metricsJson,
    Value<String>? trackJson,
    Value<String?>? spotId,
    Value<String>? visibility,
    Value<DateTime?>? publishedAt,
    Value<DateTime?>? clientUpdatedAt,
    Value<String>? syncStatus,
    Value<String?>? syncError,
    Value<String?>? publishedByUserId,
    Value<String?>? conditionsJson,
    Value<int?>? feeling,
    Value<int>? metricsVersion,
    Value<int>? trackVersion,
    Value<String?>? rawPayloadJson,
    Value<int?>? cropFromMs,
    Value<int?>? cropToMs,
    Value<String?>? deviceModel,
    Value<int>? rowid,
  }) {
    return SessionsCompanion(
      id: id ?? this.id,
      sport: sport ?? this.sport,
      startedAt: startedAt ?? this.startedAt,
      durationS: durationS ?? this.durationS,
      spotName: spotName ?? this.spotName,
      notes: notes ?? this.notes,
      metricsJson: metricsJson ?? this.metricsJson,
      trackJson: trackJson ?? this.trackJson,
      spotId: spotId ?? this.spotId,
      visibility: visibility ?? this.visibility,
      publishedAt: publishedAt ?? this.publishedAt,
      clientUpdatedAt: clientUpdatedAt ?? this.clientUpdatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      syncError: syncError ?? this.syncError,
      publishedByUserId: publishedByUserId ?? this.publishedByUserId,
      conditionsJson: conditionsJson ?? this.conditionsJson,
      feeling: feeling ?? this.feeling,
      metricsVersion: metricsVersion ?? this.metricsVersion,
      trackVersion: trackVersion ?? this.trackVersion,
      rawPayloadJson: rawPayloadJson ?? this.rawPayloadJson,
      cropFromMs: cropFromMs ?? this.cropFromMs,
      cropToMs: cropToMs ?? this.cropToMs,
      deviceModel: deviceModel ?? this.deviceModel,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sport.present) {
      map['sport'] = Variable<String>(
        $SessionsTable.$convertersport.toSql(sport.value),
      );
    }
    if (startedAt.present) {
      map['started_at'] = Variable<DateTime>(startedAt.value);
    }
    if (durationS.present) {
      map['duration_s'] = Variable<int>(durationS.value);
    }
    if (spotName.present) {
      map['spot_name'] = Variable<String>(spotName.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (metricsJson.present) {
      map['metrics_json'] = Variable<String>(metricsJson.value);
    }
    if (trackJson.present) {
      map['track_json'] = Variable<String>(trackJson.value);
    }
    if (spotId.present) {
      map['spot_id'] = Variable<String>(spotId.value);
    }
    if (visibility.present) {
      map['visibility'] = Variable<String>(visibility.value);
    }
    if (publishedAt.present) {
      map['published_at'] = Variable<DateTime>(publishedAt.value);
    }
    if (clientUpdatedAt.present) {
      map['client_updated_at'] = Variable<DateTime>(clientUpdatedAt.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (syncError.present) {
      map['sync_error'] = Variable<String>(syncError.value);
    }
    if (publishedByUserId.present) {
      map['published_by_user_id'] = Variable<String>(publishedByUserId.value);
    }
    if (conditionsJson.present) {
      map['conditions_json'] = Variable<String>(conditionsJson.value);
    }
    if (feeling.present) {
      map['feeling'] = Variable<int>(feeling.value);
    }
    if (metricsVersion.present) {
      map['metrics_version'] = Variable<int>(metricsVersion.value);
    }
    if (trackVersion.present) {
      map['track_version'] = Variable<int>(trackVersion.value);
    }
    if (rawPayloadJson.present) {
      map['raw_payload_json'] = Variable<String>(rawPayloadJson.value);
    }
    if (cropFromMs.present) {
      map['crop_from_ms'] = Variable<int>(cropFromMs.value);
    }
    if (cropToMs.present) {
      map['crop_to_ms'] = Variable<int>(cropToMs.value);
    }
    if (deviceModel.present) {
      map['device_model'] = Variable<String>(deviceModel.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionsCompanion(')
          ..write('id: $id, ')
          ..write('sport: $sport, ')
          ..write('startedAt: $startedAt, ')
          ..write('durationS: $durationS, ')
          ..write('spotName: $spotName, ')
          ..write('notes: $notes, ')
          ..write('metricsJson: $metricsJson, ')
          ..write('trackJson: $trackJson, ')
          ..write('spotId: $spotId, ')
          ..write('visibility: $visibility, ')
          ..write('publishedAt: $publishedAt, ')
          ..write('clientUpdatedAt: $clientUpdatedAt, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncError: $syncError, ')
          ..write('publishedByUserId: $publishedByUserId, ')
          ..write('conditionsJson: $conditionsJson, ')
          ..write('feeling: $feeling, ')
          ..write('metricsVersion: $metricsVersion, ')
          ..write('trackVersion: $trackVersion, ')
          ..write('rawPayloadJson: $rawPayloadJson, ')
          ..write('cropFromMs: $cropFromMs, ')
          ..write('cropToMs: $cropToMs, ')
          ..write('deviceModel: $deviceModel, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $GearItemsTable extends GearItems
    with TableInfo<$GearItemsTable, GearRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GearItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeLabelMeta = const VerificationMeta(
    'sizeLabel',
  );
  @override
  late final GeneratedColumn<String> sizeLabel = GeneratedColumn<String>(
    'size_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, kind, name, sizeLabel];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'gear_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<GearRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('size_label')) {
      context.handle(
        _sizeLabelMeta,
        sizeLabel.isAcceptableOrUnknown(data['size_label']!, _sizeLabelMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeLabelMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  GearRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GearRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      sizeLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}size_label'],
      )!,
    );
  }

  @override
  $GearItemsTable createAlias(String alias) {
    return $GearItemsTable(attachedDatabase, alias);
  }
}

class GearRow extends DataClass implements Insertable<GearRow> {
  final String id;
  final String kind;
  final String name;
  final String sizeLabel;
  const GearRow({
    required this.id,
    required this.kind,
    required this.name,
    required this.sizeLabel,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['kind'] = Variable<String>(kind);
    map['name'] = Variable<String>(name);
    map['size_label'] = Variable<String>(sizeLabel);
    return map;
  }

  GearItemsCompanion toCompanion(bool nullToAbsent) {
    return GearItemsCompanion(
      id: Value(id),
      kind: Value(kind),
      name: Value(name),
      sizeLabel: Value(sizeLabel),
    );
  }

  factory GearRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GearRow(
      id: serializer.fromJson<String>(json['id']),
      kind: serializer.fromJson<String>(json['kind']),
      name: serializer.fromJson<String>(json['name']),
      sizeLabel: serializer.fromJson<String>(json['sizeLabel']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(kind),
      'name': serializer.toJson<String>(name),
      'sizeLabel': serializer.toJson<String>(sizeLabel),
    };
  }

  GearRow copyWith({
    String? id,
    String? kind,
    String? name,
    String? sizeLabel,
  }) => GearRow(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    name: name ?? this.name,
    sizeLabel: sizeLabel ?? this.sizeLabel,
  );
  GearRow copyWithCompanion(GearItemsCompanion data) {
    return GearRow(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      name: data.name.present ? data.name.value : this.name,
      sizeLabel: data.sizeLabel.present ? data.sizeLabel.value : this.sizeLabel,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GearRow(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('name: $name, ')
          ..write('sizeLabel: $sizeLabel')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, kind, name, sizeLabel);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GearRow &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.name == this.name &&
          other.sizeLabel == this.sizeLabel);
}

class GearItemsCompanion extends UpdateCompanion<GearRow> {
  final Value<String> id;
  final Value<String> kind;
  final Value<String> name;
  final Value<String> sizeLabel;
  final Value<int> rowid;
  const GearItemsCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.name = const Value.absent(),
    this.sizeLabel = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GearItemsCompanion.insert({
    required String id,
    required String kind,
    required String name,
    required String sizeLabel,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       kind = Value(kind),
       name = Value(name),
       sizeLabel = Value(sizeLabel);
  static Insertable<GearRow> custom({
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? name,
    Expression<String>? sizeLabel,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (name != null) 'name': name,
      if (sizeLabel != null) 'size_label': sizeLabel,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GearItemsCompanion copyWith({
    Value<String>? id,
    Value<String>? kind,
    Value<String>? name,
    Value<String>? sizeLabel,
    Value<int>? rowid,
  }) {
    return GearItemsCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      name: name ?? this.name,
      sizeLabel: sizeLabel ?? this.sizeLabel,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (sizeLabel.present) {
      map['size_label'] = Variable<String>(sizeLabel.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GearItemsCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('name: $name, ')
          ..write('sizeLabel: $sizeLabel, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SessionGearTable extends SessionGear
    with TableInfo<$SessionGearTable, SessionGearData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionGearTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sessionIdMeta = const VerificationMeta(
    'sessionId',
  );
  @override
  late final GeneratedColumn<String> sessionId = GeneratedColumn<String>(
    'session_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES sessions (id)',
    ),
  );
  static const VerificationMeta _gearIdMeta = const VerificationMeta('gearId');
  @override
  late final GeneratedColumn<String> gearId = GeneratedColumn<String>(
    'gear_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES gear_items (id)',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [sessionId, gearId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'session_gear';
  @override
  VerificationContext validateIntegrity(
    Insertable<SessionGearData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('session_id')) {
      context.handle(
        _sessionIdMeta,
        sessionId.isAcceptableOrUnknown(data['session_id']!, _sessionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sessionIdMeta);
    }
    if (data.containsKey('gear_id')) {
      context.handle(
        _gearIdMeta,
        gearId.isAcceptableOrUnknown(data['gear_id']!, _gearIdMeta),
      );
    } else if (isInserting) {
      context.missing(_gearIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {sessionId, gearId};
  @override
  SessionGearData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SessionGearData(
      sessionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}session_id'],
      )!,
      gearId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}gear_id'],
      )!,
    );
  }

  @override
  $SessionGearTable createAlias(String alias) {
    return $SessionGearTable(attachedDatabase, alias);
  }
}

class SessionGearData extends DataClass implements Insertable<SessionGearData> {
  final String sessionId;
  final String gearId;
  const SessionGearData({required this.sessionId, required this.gearId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['session_id'] = Variable<String>(sessionId);
    map['gear_id'] = Variable<String>(gearId);
    return map;
  }

  SessionGearCompanion toCompanion(bool nullToAbsent) {
    return SessionGearCompanion(
      sessionId: Value(sessionId),
      gearId: Value(gearId),
    );
  }

  factory SessionGearData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SessionGearData(
      sessionId: serializer.fromJson<String>(json['sessionId']),
      gearId: serializer.fromJson<String>(json['gearId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sessionId': serializer.toJson<String>(sessionId),
      'gearId': serializer.toJson<String>(gearId),
    };
  }

  SessionGearData copyWith({String? sessionId, String? gearId}) =>
      SessionGearData(
        sessionId: sessionId ?? this.sessionId,
        gearId: gearId ?? this.gearId,
      );
  SessionGearData copyWithCompanion(SessionGearCompanion data) {
    return SessionGearData(
      sessionId: data.sessionId.present ? data.sessionId.value : this.sessionId,
      gearId: data.gearId.present ? data.gearId.value : this.gearId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SessionGearData(')
          ..write('sessionId: $sessionId, ')
          ..write('gearId: $gearId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(sessionId, gearId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SessionGearData &&
          other.sessionId == this.sessionId &&
          other.gearId == this.gearId);
}

class SessionGearCompanion extends UpdateCompanion<SessionGearData> {
  final Value<String> sessionId;
  final Value<String> gearId;
  final Value<int> rowid;
  const SessionGearCompanion({
    this.sessionId = const Value.absent(),
    this.gearId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SessionGearCompanion.insert({
    required String sessionId,
    required String gearId,
    this.rowid = const Value.absent(),
  }) : sessionId = Value(sessionId),
       gearId = Value(gearId);
  static Insertable<SessionGearData> custom({
    Expression<String>? sessionId,
    Expression<String>? gearId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sessionId != null) 'session_id': sessionId,
      if (gearId != null) 'gear_id': gearId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SessionGearCompanion copyWith({
    Value<String>? sessionId,
    Value<String>? gearId,
    Value<int>? rowid,
  }) {
    return SessionGearCompanion(
      sessionId: sessionId ?? this.sessionId,
      gearId: gearId ?? this.gearId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (sessionId.present) {
      map['session_id'] = Variable<String>(sessionId.value);
    }
    if (gearId.present) {
      map['gear_id'] = Variable<String>(gearId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionGearCompanion(')
          ..write('sessionId: $sessionId, ')
          ..write('gearId: $gearId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncOutboxTable extends SyncOutbox
    with TableInfo<$SyncOutboxTable, SyncOutboxData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncOutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _refIdMeta = const VerificationMeta('refId');
  @override
  late final GeneratedColumn<String> refId = GeneratedColumn<String>(
    'ref_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _attemptsMeta = const VerificationMeta(
    'attempts',
  );
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nextRetryAtMeta = const VerificationMeta(
    'nextRetryAt',
  );
  @override
  late final GeneratedColumn<DateTime> nextRetryAt = GeneratedColumn<DateTime>(
    'next_retry_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kind,
    refId,
    userId,
    attempts,
    lastError,
    nextRetryAt,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_outbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncOutboxData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('ref_id')) {
      context.handle(
        _refIdMeta,
        refId.isAcceptableOrUnknown(data['ref_id']!, _refIdMeta),
      );
    } else if (isInserting) {
      context.missing(_refIdMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    }
    if (data.containsKey('attempts')) {
      context.handle(
        _attemptsMeta,
        attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('next_retry_at')) {
      context.handle(
        _nextRetryAtMeta,
        nextRetryAt.isAcceptableOrUnknown(
          data['next_retry_at']!,
          _nextRetryAtMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncOutboxData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncOutboxData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      refId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ref_id'],
      )!,
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      ),
      attempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempts'],
      )!,
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
      nextRetryAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}next_retry_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SyncOutboxTable createAlias(String alias) {
    return $SyncOutboxTable(attachedDatabase, alias);
  }
}

class SyncOutboxData extends DataClass implements Insertable<SyncOutboxData> {
  final int id;

  /// `publish_session` | `update_session_meta`.
  final String kind;

  /// Id della riga a cui l'operazione si riferisce (es. id sessione).
  final String refId;

  /// Utente per cui l'entry è stata accodata (stesso valore di
  /// `Sessions.publishedByUserId`); `null` solo per entry create prima di v3.
  final String? userId;
  final int attempts;
  final String? lastError;
  final DateTime? nextRetryAt;
  final DateTime createdAt;
  const SyncOutboxData({
    required this.id,
    required this.kind,
    required this.refId,
    this.userId,
    required this.attempts,
    this.lastError,
    this.nextRetryAt,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['kind'] = Variable<String>(kind);
    map['ref_id'] = Variable<String>(refId);
    if (!nullToAbsent || userId != null) {
      map['user_id'] = Variable<String>(userId);
    }
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    if (!nullToAbsent || nextRetryAt != null) {
      map['next_retry_at'] = Variable<DateTime>(nextRetryAt);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  SyncOutboxCompanion toCompanion(bool nullToAbsent) {
    return SyncOutboxCompanion(
      id: Value(id),
      kind: Value(kind),
      refId: Value(refId),
      userId: userId == null && nullToAbsent
          ? const Value.absent()
          : Value(userId),
      attempts: Value(attempts),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      nextRetryAt: nextRetryAt == null && nullToAbsent
          ? const Value.absent()
          : Value(nextRetryAt),
      createdAt: Value(createdAt),
    );
  }

  factory SyncOutboxData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncOutboxData(
      id: serializer.fromJson<int>(json['id']),
      kind: serializer.fromJson<String>(json['kind']),
      refId: serializer.fromJson<String>(json['refId']),
      userId: serializer.fromJson<String?>(json['userId']),
      attempts: serializer.fromJson<int>(json['attempts']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      nextRetryAt: serializer.fromJson<DateTime?>(json['nextRetryAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'kind': serializer.toJson<String>(kind),
      'refId': serializer.toJson<String>(refId),
      'userId': serializer.toJson<String?>(userId),
      'attempts': serializer.toJson<int>(attempts),
      'lastError': serializer.toJson<String?>(lastError),
      'nextRetryAt': serializer.toJson<DateTime?>(nextRetryAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SyncOutboxData copyWith({
    int? id,
    String? kind,
    String? refId,
    Value<String?> userId = const Value.absent(),
    int? attempts,
    Value<String?> lastError = const Value.absent(),
    Value<DateTime?> nextRetryAt = const Value.absent(),
    DateTime? createdAt,
  }) => SyncOutboxData(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    refId: refId ?? this.refId,
    userId: userId.present ? userId.value : this.userId,
    attempts: attempts ?? this.attempts,
    lastError: lastError.present ? lastError.value : this.lastError,
    nextRetryAt: nextRetryAt.present ? nextRetryAt.value : this.nextRetryAt,
    createdAt: createdAt ?? this.createdAt,
  );
  SyncOutboxData copyWithCompanion(SyncOutboxCompanion data) {
    return SyncOutboxData(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      refId: data.refId.present ? data.refId.value : this.refId,
      userId: data.userId.present ? data.userId.value : this.userId,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      nextRetryAt: data.nextRetryAt.present
          ? data.nextRetryAt.value
          : this.nextRetryAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncOutboxData(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('refId: $refId, ')
          ..write('userId: $userId, ')
          ..write('attempts: $attempts, ')
          ..write('lastError: $lastError, ')
          ..write('nextRetryAt: $nextRetryAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    refId,
    userId,
    attempts,
    lastError,
    nextRetryAt,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncOutboxData &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.refId == this.refId &&
          other.userId == this.userId &&
          other.attempts == this.attempts &&
          other.lastError == this.lastError &&
          other.nextRetryAt == this.nextRetryAt &&
          other.createdAt == this.createdAt);
}

class SyncOutboxCompanion extends UpdateCompanion<SyncOutboxData> {
  final Value<int> id;
  final Value<String> kind;
  final Value<String> refId;
  final Value<String?> userId;
  final Value<int> attempts;
  final Value<String?> lastError;
  final Value<DateTime?> nextRetryAt;
  final Value<DateTime> createdAt;
  const SyncOutboxCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.refId = const Value.absent(),
    this.userId = const Value.absent(),
    this.attempts = const Value.absent(),
    this.lastError = const Value.absent(),
    this.nextRetryAt = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  SyncOutboxCompanion.insert({
    this.id = const Value.absent(),
    required String kind,
    required String refId,
    this.userId = const Value.absent(),
    this.attempts = const Value.absent(),
    this.lastError = const Value.absent(),
    this.nextRetryAt = const Value.absent(),
    required DateTime createdAt,
  }) : kind = Value(kind),
       refId = Value(refId),
       createdAt = Value(createdAt);
  static Insertable<SyncOutboxData> custom({
    Expression<int>? id,
    Expression<String>? kind,
    Expression<String>? refId,
    Expression<String>? userId,
    Expression<int>? attempts,
    Expression<String>? lastError,
    Expression<DateTime>? nextRetryAt,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (refId != null) 'ref_id': refId,
      if (userId != null) 'user_id': userId,
      if (attempts != null) 'attempts': attempts,
      if (lastError != null) 'last_error': lastError,
      if (nextRetryAt != null) 'next_retry_at': nextRetryAt,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  SyncOutboxCompanion copyWith({
    Value<int>? id,
    Value<String>? kind,
    Value<String>? refId,
    Value<String?>? userId,
    Value<int>? attempts,
    Value<String?>? lastError,
    Value<DateTime?>? nextRetryAt,
    Value<DateTime>? createdAt,
  }) {
    return SyncOutboxCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      refId: refId ?? this.refId,
      userId: userId ?? this.userId,
      attempts: attempts ?? this.attempts,
      lastError: lastError ?? this.lastError,
      nextRetryAt: nextRetryAt ?? this.nextRetryAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (refId.present) {
      map['ref_id'] = Variable<String>(refId.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (nextRetryAt.present) {
      map['next_retry_at'] = Variable<DateTime>(nextRetryAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncOutboxCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('refId: $refId, ')
          ..write('userId: $userId, ')
          ..write('attempts: $attempts, ')
          ..write('lastError: $lastError, ')
          ..write('nextRetryAt: $nextRetryAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

abstract class _$KiteDb extends GeneratedDatabase {
  _$KiteDb(QueryExecutor e) : super(e);
  $KiteDbManager get managers => $KiteDbManager(this);
  late final $SessionsTable sessions = $SessionsTable(this);
  late final $GearItemsTable gearItems = $GearItemsTable(this);
  late final $SessionGearTable sessionGear = $SessionGearTable(this);
  late final $SyncOutboxTable syncOutbox = $SyncOutboxTable(this);
  late final SessionDao sessionDao = SessionDao(this as KiteDb);
  late final GearDao gearDao = GearDao(this as KiteDb);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    sessions,
    gearItems,
    sessionGear,
    syncOutbox,
  ];
}

typedef $$SessionsTableCreateCompanionBuilder =
    SessionsCompanion Function({
      required String id,
      required Sport sport,
      required DateTime startedAt,
      required int durationS,
      Value<String?> spotName,
      Value<String?> notes,
      required String metricsJson,
      required String trackJson,
      Value<String?> spotId,
      Value<String> visibility,
      Value<DateTime?> publishedAt,
      Value<DateTime?> clientUpdatedAt,
      Value<String> syncStatus,
      Value<String?> syncError,
      Value<String?> publishedByUserId,
      Value<String?> conditionsJson,
      Value<int?> feeling,
      Value<int> metricsVersion,
      Value<int> trackVersion,
      Value<String?> rawPayloadJson,
      Value<int?> cropFromMs,
      Value<int?> cropToMs,
      Value<String?> deviceModel,
      Value<int> rowid,
    });
typedef $$SessionsTableUpdateCompanionBuilder =
    SessionsCompanion Function({
      Value<String> id,
      Value<Sport> sport,
      Value<DateTime> startedAt,
      Value<int> durationS,
      Value<String?> spotName,
      Value<String?> notes,
      Value<String> metricsJson,
      Value<String> trackJson,
      Value<String?> spotId,
      Value<String> visibility,
      Value<DateTime?> publishedAt,
      Value<DateTime?> clientUpdatedAt,
      Value<String> syncStatus,
      Value<String?> syncError,
      Value<String?> publishedByUserId,
      Value<String?> conditionsJson,
      Value<int?> feeling,
      Value<int> metricsVersion,
      Value<int> trackVersion,
      Value<String?> rawPayloadJson,
      Value<int?> cropFromMs,
      Value<int?> cropToMs,
      Value<String?> deviceModel,
      Value<int> rowid,
    });

final class $$SessionsTableReferences
    extends BaseReferences<_$KiteDb, $SessionsTable, SessionRow> {
  $$SessionsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$SessionGearTable, List<SessionGearData>>
  _sessionGearRefsTable(_$KiteDb db) => MultiTypedResultKey.fromTable(
    db.sessionGear,
    aliasName: 'sessions__id__session_gear__session_id',
  );

  $$SessionGearTableProcessedTableManager get sessionGearRefs {
    final manager = $$SessionGearTableTableManager(
      $_db,
      $_db.sessionGear,
    ).filter((f) => f.sessionId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_sessionGearRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$SessionsTableFilterComposer extends Composer<_$KiteDb, $SessionsTable> {
  $$SessionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<Sport, Sport, String> get sport =>
      $composableBuilder(
        column: $table.sport,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationS => $composableBuilder(
    column: $table.durationS,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get spotName => $composableBuilder(
    column: $table.spotName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metricsJson => $composableBuilder(
    column: $table.metricsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get trackJson => $composableBuilder(
    column: $table.trackJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get spotId => $composableBuilder(
    column: $table.spotId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get visibility => $composableBuilder(
    column: $table.visibility,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get publishedAt => $composableBuilder(
    column: $table.publishedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get clientUpdatedAt => $composableBuilder(
    column: $table.clientUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncError => $composableBuilder(
    column: $table.syncError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publishedByUserId => $composableBuilder(
    column: $table.publishedByUserId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conditionsJson => $composableBuilder(
    column: $table.conditionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get feeling => $composableBuilder(
    column: $table.feeling,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get metricsVersion => $composableBuilder(
    column: $table.metricsVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get trackVersion => $composableBuilder(
    column: $table.trackVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rawPayloadJson => $composableBuilder(
    column: $table.rawPayloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cropFromMs => $composableBuilder(
    column: $table.cropFromMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cropToMs => $composableBuilder(
    column: $table.cropToMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceModel => $composableBuilder(
    column: $table.deviceModel,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> sessionGearRefs(
    Expression<bool> Function($$SessionGearTableFilterComposer f) f,
  ) {
    final $$SessionGearTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.sessionGear,
      getReferencedColumn: (t) => t.sessionId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionGearTableFilterComposer(
            $db: $db,
            $table: $db.sessionGear,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SessionsTableOrderingComposer
    extends Composer<_$KiteDb, $SessionsTable> {
  $$SessionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sport => $composableBuilder(
    column: $table.sport,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationS => $composableBuilder(
    column: $table.durationS,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get spotName => $composableBuilder(
    column: $table.spotName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metricsJson => $composableBuilder(
    column: $table.metricsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get trackJson => $composableBuilder(
    column: $table.trackJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get spotId => $composableBuilder(
    column: $table.spotId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get visibility => $composableBuilder(
    column: $table.visibility,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get publishedAt => $composableBuilder(
    column: $table.publishedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get clientUpdatedAt => $composableBuilder(
    column: $table.clientUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncError => $composableBuilder(
    column: $table.syncError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publishedByUserId => $composableBuilder(
    column: $table.publishedByUserId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conditionsJson => $composableBuilder(
    column: $table.conditionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get feeling => $composableBuilder(
    column: $table.feeling,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get metricsVersion => $composableBuilder(
    column: $table.metricsVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get trackVersion => $composableBuilder(
    column: $table.trackVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rawPayloadJson => $composableBuilder(
    column: $table.rawPayloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cropFromMs => $composableBuilder(
    column: $table.cropFromMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cropToMs => $composableBuilder(
    column: $table.cropToMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceModel => $composableBuilder(
    column: $table.deviceModel,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SessionsTableAnnotationComposer
    extends Composer<_$KiteDb, $SessionsTable> {
  $$SessionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<Sport, String> get sport =>
      $composableBuilder(column: $table.sport, builder: (column) => column);

  GeneratedColumn<DateTime> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<int> get durationS =>
      $composableBuilder(column: $table.durationS, builder: (column) => column);

  GeneratedColumn<String> get spotName =>
      $composableBuilder(column: $table.spotName, builder: (column) => column);

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get metricsJson => $composableBuilder(
    column: $table.metricsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get trackJson =>
      $composableBuilder(column: $table.trackJson, builder: (column) => column);

  GeneratedColumn<String> get spotId =>
      $composableBuilder(column: $table.spotId, builder: (column) => column);

  GeneratedColumn<String> get visibility => $composableBuilder(
    column: $table.visibility,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get publishedAt => $composableBuilder(
    column: $table.publishedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get clientUpdatedAt => $composableBuilder(
    column: $table.clientUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncError =>
      $composableBuilder(column: $table.syncError, builder: (column) => column);

  GeneratedColumn<String> get publishedByUserId => $composableBuilder(
    column: $table.publishedByUserId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get conditionsJson => $composableBuilder(
    column: $table.conditionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get feeling =>
      $composableBuilder(column: $table.feeling, builder: (column) => column);

  GeneratedColumn<int> get metricsVersion => $composableBuilder(
    column: $table.metricsVersion,
    builder: (column) => column,
  );

  GeneratedColumn<int> get trackVersion => $composableBuilder(
    column: $table.trackVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get rawPayloadJson => $composableBuilder(
    column: $table.rawPayloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get cropFromMs => $composableBuilder(
    column: $table.cropFromMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get cropToMs =>
      $composableBuilder(column: $table.cropToMs, builder: (column) => column);

  GeneratedColumn<String> get deviceModel => $composableBuilder(
    column: $table.deviceModel,
    builder: (column) => column,
  );

  Expression<T> sessionGearRefs<T extends Object>(
    Expression<T> Function($$SessionGearTableAnnotationComposer a) f,
  ) {
    final $$SessionGearTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.sessionGear,
      getReferencedColumn: (t) => t.sessionId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionGearTableAnnotationComposer(
            $db: $db,
            $table: $db.sessionGear,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SessionsTableTableManager
    extends
        RootTableManager<
          _$KiteDb,
          $SessionsTable,
          SessionRow,
          $$SessionsTableFilterComposer,
          $$SessionsTableOrderingComposer,
          $$SessionsTableAnnotationComposer,
          $$SessionsTableCreateCompanionBuilder,
          $$SessionsTableUpdateCompanionBuilder,
          (SessionRow, $$SessionsTableReferences),
          SessionRow,
          PrefetchHooks Function({bool sessionGearRefs})
        > {
  $$SessionsTableTableManager(_$KiteDb db, $SessionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<Sport> sport = const Value.absent(),
                Value<DateTime> startedAt = const Value.absent(),
                Value<int> durationS = const Value.absent(),
                Value<String?> spotName = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String> metricsJson = const Value.absent(),
                Value<String> trackJson = const Value.absent(),
                Value<String?> spotId = const Value.absent(),
                Value<String> visibility = const Value.absent(),
                Value<DateTime?> publishedAt = const Value.absent(),
                Value<DateTime?> clientUpdatedAt = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<String?> syncError = const Value.absent(),
                Value<String?> publishedByUserId = const Value.absent(),
                Value<String?> conditionsJson = const Value.absent(),
                Value<int?> feeling = const Value.absent(),
                Value<int> metricsVersion = const Value.absent(),
                Value<int> trackVersion = const Value.absent(),
                Value<String?> rawPayloadJson = const Value.absent(),
                Value<int?> cropFromMs = const Value.absent(),
                Value<int?> cropToMs = const Value.absent(),
                Value<String?> deviceModel = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionsCompanion(
                id: id,
                sport: sport,
                startedAt: startedAt,
                durationS: durationS,
                spotName: spotName,
                notes: notes,
                metricsJson: metricsJson,
                trackJson: trackJson,
                spotId: spotId,
                visibility: visibility,
                publishedAt: publishedAt,
                clientUpdatedAt: clientUpdatedAt,
                syncStatus: syncStatus,
                syncError: syncError,
                publishedByUserId: publishedByUserId,
                conditionsJson: conditionsJson,
                feeling: feeling,
                metricsVersion: metricsVersion,
                trackVersion: trackVersion,
                rawPayloadJson: rawPayloadJson,
                cropFromMs: cropFromMs,
                cropToMs: cropToMs,
                deviceModel: deviceModel,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required Sport sport,
                required DateTime startedAt,
                required int durationS,
                Value<String?> spotName = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                required String metricsJson,
                required String trackJson,
                Value<String?> spotId = const Value.absent(),
                Value<String> visibility = const Value.absent(),
                Value<DateTime?> publishedAt = const Value.absent(),
                Value<DateTime?> clientUpdatedAt = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<String?> syncError = const Value.absent(),
                Value<String?> publishedByUserId = const Value.absent(),
                Value<String?> conditionsJson = const Value.absent(),
                Value<int?> feeling = const Value.absent(),
                Value<int> metricsVersion = const Value.absent(),
                Value<int> trackVersion = const Value.absent(),
                Value<String?> rawPayloadJson = const Value.absent(),
                Value<int?> cropFromMs = const Value.absent(),
                Value<int?> cropToMs = const Value.absent(),
                Value<String?> deviceModel = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionsCompanion.insert(
                id: id,
                sport: sport,
                startedAt: startedAt,
                durationS: durationS,
                spotName: spotName,
                notes: notes,
                metricsJson: metricsJson,
                trackJson: trackJson,
                spotId: spotId,
                visibility: visibility,
                publishedAt: publishedAt,
                clientUpdatedAt: clientUpdatedAt,
                syncStatus: syncStatus,
                syncError: syncError,
                publishedByUserId: publishedByUserId,
                conditionsJson: conditionsJson,
                feeling: feeling,
                metricsVersion: metricsVersion,
                trackVersion: trackVersion,
                rawPayloadJson: rawPayloadJson,
                cropFromMs: cropFromMs,
                cropToMs: cropToMs,
                deviceModel: deviceModel,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SessionsTable, SessionRow>(table),
                  $$SessionsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sessionGearRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (sessionGearRefs) db.sessionGear],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (sessionGearRefs)
                    await $_getPrefetchedData<
                      SessionRow,
                      $SessionsTable,
                      SessionGearData
                    >(
                      currentTable: table,
                      referencedTable: $$SessionsTableReferences
                          ._sessionGearRefsTable(db),
                      managerFromTypedResult: (p0) => $$SessionsTableReferences(
                        db,
                        table,
                        p0,
                      ).sessionGearRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where((e) => e.sessionId == item.id),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$SessionsTableProcessedTableManager =
    ProcessedTableManager<
      _$KiteDb,
      $SessionsTable,
      SessionRow,
      $$SessionsTableFilterComposer,
      $$SessionsTableOrderingComposer,
      $$SessionsTableAnnotationComposer,
      $$SessionsTableCreateCompanionBuilder,
      $$SessionsTableUpdateCompanionBuilder,
      (SessionRow, $$SessionsTableReferences),
      SessionRow,
      PrefetchHooks Function({bool sessionGearRefs})
    >;
typedef $$GearItemsTableCreateCompanionBuilder =
    GearItemsCompanion Function({
      required String id,
      required String kind,
      required String name,
      required String sizeLabel,
      Value<int> rowid,
    });
typedef $$GearItemsTableUpdateCompanionBuilder =
    GearItemsCompanion Function({
      Value<String> id,
      Value<String> kind,
      Value<String> name,
      Value<String> sizeLabel,
      Value<int> rowid,
    });

final class $$GearItemsTableReferences
    extends BaseReferences<_$KiteDb, $GearItemsTable, GearRow> {
  $$GearItemsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$SessionGearTable, List<SessionGearData>>
  _sessionGearRefsTable(_$KiteDb db) => MultiTypedResultKey.fromTable(
    db.sessionGear,
    aliasName: 'gear_items__id__session_gear__gear_id',
  );

  $$SessionGearTableProcessedTableManager get sessionGearRefs {
    final manager = $$SessionGearTableTableManager(
      $_db,
      $_db.sessionGear,
    ).filter((f) => f.gearId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_sessionGearRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$GearItemsTableFilterComposer
    extends Composer<_$KiteDb, $GearItemsTable> {
  $$GearItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sizeLabel => $composableBuilder(
    column: $table.sizeLabel,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> sessionGearRefs(
    Expression<bool> Function($$SessionGearTableFilterComposer f) f,
  ) {
    final $$SessionGearTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.sessionGear,
      getReferencedColumn: (t) => t.gearId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionGearTableFilterComposer(
            $db: $db,
            $table: $db.sessionGear,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$GearItemsTableOrderingComposer
    extends Composer<_$KiteDb, $GearItemsTable> {
  $$GearItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sizeLabel => $composableBuilder(
    column: $table.sizeLabel,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$GearItemsTableAnnotationComposer
    extends Composer<_$KiteDb, $GearItemsTable> {
  $$GearItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get sizeLabel =>
      $composableBuilder(column: $table.sizeLabel, builder: (column) => column);

  Expression<T> sessionGearRefs<T extends Object>(
    Expression<T> Function($$SessionGearTableAnnotationComposer a) f,
  ) {
    final $$SessionGearTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.sessionGear,
      getReferencedColumn: (t) => t.gearId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionGearTableAnnotationComposer(
            $db: $db,
            $table: $db.sessionGear,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$GearItemsTableTableManager
    extends
        RootTableManager<
          _$KiteDb,
          $GearItemsTable,
          GearRow,
          $$GearItemsTableFilterComposer,
          $$GearItemsTableOrderingComposer,
          $$GearItemsTableAnnotationComposer,
          $$GearItemsTableCreateCompanionBuilder,
          $$GearItemsTableUpdateCompanionBuilder,
          (GearRow, $$GearItemsTableReferences),
          GearRow,
          PrefetchHooks Function({bool sessionGearRefs})
        > {
  $$GearItemsTableTableManager(_$KiteDb db, $GearItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$GearItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$GearItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$GearItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> sizeLabel = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GearItemsCompanion(
                id: id,
                kind: kind,
                name: name,
                sizeLabel: sizeLabel,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String kind,
                required String name,
                required String sizeLabel,
                Value<int> rowid = const Value.absent(),
              }) => GearItemsCompanion.insert(
                id: id,
                kind: kind,
                name: name,
                sizeLabel: sizeLabel,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$GearItemsTable, GearRow>(table),
                  $$GearItemsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sessionGearRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (sessionGearRefs) db.sessionGear],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (sessionGearRefs)
                    await $_getPrefetchedData<
                      GearRow,
                      $GearItemsTable,
                      SessionGearData
                    >(
                      currentTable: table,
                      referencedTable: $$GearItemsTableReferences
                          ._sessionGearRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$GearItemsTableReferences(
                            db,
                            table,
                            p0,
                          ).sessionGearRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where((e) => e.gearId == item.id),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$GearItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$KiteDb,
      $GearItemsTable,
      GearRow,
      $$GearItemsTableFilterComposer,
      $$GearItemsTableOrderingComposer,
      $$GearItemsTableAnnotationComposer,
      $$GearItemsTableCreateCompanionBuilder,
      $$GearItemsTableUpdateCompanionBuilder,
      (GearRow, $$GearItemsTableReferences),
      GearRow,
      PrefetchHooks Function({bool sessionGearRefs})
    >;
typedef $$SessionGearTableCreateCompanionBuilder =
    SessionGearCompanion Function({
      required String sessionId,
      required String gearId,
      Value<int> rowid,
    });
typedef $$SessionGearTableUpdateCompanionBuilder =
    SessionGearCompanion Function({
      Value<String> sessionId,
      Value<String> gearId,
      Value<int> rowid,
    });

final class $$SessionGearTableReferences
    extends BaseReferences<_$KiteDb, $SessionGearTable, SessionGearData> {
  $$SessionGearTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $SessionsTable _sessionIdTable(_$KiteDb db) =>
      db.sessions.createAlias('session_gear__session_id__sessions__id');

  $$SessionsTableProcessedTableManager get sessionId {
    final $_column = $_itemColumn<String>('session_id')!;

    final manager = $$SessionsTableTableManager(
      $_db,
      $_db.sessions,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sessionIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $GearItemsTable _gearIdTable(_$KiteDb db) =>
      db.gearItems.createAlias('session_gear__gear_id__gear_items__id');

  $$GearItemsTableProcessedTableManager get gearId {
    final $_column = $_itemColumn<String>('gear_id')!;

    final manager = $$GearItemsTableTableManager(
      $_db,
      $_db.gearItems,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_gearIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$SessionGearTableFilterComposer
    extends Composer<_$KiteDb, $SessionGearTable> {
  $$SessionGearTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$SessionsTableFilterComposer get sessionId {
    final $$SessionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sessionId,
      referencedTable: $db.sessions,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionsTableFilterComposer(
            $db: $db,
            $table: $db.sessions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$GearItemsTableFilterComposer get gearId {
    final $$GearItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.gearId,
      referencedTable: $db.gearItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$GearItemsTableFilterComposer(
            $db: $db,
            $table: $db.gearItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SessionGearTableOrderingComposer
    extends Composer<_$KiteDb, $SessionGearTable> {
  $$SessionGearTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$SessionsTableOrderingComposer get sessionId {
    final $$SessionsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sessionId,
      referencedTable: $db.sessions,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionsTableOrderingComposer(
            $db: $db,
            $table: $db.sessions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$GearItemsTableOrderingComposer get gearId {
    final $$GearItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.gearId,
      referencedTable: $db.gearItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$GearItemsTableOrderingComposer(
            $db: $db,
            $table: $db.gearItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SessionGearTableAnnotationComposer
    extends Composer<_$KiteDb, $SessionGearTable> {
  $$SessionGearTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$SessionsTableAnnotationComposer get sessionId {
    final $$SessionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sessionId,
      referencedTable: $db.sessions,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SessionsTableAnnotationComposer(
            $db: $db,
            $table: $db.sessions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$GearItemsTableAnnotationComposer get gearId {
    final $$GearItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.gearId,
      referencedTable: $db.gearItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$GearItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.gearItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SessionGearTableTableManager
    extends
        RootTableManager<
          _$KiteDb,
          $SessionGearTable,
          SessionGearData,
          $$SessionGearTableFilterComposer,
          $$SessionGearTableOrderingComposer,
          $$SessionGearTableAnnotationComposer,
          $$SessionGearTableCreateCompanionBuilder,
          $$SessionGearTableUpdateCompanionBuilder,
          (SessionGearData, $$SessionGearTableReferences),
          SessionGearData,
          PrefetchHooks Function({bool sessionId, bool gearId})
        > {
  $$SessionGearTableTableManager(_$KiteDb db, $SessionGearTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionGearTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionGearTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionGearTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> sessionId = const Value.absent(),
                Value<String> gearId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionGearCompanion(
                sessionId: sessionId,
                gearId: gearId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String sessionId,
                required String gearId,
                Value<int> rowid = const Value.absent(),
              }) => SessionGearCompanion.insert(
                sessionId: sessionId,
                gearId: gearId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SessionGearTable, SessionGearData>(table),
                  $$SessionGearTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sessionId = false, gearId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (sessionId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.sessionId,
                                referencedTable: $$SessionGearTableReferences
                                    ._sessionIdTable(db),
                                referencedColumn: $$SessionGearTableReferences
                                    ._sessionIdTable(db)
                                    .id,
                              )
                              as T;
                    }
                    if (gearId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.gearId,
                                referencedTable: $$SessionGearTableReferences
                                    ._gearIdTable(db),
                                referencedColumn: $$SessionGearTableReferences
                                    ._gearIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$SessionGearTableProcessedTableManager =
    ProcessedTableManager<
      _$KiteDb,
      $SessionGearTable,
      SessionGearData,
      $$SessionGearTableFilterComposer,
      $$SessionGearTableOrderingComposer,
      $$SessionGearTableAnnotationComposer,
      $$SessionGearTableCreateCompanionBuilder,
      $$SessionGearTableUpdateCompanionBuilder,
      (SessionGearData, $$SessionGearTableReferences),
      SessionGearData,
      PrefetchHooks Function({bool sessionId, bool gearId})
    >;
typedef $$SyncOutboxTableCreateCompanionBuilder =
    SyncOutboxCompanion Function({
      Value<int> id,
      required String kind,
      required String refId,
      Value<String?> userId,
      Value<int> attempts,
      Value<String?> lastError,
      Value<DateTime?> nextRetryAt,
      required DateTime createdAt,
    });
typedef $$SyncOutboxTableUpdateCompanionBuilder =
    SyncOutboxCompanion Function({
      Value<int> id,
      Value<String> kind,
      Value<String> refId,
      Value<String?> userId,
      Value<int> attempts,
      Value<String?> lastError,
      Value<DateTime?> nextRetryAt,
      Value<DateTime> createdAt,
    });

class $$SyncOutboxTableFilterComposer
    extends Composer<_$KiteDb, $SyncOutboxTable> {
  $$SyncOutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get refId => $composableBuilder(
    column: $table.refId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get nextRetryAt => $composableBuilder(
    column: $table.nextRetryAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncOutboxTableOrderingComposer
    extends Composer<_$KiteDb, $SyncOutboxTable> {
  $$SyncOutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get refId => $composableBuilder(
    column: $table.refId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get nextRetryAt => $composableBuilder(
    column: $table.nextRetryAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncOutboxTableAnnotationComposer
    extends Composer<_$KiteDb, $SyncOutboxTable> {
  $$SyncOutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get refId =>
      $composableBuilder(column: $table.refId, builder: (column) => column);

  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<DateTime> get nextRetryAt => $composableBuilder(
    column: $table.nextRetryAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SyncOutboxTableTableManager
    extends
        RootTableManager<
          _$KiteDb,
          $SyncOutboxTable,
          SyncOutboxData,
          $$SyncOutboxTableFilterComposer,
          $$SyncOutboxTableOrderingComposer,
          $$SyncOutboxTableAnnotationComposer,
          $$SyncOutboxTableCreateCompanionBuilder,
          $$SyncOutboxTableUpdateCompanionBuilder,
          (
            SyncOutboxData,
            BaseReferences<_$KiteDb, $SyncOutboxTable, SyncOutboxData>,
          ),
          SyncOutboxData,
          PrefetchHooks Function()
        > {
  $$SyncOutboxTableTableManager(_$KiteDb db, $SyncOutboxTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncOutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncOutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncOutboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> refId = const Value.absent(),
                Value<String?> userId = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<DateTime?> nextRetryAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => SyncOutboxCompanion(
                id: id,
                kind: kind,
                refId: refId,
                userId: userId,
                attempts: attempts,
                lastError: lastError,
                nextRetryAt: nextRetryAt,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String kind,
                required String refId,
                Value<String?> userId = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<DateTime?> nextRetryAt = const Value.absent(),
                required DateTime createdAt,
              }) => SyncOutboxCompanion.insert(
                id: id,
                kind: kind,
                refId: refId,
                userId: userId,
                attempts: attempts,
                lastError: lastError,
                nextRetryAt: nextRetryAt,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncOutboxTable, SyncOutboxData>(table),
                  BaseReferences<_$KiteDb, $SyncOutboxTable, SyncOutboxData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncOutboxTableProcessedTableManager =
    ProcessedTableManager<
      _$KiteDb,
      $SyncOutboxTable,
      SyncOutboxData,
      $$SyncOutboxTableFilterComposer,
      $$SyncOutboxTableOrderingComposer,
      $$SyncOutboxTableAnnotationComposer,
      $$SyncOutboxTableCreateCompanionBuilder,
      $$SyncOutboxTableUpdateCompanionBuilder,
      (
        SyncOutboxData,
        BaseReferences<_$KiteDb, $SyncOutboxTable, SyncOutboxData>,
      ),
      SyncOutboxData,
      PrefetchHooks Function()
    >;

class $KiteDbManager {
  final _$KiteDb _db;
  $KiteDbManager(this._db);
  $$SessionsTableTableManager get sessions =>
      $$SessionsTableTableManager(_db, _db.sessions);
  $$GearItemsTableTableManager get gearItems =>
      $$GearItemsTableTableManager(_db, _db.gearItems);
  $$SessionGearTableTableManager get sessionGear =>
      $$SessionGearTableTableManager(_db, _db.sessionGear);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db, _db.syncOutbox);
}
