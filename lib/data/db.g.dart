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
  late final GeneratedColumnWithTypeConverter<Sport, int> sport =
      GeneratedColumn<int>(
        'sport',
        aliasedName,
        false,
        type: DriftSqlType.int,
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
          DriftSqlType.int,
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
    );
  }

  @override
  $SessionsTable createAlias(String alias) {
    return $SessionsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<Sport, int, int> $convertersport =
      const EnumIndexConverter<Sport>(Sport.values);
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
  const SessionRow({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    this.spotName,
    this.notes,
    required this.metricsJson,
    required this.trackJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    {
      map['sport'] = Variable<int>($SessionsTable.$convertersport.toSql(sport));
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
        serializer.fromJson<int>(json['sport']),
      ),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      durationS: serializer.fromJson<int>(json['durationS']),
      spotName: serializer.fromJson<String?>(json['spotName']),
      notes: serializer.fromJson<String?>(json['notes']),
      metricsJson: serializer.fromJson<String>(json['metricsJson']),
      trackJson: serializer.fromJson<String>(json['trackJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sport': serializer.toJson<int>(
        $SessionsTable.$convertersport.toJson(sport),
      ),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'durationS': serializer.toJson<int>(durationS),
      'spotName': serializer.toJson<String?>(spotName),
      'notes': serializer.toJson<String?>(notes),
      'metricsJson': serializer.toJson<String>(metricsJson),
      'trackJson': serializer.toJson<String>(trackJson),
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
  }) => SessionRow(
    id: id ?? this.id,
    sport: sport ?? this.sport,
    startedAt: startedAt ?? this.startedAt,
    durationS: durationS ?? this.durationS,
    spotName: spotName.present ? spotName.value : this.spotName,
    notes: notes.present ? notes.value : this.notes,
    metricsJson: metricsJson ?? this.metricsJson,
    trackJson: trackJson ?? this.trackJson,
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
          ..write('trackJson: $trackJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    sport,
    startedAt,
    durationS,
    spotName,
    notes,
    metricsJson,
    trackJson,
  );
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
          other.trackJson == this.trackJson);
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
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sport = Value(sport),
       startedAt = Value(startedAt),
       durationS = Value(durationS),
       metricsJson = Value(metricsJson),
       trackJson = Value(trackJson);
  static Insertable<SessionRow> custom({
    Expression<String>? id,
    Expression<int>? sport,
    Expression<DateTime>? startedAt,
    Expression<int>? durationS,
    Expression<String>? spotName,
    Expression<String>? notes,
    Expression<String>? metricsJson,
    Expression<String>? trackJson,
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
      map['sport'] = Variable<int>(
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

abstract class _$KiteDb extends GeneratedDatabase {
  _$KiteDb(QueryExecutor e) : super(e);
  $KiteDbManager get managers => $KiteDbManager(this);
  late final $SessionsTable sessions = $SessionsTable(this);
  late final $GearItemsTable gearItems = $GearItemsTable(this);
  late final $SessionGearTable sessionGear = $SessionGearTable(this);
  late final SessionDao sessionDao = SessionDao(this as KiteDb);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    sessions,
    gearItems,
    sessionGear,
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

  ColumnWithTypeConverterFilters<Sport, Sport, int> get sport =>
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

  ColumnOrderings<int> get sport => $composableBuilder(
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

  GeneratedColumnWithTypeConverter<Sport, int> get sport =>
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
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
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
                  e.readTable(table),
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
                  e.readTable(table),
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

class $KiteDbManager {
  final _$KiteDb _db;
  $KiteDbManager(this._db);
  $$SessionsTableTableManager get sessions =>
      $$SessionsTableTableManager(_db, _db.sessions);
  $$GearItemsTableTableManager get gearItems =>
      $$GearItemsTableTableManager(_db, _db.gearItems);
  $$SessionGearTableTableManager get sessionGear =>
      $$SessionGearTableTableManager(_db, _db.sessionGear);
}
