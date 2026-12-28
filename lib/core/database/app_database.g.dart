// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $LibraryFoldersTable extends LibraryFolders
    with TableInfo<$LibraryFoldersTable, LibraryFolder> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LibraryFoldersTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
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
  static const VerificationMeta _lastScannedAtMeta = const VerificationMeta(
    'lastScannedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastScannedAt =
      GeneratedColumn<DateTime>(
        'last_scanned_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [id, path, name, lastScannedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'library_folders';
  @override
  VerificationContext validateIntegrity(
    Insertable<LibraryFolder> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('last_scanned_at')) {
      context.handle(
        _lastScannedAtMeta,
        lastScannedAt.isAcceptableOrUnknown(
          data['last_scanned_at']!,
          _lastScannedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LibraryFolder map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LibraryFolder(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      lastScannedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_scanned_at'],
      ),
    );
  }

  @override
  $LibraryFoldersTable createAlias(String alias) {
    return $LibraryFoldersTable(attachedDatabase, alias);
  }
}

class LibraryFolder extends DataClass implements Insertable<LibraryFolder> {
  final int id;
  final String path;
  final String name;
  final DateTime? lastScannedAt;
  const LibraryFolder({
    required this.id,
    required this.path,
    required this.name,
    this.lastScannedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['path'] = Variable<String>(path);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || lastScannedAt != null) {
      map['last_scanned_at'] = Variable<DateTime>(lastScannedAt);
    }
    return map;
  }

  LibraryFoldersCompanion toCompanion(bool nullToAbsent) {
    return LibraryFoldersCompanion(
      id: Value(id),
      path: Value(path),
      name: Value(name),
      lastScannedAt: lastScannedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastScannedAt),
    );
  }

  factory LibraryFolder.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LibraryFolder(
      id: serializer.fromJson<int>(json['id']),
      path: serializer.fromJson<String>(json['path']),
      name: serializer.fromJson<String>(json['name']),
      lastScannedAt: serializer.fromJson<DateTime?>(json['lastScannedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'path': serializer.toJson<String>(path),
      'name': serializer.toJson<String>(name),
      'lastScannedAt': serializer.toJson<DateTime?>(lastScannedAt),
    };
  }

  LibraryFolder copyWith({
    int? id,
    String? path,
    String? name,
    Value<DateTime?> lastScannedAt = const Value.absent(),
  }) => LibraryFolder(
    id: id ?? this.id,
    path: path ?? this.path,
    name: name ?? this.name,
    lastScannedAt: lastScannedAt.present
        ? lastScannedAt.value
        : this.lastScannedAt,
  );
  LibraryFolder copyWithCompanion(LibraryFoldersCompanion data) {
    return LibraryFolder(
      id: data.id.present ? data.id.value : this.id,
      path: data.path.present ? data.path.value : this.path,
      name: data.name.present ? data.name.value : this.name,
      lastScannedAt: data.lastScannedAt.present
          ? data.lastScannedAt.value
          : this.lastScannedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LibraryFolder(')
          ..write('id: $id, ')
          ..write('path: $path, ')
          ..write('name: $name, ')
          ..write('lastScannedAt: $lastScannedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, path, name, lastScannedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LibraryFolder &&
          other.id == this.id &&
          other.path == this.path &&
          other.name == this.name &&
          other.lastScannedAt == this.lastScannedAt);
}

class LibraryFoldersCompanion extends UpdateCompanion<LibraryFolder> {
  final Value<int> id;
  final Value<String> path;
  final Value<String> name;
  final Value<DateTime?> lastScannedAt;
  const LibraryFoldersCompanion({
    this.id = const Value.absent(),
    this.path = const Value.absent(),
    this.name = const Value.absent(),
    this.lastScannedAt = const Value.absent(),
  });
  LibraryFoldersCompanion.insert({
    this.id = const Value.absent(),
    required String path,
    required String name,
    this.lastScannedAt = const Value.absent(),
  }) : path = Value(path),
       name = Value(name);
  static Insertable<LibraryFolder> custom({
    Expression<int>? id,
    Expression<String>? path,
    Expression<String>? name,
    Expression<DateTime>? lastScannedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (path != null) 'path': path,
      if (name != null) 'name': name,
      if (lastScannedAt != null) 'last_scanned_at': lastScannedAt,
    });
  }

  LibraryFoldersCompanion copyWith({
    Value<int>? id,
    Value<String>? path,
    Value<String>? name,
    Value<DateTime?>? lastScannedAt,
  }) {
    return LibraryFoldersCompanion(
      id: id ?? this.id,
      path: path ?? this.path,
      name: name ?? this.name,
      lastScannedAt: lastScannedAt ?? this.lastScannedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (lastScannedAt.present) {
      map['last_scanned_at'] = Variable<DateTime>(lastScannedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LibraryFoldersCompanion(')
          ..write('id: $id, ')
          ..write('path: $path, ')
          ..write('name: $name, ')
          ..write('lastScannedAt: $lastScannedAt')
          ..write(')'))
        .toString();
  }
}

class $FolderBindingsTable extends FolderBindings
    with TableInfo<$FolderBindingsTable, FolderBinding> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FolderBindingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _folderIdMeta = const VerificationMeta(
    'folderId',
  );
  @override
  late final GeneratedColumn<int> folderId = GeneratedColumn<int>(
    'folder_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES library_folders (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _directoryMeta = const VerificationMeta(
    'directory',
  );
  @override
  late final GeneratedColumn<String> directory = GeneratedColumn<String>(
    'directory',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _seriesKeyMeta = const VerificationMeta(
    'seriesKey',
  );
  @override
  late final GeneratedColumn<String> seriesKey = GeneratedColumn<String>(
    'series_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectIdMeta = const VerificationMeta(
    'subjectId',
  );
  @override
  late final GeneratedColumn<int> subjectId = GeneratedColumn<int>(
    'subject_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _episodeOffsetMeta = const VerificationMeta(
    'episodeOffset',
  );
  @override
  late final GeneratedColumn<int> episodeOffset = GeneratedColumn<int>(
    'episode_offset',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    folderId,
    directory,
    seriesKey,
    subjectId,
    episodeOffset,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'folder_bindings';
  @override
  VerificationContext validateIntegrity(
    Insertable<FolderBinding> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('folder_id')) {
      context.handle(
        _folderIdMeta,
        folderId.isAcceptableOrUnknown(data['folder_id']!, _folderIdMeta),
      );
    } else if (isInserting) {
      context.missing(_folderIdMeta);
    }
    if (data.containsKey('directory')) {
      context.handle(
        _directoryMeta,
        directory.isAcceptableOrUnknown(data['directory']!, _directoryMeta),
      );
    } else if (isInserting) {
      context.missing(_directoryMeta);
    }
    if (data.containsKey('series_key')) {
      context.handle(
        _seriesKeyMeta,
        seriesKey.isAcceptableOrUnknown(data['series_key']!, _seriesKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_seriesKeyMeta);
    }
    if (data.containsKey('subject_id')) {
      context.handle(
        _subjectIdMeta,
        subjectId.isAcceptableOrUnknown(data['subject_id']!, _subjectIdMeta),
      );
    } else if (isInserting) {
      context.missing(_subjectIdMeta);
    }
    if (data.containsKey('episode_offset')) {
      context.handle(
        _episodeOffsetMeta,
        episodeOffset.isAcceptableOrUnknown(
          data['episode_offset']!,
          _episodeOffsetMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_episodeOffsetMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {directory, seriesKey};
  @override
  FolderBinding map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FolderBinding(
      folderId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}folder_id'],
      )!,
      directory: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}directory'],
      )!,
      seriesKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}series_key'],
      )!,
      subjectId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}subject_id'],
      )!,
      episodeOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}episode_offset'],
      )!,
    );
  }

  @override
  $FolderBindingsTable createAlias(String alias) {
    return $FolderBindingsTable(attachedDatabase, alias);
  }
}

class FolderBinding extends DataClass implements Insertable<FolderBinding> {
  final int folderId;
  final String directory;
  final String seriesKey;
  final int subjectId;
  final int episodeOffset;
  const FolderBinding({
    required this.folderId,
    required this.directory,
    required this.seriesKey,
    required this.subjectId,
    required this.episodeOffset,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['folder_id'] = Variable<int>(folderId);
    map['directory'] = Variable<String>(directory);
    map['series_key'] = Variable<String>(seriesKey);
    map['subject_id'] = Variable<int>(subjectId);
    map['episode_offset'] = Variable<int>(episodeOffset);
    return map;
  }

  FolderBindingsCompanion toCompanion(bool nullToAbsent) {
    return FolderBindingsCompanion(
      folderId: Value(folderId),
      directory: Value(directory),
      seriesKey: Value(seriesKey),
      subjectId: Value(subjectId),
      episodeOffset: Value(episodeOffset),
    );
  }

  factory FolderBinding.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FolderBinding(
      folderId: serializer.fromJson<int>(json['folderId']),
      directory: serializer.fromJson<String>(json['directory']),
      seriesKey: serializer.fromJson<String>(json['seriesKey']),
      subjectId: serializer.fromJson<int>(json['subjectId']),
      episodeOffset: serializer.fromJson<int>(json['episodeOffset']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'folderId': serializer.toJson<int>(folderId),
      'directory': serializer.toJson<String>(directory),
      'seriesKey': serializer.toJson<String>(seriesKey),
      'subjectId': serializer.toJson<int>(subjectId),
      'episodeOffset': serializer.toJson<int>(episodeOffset),
    };
  }

  FolderBinding copyWith({
    int? folderId,
    String? directory,
    String? seriesKey,
    int? subjectId,
    int? episodeOffset,
  }) => FolderBinding(
    folderId: folderId ?? this.folderId,
    directory: directory ?? this.directory,
    seriesKey: seriesKey ?? this.seriesKey,
    subjectId: subjectId ?? this.subjectId,
    episodeOffset: episodeOffset ?? this.episodeOffset,
  );
  FolderBinding copyWithCompanion(FolderBindingsCompanion data) {
    return FolderBinding(
      folderId: data.folderId.present ? data.folderId.value : this.folderId,
      directory: data.directory.present ? data.directory.value : this.directory,
      seriesKey: data.seriesKey.present ? data.seriesKey.value : this.seriesKey,
      subjectId: data.subjectId.present ? data.subjectId.value : this.subjectId,
      episodeOffset: data.episodeOffset.present
          ? data.episodeOffset.value
          : this.episodeOffset,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FolderBinding(')
          ..write('folderId: $folderId, ')
          ..write('directory: $directory, ')
          ..write('seriesKey: $seriesKey, ')
          ..write('subjectId: $subjectId, ')
          ..write('episodeOffset: $episodeOffset')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(folderId, directory, seriesKey, subjectId, episodeOffset);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FolderBinding &&
          other.folderId == this.folderId &&
          other.directory == this.directory &&
          other.seriesKey == this.seriesKey &&
          other.subjectId == this.subjectId &&
          other.episodeOffset == this.episodeOffset);
}

class FolderBindingsCompanion extends UpdateCompanion<FolderBinding> {
  final Value<int> folderId;
  final Value<String> directory;
  final Value<String> seriesKey;
  final Value<int> subjectId;
  final Value<int> episodeOffset;
  final Value<int> rowid;
  const FolderBindingsCompanion({
    this.folderId = const Value.absent(),
    this.directory = const Value.absent(),
    this.seriesKey = const Value.absent(),
    this.subjectId = const Value.absent(),
    this.episodeOffset = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FolderBindingsCompanion.insert({
    required int folderId,
    required String directory,
    required String seriesKey,
    required int subjectId,
    required int episodeOffset,
    this.rowid = const Value.absent(),
  }) : folderId = Value(folderId),
       directory = Value(directory),
       seriesKey = Value(seriesKey),
       subjectId = Value(subjectId),
       episodeOffset = Value(episodeOffset);
  static Insertable<FolderBinding> custom({
    Expression<int>? folderId,
    Expression<String>? directory,
    Expression<String>? seriesKey,
    Expression<int>? subjectId,
    Expression<int>? episodeOffset,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (folderId != null) 'folder_id': folderId,
      if (directory != null) 'directory': directory,
      if (seriesKey != null) 'series_key': seriesKey,
      if (subjectId != null) 'subject_id': subjectId,
      if (episodeOffset != null) 'episode_offset': episodeOffset,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FolderBindingsCompanion copyWith({
    Value<int>? folderId,
    Value<String>? directory,
    Value<String>? seriesKey,
    Value<int>? subjectId,
    Value<int>? episodeOffset,
    Value<int>? rowid,
  }) {
    return FolderBindingsCompanion(
      folderId: folderId ?? this.folderId,
      directory: directory ?? this.directory,
      seriesKey: seriesKey ?? this.seriesKey,
      subjectId: subjectId ?? this.subjectId,
      episodeOffset: episodeOffset ?? this.episodeOffset,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (folderId.present) {
      map['folder_id'] = Variable<int>(folderId.value);
    }
    if (directory.present) {
      map['directory'] = Variable<String>(directory.value);
    }
    if (seriesKey.present) {
      map['series_key'] = Variable<String>(seriesKey.value);
    }
    if (subjectId.present) {
      map['subject_id'] = Variable<int>(subjectId.value);
    }
    if (episodeOffset.present) {
      map['episode_offset'] = Variable<int>(episodeOffset.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FolderBindingsCompanion(')
          ..write('folderId: $folderId, ')
          ..write('directory: $directory, ')
          ..write('seriesKey: $seriesKey, ')
          ..write('subjectId: $subjectId, ')
          ..write('episodeOffset: $episodeOffset, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AnimeSubjectsTable extends AnimeSubjects
    with TableInfo<$AnimeSubjectsTable, AnimeSubject> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AnimeSubjectsTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _bgmSubjectIdMeta = const VerificationMeta(
    'bgmSubjectId',
  );
  @override
  late final GeneratedColumn<int> bgmSubjectId = GeneratedColumn<int>(
    'bgm_subject_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _dandanAnimeIdMeta = const VerificationMeta(
    'dandanAnimeId',
  );
  @override
  late final GeneratedColumn<int> dandanAnimeId = GeneratedColumn<int>(
    'dandan_anime_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleCnMeta = const VerificationMeta(
    'titleCn',
  );
  @override
  late final GeneratedColumn<String> titleCn = GeneratedColumn<String>(
    'title_cn',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverUrlMeta = const VerificationMeta(
    'coverUrl',
  );
  @override
  late final GeneratedColumn<String> coverUrl = GeneratedColumn<String>(
    'cover_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _totalEpisodesMeta = const VerificationMeta(
    'totalEpisodes',
  );
  @override
  late final GeneratedColumn<int> totalEpisodes = GeneratedColumn<int>(
    'total_episodes',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _collectionTypeMeta = const VerificationMeta(
    'collectionType',
  );
  @override
  late final GeneratedColumn<int> collectionType = GeneratedColumn<int>(
    'collection_type',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bgmSubjectId,
    dandanAnimeId,
    title,
    titleCn,
    coverUrl,
    totalEpisodes,
    collectionType,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'anime_subjects';
  @override
  VerificationContext validateIntegrity(
    Insertable<AnimeSubject> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('bgm_subject_id')) {
      context.handle(
        _bgmSubjectIdMeta,
        bgmSubjectId.isAcceptableOrUnknown(
          data['bgm_subject_id']!,
          _bgmSubjectIdMeta,
        ),
      );
    }
    if (data.containsKey('dandan_anime_id')) {
      context.handle(
        _dandanAnimeIdMeta,
        dandanAnimeId.isAcceptableOrUnknown(
          data['dandan_anime_id']!,
          _dandanAnimeIdMeta,
        ),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('title_cn')) {
      context.handle(
        _titleCnMeta,
        titleCn.isAcceptableOrUnknown(data['title_cn']!, _titleCnMeta),
      );
    }
    if (data.containsKey('cover_url')) {
      context.handle(
        _coverUrlMeta,
        coverUrl.isAcceptableOrUnknown(data['cover_url']!, _coverUrlMeta),
      );
    }
    if (data.containsKey('total_episodes')) {
      context.handle(
        _totalEpisodesMeta,
        totalEpisodes.isAcceptableOrUnknown(
          data['total_episodes']!,
          _totalEpisodesMeta,
        ),
      );
    }
    if (data.containsKey('collection_type')) {
      context.handle(
        _collectionTypeMeta,
        collectionType.isAcceptableOrUnknown(
          data['collection_type']!,
          _collectionTypeMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AnimeSubject map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AnimeSubject(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      bgmSubjectId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bgm_subject_id'],
      ),
      dandanAnimeId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}dandan_anime_id'],
      ),
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      titleCn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_cn'],
      ),
      coverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_url'],
      ),
      totalEpisodes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_episodes'],
      ),
      collectionType: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}collection_type'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $AnimeSubjectsTable createAlias(String alias) {
    return $AnimeSubjectsTable(attachedDatabase, alias);
  }
}

class AnimeSubject extends DataClass implements Insertable<AnimeSubject> {
  final int id;
  final int? bgmSubjectId;
  final int? dandanAnimeId;
  final String title;
  final String? titleCn;
  final String? coverUrl;
  final int? totalEpisodes;

  /// Bangumi collection type: 1=wish, 2=collect, 3=doing, 4=on_hold, 5=dropped
  final int? collectionType;
  final DateTime updatedAt;
  const AnimeSubject({
    required this.id,
    this.bgmSubjectId,
    this.dandanAnimeId,
    required this.title,
    this.titleCn,
    this.coverUrl,
    this.totalEpisodes,
    this.collectionType,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || bgmSubjectId != null) {
      map['bgm_subject_id'] = Variable<int>(bgmSubjectId);
    }
    if (!nullToAbsent || dandanAnimeId != null) {
      map['dandan_anime_id'] = Variable<int>(dandanAnimeId);
    }
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || titleCn != null) {
      map['title_cn'] = Variable<String>(titleCn);
    }
    if (!nullToAbsent || coverUrl != null) {
      map['cover_url'] = Variable<String>(coverUrl);
    }
    if (!nullToAbsent || totalEpisodes != null) {
      map['total_episodes'] = Variable<int>(totalEpisodes);
    }
    if (!nullToAbsent || collectionType != null) {
      map['collection_type'] = Variable<int>(collectionType);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  AnimeSubjectsCompanion toCompanion(bool nullToAbsent) {
    return AnimeSubjectsCompanion(
      id: Value(id),
      bgmSubjectId: bgmSubjectId == null && nullToAbsent
          ? const Value.absent()
          : Value(bgmSubjectId),
      dandanAnimeId: dandanAnimeId == null && nullToAbsent
          ? const Value.absent()
          : Value(dandanAnimeId),
      title: Value(title),
      titleCn: titleCn == null && nullToAbsent
          ? const Value.absent()
          : Value(titleCn),
      coverUrl: coverUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(coverUrl),
      totalEpisodes: totalEpisodes == null && nullToAbsent
          ? const Value.absent()
          : Value(totalEpisodes),
      collectionType: collectionType == null && nullToAbsent
          ? const Value.absent()
          : Value(collectionType),
      updatedAt: Value(updatedAt),
    );
  }

  factory AnimeSubject.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AnimeSubject(
      id: serializer.fromJson<int>(json['id']),
      bgmSubjectId: serializer.fromJson<int?>(json['bgmSubjectId']),
      dandanAnimeId: serializer.fromJson<int?>(json['dandanAnimeId']),
      title: serializer.fromJson<String>(json['title']),
      titleCn: serializer.fromJson<String?>(json['titleCn']),
      coverUrl: serializer.fromJson<String?>(json['coverUrl']),
      totalEpisodes: serializer.fromJson<int?>(json['totalEpisodes']),
      collectionType: serializer.fromJson<int?>(json['collectionType']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'bgmSubjectId': serializer.toJson<int?>(bgmSubjectId),
      'dandanAnimeId': serializer.toJson<int?>(dandanAnimeId),
      'title': serializer.toJson<String>(title),
      'titleCn': serializer.toJson<String?>(titleCn),
      'coverUrl': serializer.toJson<String?>(coverUrl),
      'totalEpisodes': serializer.toJson<int?>(totalEpisodes),
      'collectionType': serializer.toJson<int?>(collectionType),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  AnimeSubject copyWith({
    int? id,
    Value<int?> bgmSubjectId = const Value.absent(),
    Value<int?> dandanAnimeId = const Value.absent(),
    String? title,
    Value<String?> titleCn = const Value.absent(),
    Value<String?> coverUrl = const Value.absent(),
    Value<int?> totalEpisodes = const Value.absent(),
    Value<int?> collectionType = const Value.absent(),
    DateTime? updatedAt,
  }) => AnimeSubject(
    id: id ?? this.id,
    bgmSubjectId: bgmSubjectId.present ? bgmSubjectId.value : this.bgmSubjectId,
    dandanAnimeId: dandanAnimeId.present
        ? dandanAnimeId.value
        : this.dandanAnimeId,
    title: title ?? this.title,
    titleCn: titleCn.present ? titleCn.value : this.titleCn,
    coverUrl: coverUrl.present ? coverUrl.value : this.coverUrl,
    totalEpisodes: totalEpisodes.present
        ? totalEpisodes.value
        : this.totalEpisodes,
    collectionType: collectionType.present
        ? collectionType.value
        : this.collectionType,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  AnimeSubject copyWithCompanion(AnimeSubjectsCompanion data) {
    return AnimeSubject(
      id: data.id.present ? data.id.value : this.id,
      bgmSubjectId: data.bgmSubjectId.present
          ? data.bgmSubjectId.value
          : this.bgmSubjectId,
      dandanAnimeId: data.dandanAnimeId.present
          ? data.dandanAnimeId.value
          : this.dandanAnimeId,
      title: data.title.present ? data.title.value : this.title,
      titleCn: data.titleCn.present ? data.titleCn.value : this.titleCn,
      coverUrl: data.coverUrl.present ? data.coverUrl.value : this.coverUrl,
      totalEpisodes: data.totalEpisodes.present
          ? data.totalEpisodes.value
          : this.totalEpisodes,
      collectionType: data.collectionType.present
          ? data.collectionType.value
          : this.collectionType,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AnimeSubject(')
          ..write('id: $id, ')
          ..write('bgmSubjectId: $bgmSubjectId, ')
          ..write('dandanAnimeId: $dandanAnimeId, ')
          ..write('title: $title, ')
          ..write('titleCn: $titleCn, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('totalEpisodes: $totalEpisodes, ')
          ..write('collectionType: $collectionType, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    bgmSubjectId,
    dandanAnimeId,
    title,
    titleCn,
    coverUrl,
    totalEpisodes,
    collectionType,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AnimeSubject &&
          other.id == this.id &&
          other.bgmSubjectId == this.bgmSubjectId &&
          other.dandanAnimeId == this.dandanAnimeId &&
          other.title == this.title &&
          other.titleCn == this.titleCn &&
          other.coverUrl == this.coverUrl &&
          other.totalEpisodes == this.totalEpisodes &&
          other.collectionType == this.collectionType &&
          other.updatedAt == this.updatedAt);
}

class AnimeSubjectsCompanion extends UpdateCompanion<AnimeSubject> {
  final Value<int> id;
  final Value<int?> bgmSubjectId;
  final Value<int?> dandanAnimeId;
  final Value<String> title;
  final Value<String?> titleCn;
  final Value<String?> coverUrl;
  final Value<int?> totalEpisodes;
  final Value<int?> collectionType;
  final Value<DateTime> updatedAt;
  const AnimeSubjectsCompanion({
    this.id = const Value.absent(),
    this.bgmSubjectId = const Value.absent(),
    this.dandanAnimeId = const Value.absent(),
    this.title = const Value.absent(),
    this.titleCn = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.totalEpisodes = const Value.absent(),
    this.collectionType = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  AnimeSubjectsCompanion.insert({
    this.id = const Value.absent(),
    this.bgmSubjectId = const Value.absent(),
    this.dandanAnimeId = const Value.absent(),
    required String title,
    this.titleCn = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.totalEpisodes = const Value.absent(),
    this.collectionType = const Value.absent(),
    this.updatedAt = const Value.absent(),
  }) : title = Value(title);
  static Insertable<AnimeSubject> custom({
    Expression<int>? id,
    Expression<int>? bgmSubjectId,
    Expression<int>? dandanAnimeId,
    Expression<String>? title,
    Expression<String>? titleCn,
    Expression<String>? coverUrl,
    Expression<int>? totalEpisodes,
    Expression<int>? collectionType,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bgmSubjectId != null) 'bgm_subject_id': bgmSubjectId,
      if (dandanAnimeId != null) 'dandan_anime_id': dandanAnimeId,
      if (title != null) 'title': title,
      if (titleCn != null) 'title_cn': titleCn,
      if (coverUrl != null) 'cover_url': coverUrl,
      if (totalEpisodes != null) 'total_episodes': totalEpisodes,
      if (collectionType != null) 'collection_type': collectionType,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  AnimeSubjectsCompanion copyWith({
    Value<int>? id,
    Value<int?>? bgmSubjectId,
    Value<int?>? dandanAnimeId,
    Value<String>? title,
    Value<String?>? titleCn,
    Value<String?>? coverUrl,
    Value<int?>? totalEpisodes,
    Value<int?>? collectionType,
    Value<DateTime>? updatedAt,
  }) {
    return AnimeSubjectsCompanion(
      id: id ?? this.id,
      bgmSubjectId: bgmSubjectId ?? this.bgmSubjectId,
      dandanAnimeId: dandanAnimeId ?? this.dandanAnimeId,
      title: title ?? this.title,
      titleCn: titleCn ?? this.titleCn,
      coverUrl: coverUrl ?? this.coverUrl,
      totalEpisodes: totalEpisodes ?? this.totalEpisodes,
      collectionType: collectionType ?? this.collectionType,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (bgmSubjectId.present) {
      map['bgm_subject_id'] = Variable<int>(bgmSubjectId.value);
    }
    if (dandanAnimeId.present) {
      map['dandan_anime_id'] = Variable<int>(dandanAnimeId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (titleCn.present) {
      map['title_cn'] = Variable<String>(titleCn.value);
    }
    if (coverUrl.present) {
      map['cover_url'] = Variable<String>(coverUrl.value);
    }
    if (totalEpisodes.present) {
      map['total_episodes'] = Variable<int>(totalEpisodes.value);
    }
    if (collectionType.present) {
      map['collection_type'] = Variable<int>(collectionType.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AnimeSubjectsCompanion(')
          ..write('id: $id, ')
          ..write('bgmSubjectId: $bgmSubjectId, ')
          ..write('dandanAnimeId: $dandanAnimeId, ')
          ..write('title: $title, ')
          ..write('titleCn: $titleCn, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('totalEpisodes: $totalEpisodes, ')
          ..write('collectionType: $collectionType, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $LocalMediaFilesTable extends LocalMediaFiles
    with TableInfo<$LocalMediaFilesTable, LocalMediaFile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalMediaFilesTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _folderIdMeta = const VerificationMeta(
    'folderId',
  );
  @override
  late final GeneratedColumn<int> folderId = GeneratedColumn<int>(
    'folder_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES library_folders (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _filePathMeta = const VerificationMeta(
    'filePath',
  );
  @override
  late final GeneratedColumn<String> filePath = GeneratedColumn<String>(
    'file_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileSizeMeta = const VerificationMeta(
    'fileSize',
  );
  @override
  late final GeneratedColumn<int> fileSize = GeneratedColumn<int>(
    'file_size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileHash16mbMeta = const VerificationMeta(
    'fileHash16mb',
  );
  @override
  late final GeneratedColumn<String> fileHash16mb = GeneratedColumn<String>(
    'file_hash16mb',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastPositionMsMeta = const VerificationMeta(
    'lastPositionMs',
  );
  @override
  late final GeneratedColumn<int> lastPositionMs = GeneratedColumn<int>(
    'last_position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _dandanAnimeIdMeta = const VerificationMeta(
    'dandanAnimeId',
  );
  @override
  late final GeneratedColumn<int> dandanAnimeId = GeneratedColumn<int>(
    'dandan_anime_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dandanEpisodeIdMeta = const VerificationMeta(
    'dandanEpisodeId',
  );
  @override
  late final GeneratedColumn<int> dandanEpisodeId = GeneratedColumn<int>(
    'dandan_episode_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bgmSubjectIdMeta = const VerificationMeta(
    'bgmSubjectId',
  );
  @override
  late final GeneratedColumn<int> bgmSubjectId = GeneratedColumn<int>(
    'bgm_subject_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bgmEpisodeIdMeta = const VerificationMeta(
    'bgmEpisodeId',
  );
  @override
  late final GeneratedColumn<int> bgmEpisodeId = GeneratedColumn<int>(
    'bgm_episode_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _episodeSortMeta = const VerificationMeta(
    'episodeSort',
  );
  @override
  late final GeneratedColumn<double> episodeSort = GeneratedColumn<double>(
    'episode_sort',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _episodeTypeMeta = const VerificationMeta(
    'episodeType',
  );
  @override
  late final GeneratedColumn<int> episodeType = GeneratedColumn<int>(
    'episode_type',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _matchSourceMeta = const VerificationMeta(
    'matchSource',
  );
  @override
  late final GeneratedColumn<String> matchSource = GeneratedColumn<String>(
    'match_source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('auto'),
  );
  static const VerificationMeta _bgmSyncedMeta = const VerificationMeta(
    'bgmSynced',
  );
  @override
  late final GeneratedColumn<bool> bgmSynced = GeneratedColumn<bool>(
    'bgm_synced',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("bgm_synced" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _lastPlayedAtMeta = const VerificationMeta(
    'lastPlayedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastPlayedAt = GeneratedColumn<DateTime>(
    'last_played_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    folderId,
    filePath,
    fileName,
    fileSize,
    fileHash16mb,
    durationMs,
    lastPositionMs,
    dandanAnimeId,
    dandanEpisodeId,
    bgmSubjectId,
    bgmEpisodeId,
    episodeSort,
    episodeType,
    matchSource,
    bgmSynced,
    lastPlayedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_media_files';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalMediaFile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('folder_id')) {
      context.handle(
        _folderIdMeta,
        folderId.isAcceptableOrUnknown(data['folder_id']!, _folderIdMeta),
      );
    }
    if (data.containsKey('file_path')) {
      context.handle(
        _filePathMeta,
        filePath.isAcceptableOrUnknown(data['file_path']!, _filePathMeta),
      );
    } else if (isInserting) {
      context.missing(_filePathMeta);
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    } else if (isInserting) {
      context.missing(_fileNameMeta);
    }
    if (data.containsKey('file_size')) {
      context.handle(
        _fileSizeMeta,
        fileSize.isAcceptableOrUnknown(data['file_size']!, _fileSizeMeta),
      );
    } else if (isInserting) {
      context.missing(_fileSizeMeta);
    }
    if (data.containsKey('file_hash16mb')) {
      context.handle(
        _fileHash16mbMeta,
        fileHash16mb.isAcceptableOrUnknown(
          data['file_hash16mb']!,
          _fileHash16mbMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fileHash16mbMeta);
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('last_position_ms')) {
      context.handle(
        _lastPositionMsMeta,
        lastPositionMs.isAcceptableOrUnknown(
          data['last_position_ms']!,
          _lastPositionMsMeta,
        ),
      );
    }
    if (data.containsKey('dandan_anime_id')) {
      context.handle(
        _dandanAnimeIdMeta,
        dandanAnimeId.isAcceptableOrUnknown(
          data['dandan_anime_id']!,
          _dandanAnimeIdMeta,
        ),
      );
    }
    if (data.containsKey('dandan_episode_id')) {
      context.handle(
        _dandanEpisodeIdMeta,
        dandanEpisodeId.isAcceptableOrUnknown(
          data['dandan_episode_id']!,
          _dandanEpisodeIdMeta,
        ),
      );
    }
    if (data.containsKey('bgm_subject_id')) {
      context.handle(
        _bgmSubjectIdMeta,
        bgmSubjectId.isAcceptableOrUnknown(
          data['bgm_subject_id']!,
          _bgmSubjectIdMeta,
        ),
      );
    }
    if (data.containsKey('bgm_episode_id')) {
      context.handle(
        _bgmEpisodeIdMeta,
        bgmEpisodeId.isAcceptableOrUnknown(
          data['bgm_episode_id']!,
          _bgmEpisodeIdMeta,
        ),
      );
    }
    if (data.containsKey('episode_sort')) {
      context.handle(
        _episodeSortMeta,
        episodeSort.isAcceptableOrUnknown(
          data['episode_sort']!,
          _episodeSortMeta,
        ),
      );
    }
    if (data.containsKey('episode_type')) {
      context.handle(
        _episodeTypeMeta,
        episodeType.isAcceptableOrUnknown(
          data['episode_type']!,
          _episodeTypeMeta,
        ),
      );
    }
    if (data.containsKey('match_source')) {
      context.handle(
        _matchSourceMeta,
        matchSource.isAcceptableOrUnknown(
          data['match_source']!,
          _matchSourceMeta,
        ),
      );
    }
    if (data.containsKey('bgm_synced')) {
      context.handle(
        _bgmSyncedMeta,
        bgmSynced.isAcceptableOrUnknown(data['bgm_synced']!, _bgmSyncedMeta),
      );
    }
    if (data.containsKey('last_played_at')) {
      context.handle(
        _lastPlayedAtMeta,
        lastPlayedAt.isAcceptableOrUnknown(
          data['last_played_at']!,
          _lastPlayedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalMediaFile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalMediaFile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      folderId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}folder_id'],
      ),
      filePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_path'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      )!,
      fileSize: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_size'],
      )!,
      fileHash16mb: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_hash16mb'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      lastPositionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_position_ms'],
      )!,
      dandanAnimeId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}dandan_anime_id'],
      ),
      dandanEpisodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}dandan_episode_id'],
      ),
      bgmSubjectId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bgm_subject_id'],
      ),
      bgmEpisodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bgm_episode_id'],
      ),
      episodeSort: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}episode_sort'],
      ),
      episodeType: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}episode_type'],
      ),
      matchSource: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}match_source'],
      )!,
      bgmSynced: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}bgm_synced'],
      )!,
      lastPlayedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_played_at'],
      ),
    );
  }

  @override
  $LocalMediaFilesTable createAlias(String alias) {
    return $LocalMediaFilesTable(attachedDatabase, alias);
  }
}

class LocalMediaFile extends DataClass implements Insertable<LocalMediaFile> {
  final int id;
  final int? folderId;
  final String filePath;
  final String fileName;
  final int fileSize;
  final String fileHash16mb;
  final int durationMs;
  final int lastPositionMs;
  final int? dandanAnimeId;
  final int? dandanEpisodeId;
  final int? bgmSubjectId;
  final int? bgmEpisodeId;
  final double? episodeSort;

  /// Bangumi 章节类型：`0` = 本篇，`1` = SP，`2+` = OP/ED/预告/其它。
  /// 旧版存量记录可能为 `null`，业务层按文件名特征回退推断。
  final int? episodeType;

  /// 'auto' or 'manual'. Manual bindings must not be overwritten by rescans.
  final String matchSource;
  final bool bgmSynced;
  final DateTime? lastPlayedAt;
  const LocalMediaFile({
    required this.id,
    this.folderId,
    required this.filePath,
    required this.fileName,
    required this.fileSize,
    required this.fileHash16mb,
    required this.durationMs,
    required this.lastPositionMs,
    this.dandanAnimeId,
    this.dandanEpisodeId,
    this.bgmSubjectId,
    this.bgmEpisodeId,
    this.episodeSort,
    this.episodeType,
    required this.matchSource,
    required this.bgmSynced,
    this.lastPlayedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || folderId != null) {
      map['folder_id'] = Variable<int>(folderId);
    }
    map['file_path'] = Variable<String>(filePath);
    map['file_name'] = Variable<String>(fileName);
    map['file_size'] = Variable<int>(fileSize);
    map['file_hash16mb'] = Variable<String>(fileHash16mb);
    map['duration_ms'] = Variable<int>(durationMs);
    map['last_position_ms'] = Variable<int>(lastPositionMs);
    if (!nullToAbsent || dandanAnimeId != null) {
      map['dandan_anime_id'] = Variable<int>(dandanAnimeId);
    }
    if (!nullToAbsent || dandanEpisodeId != null) {
      map['dandan_episode_id'] = Variable<int>(dandanEpisodeId);
    }
    if (!nullToAbsent || bgmSubjectId != null) {
      map['bgm_subject_id'] = Variable<int>(bgmSubjectId);
    }
    if (!nullToAbsent || bgmEpisodeId != null) {
      map['bgm_episode_id'] = Variable<int>(bgmEpisodeId);
    }
    if (!nullToAbsent || episodeSort != null) {
      map['episode_sort'] = Variable<double>(episodeSort);
    }
    if (!nullToAbsent || episodeType != null) {
      map['episode_type'] = Variable<int>(episodeType);
    }
    map['match_source'] = Variable<String>(matchSource);
    map['bgm_synced'] = Variable<bool>(bgmSynced);
    if (!nullToAbsent || lastPlayedAt != null) {
      map['last_played_at'] = Variable<DateTime>(lastPlayedAt);
    }
    return map;
  }

  LocalMediaFilesCompanion toCompanion(bool nullToAbsent) {
    return LocalMediaFilesCompanion(
      id: Value(id),
      folderId: folderId == null && nullToAbsent
          ? const Value.absent()
          : Value(folderId),
      filePath: Value(filePath),
      fileName: Value(fileName),
      fileSize: Value(fileSize),
      fileHash16mb: Value(fileHash16mb),
      durationMs: Value(durationMs),
      lastPositionMs: Value(lastPositionMs),
      dandanAnimeId: dandanAnimeId == null && nullToAbsent
          ? const Value.absent()
          : Value(dandanAnimeId),
      dandanEpisodeId: dandanEpisodeId == null && nullToAbsent
          ? const Value.absent()
          : Value(dandanEpisodeId),
      bgmSubjectId: bgmSubjectId == null && nullToAbsent
          ? const Value.absent()
          : Value(bgmSubjectId),
      bgmEpisodeId: bgmEpisodeId == null && nullToAbsent
          ? const Value.absent()
          : Value(bgmEpisodeId),
      episodeSort: episodeSort == null && nullToAbsent
          ? const Value.absent()
          : Value(episodeSort),
      episodeType: episodeType == null && nullToAbsent
          ? const Value.absent()
          : Value(episodeType),
      matchSource: Value(matchSource),
      bgmSynced: Value(bgmSynced),
      lastPlayedAt: lastPlayedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPlayedAt),
    );
  }

  factory LocalMediaFile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalMediaFile(
      id: serializer.fromJson<int>(json['id']),
      folderId: serializer.fromJson<int?>(json['folderId']),
      filePath: serializer.fromJson<String>(json['filePath']),
      fileName: serializer.fromJson<String>(json['fileName']),
      fileSize: serializer.fromJson<int>(json['fileSize']),
      fileHash16mb: serializer.fromJson<String>(json['fileHash16mb']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      lastPositionMs: serializer.fromJson<int>(json['lastPositionMs']),
      dandanAnimeId: serializer.fromJson<int?>(json['dandanAnimeId']),
      dandanEpisodeId: serializer.fromJson<int?>(json['dandanEpisodeId']),
      bgmSubjectId: serializer.fromJson<int?>(json['bgmSubjectId']),
      bgmEpisodeId: serializer.fromJson<int?>(json['bgmEpisodeId']),
      episodeSort: serializer.fromJson<double?>(json['episodeSort']),
      episodeType: serializer.fromJson<int?>(json['episodeType']),
      matchSource: serializer.fromJson<String>(json['matchSource']),
      bgmSynced: serializer.fromJson<bool>(json['bgmSynced']),
      lastPlayedAt: serializer.fromJson<DateTime?>(json['lastPlayedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'folderId': serializer.toJson<int?>(folderId),
      'filePath': serializer.toJson<String>(filePath),
      'fileName': serializer.toJson<String>(fileName),
      'fileSize': serializer.toJson<int>(fileSize),
      'fileHash16mb': serializer.toJson<String>(fileHash16mb),
      'durationMs': serializer.toJson<int>(durationMs),
      'lastPositionMs': serializer.toJson<int>(lastPositionMs),
      'dandanAnimeId': serializer.toJson<int?>(dandanAnimeId),
      'dandanEpisodeId': serializer.toJson<int?>(dandanEpisodeId),
      'bgmSubjectId': serializer.toJson<int?>(bgmSubjectId),
      'bgmEpisodeId': serializer.toJson<int?>(bgmEpisodeId),
      'episodeSort': serializer.toJson<double?>(episodeSort),
      'episodeType': serializer.toJson<int?>(episodeType),
      'matchSource': serializer.toJson<String>(matchSource),
      'bgmSynced': serializer.toJson<bool>(bgmSynced),
      'lastPlayedAt': serializer.toJson<DateTime?>(lastPlayedAt),
    };
  }

  LocalMediaFile copyWith({
    int? id,
    Value<int?> folderId = const Value.absent(),
    String? filePath,
    String? fileName,
    int? fileSize,
    String? fileHash16mb,
    int? durationMs,
    int? lastPositionMs,
    Value<int?> dandanAnimeId = const Value.absent(),
    Value<int?> dandanEpisodeId = const Value.absent(),
    Value<int?> bgmSubjectId = const Value.absent(),
    Value<int?> bgmEpisodeId = const Value.absent(),
    Value<double?> episodeSort = const Value.absent(),
    Value<int?> episodeType = const Value.absent(),
    String? matchSource,
    bool? bgmSynced,
    Value<DateTime?> lastPlayedAt = const Value.absent(),
  }) => LocalMediaFile(
    id: id ?? this.id,
    folderId: folderId.present ? folderId.value : this.folderId,
    filePath: filePath ?? this.filePath,
    fileName: fileName ?? this.fileName,
    fileSize: fileSize ?? this.fileSize,
    fileHash16mb: fileHash16mb ?? this.fileHash16mb,
    durationMs: durationMs ?? this.durationMs,
    lastPositionMs: lastPositionMs ?? this.lastPositionMs,
    dandanAnimeId: dandanAnimeId.present
        ? dandanAnimeId.value
        : this.dandanAnimeId,
    dandanEpisodeId: dandanEpisodeId.present
        ? dandanEpisodeId.value
        : this.dandanEpisodeId,
    bgmSubjectId: bgmSubjectId.present ? bgmSubjectId.value : this.bgmSubjectId,
    bgmEpisodeId: bgmEpisodeId.present ? bgmEpisodeId.value : this.bgmEpisodeId,
    episodeSort: episodeSort.present ? episodeSort.value : this.episodeSort,
    episodeType: episodeType.present ? episodeType.value : this.episodeType,
    matchSource: matchSource ?? this.matchSource,
    bgmSynced: bgmSynced ?? this.bgmSynced,
    lastPlayedAt: lastPlayedAt.present ? lastPlayedAt.value : this.lastPlayedAt,
  );
  LocalMediaFile copyWithCompanion(LocalMediaFilesCompanion data) {
    return LocalMediaFile(
      id: data.id.present ? data.id.value : this.id,
      folderId: data.folderId.present ? data.folderId.value : this.folderId,
      filePath: data.filePath.present ? data.filePath.value : this.filePath,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      fileSize: data.fileSize.present ? data.fileSize.value : this.fileSize,
      fileHash16mb: data.fileHash16mb.present
          ? data.fileHash16mb.value
          : this.fileHash16mb,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      lastPositionMs: data.lastPositionMs.present
          ? data.lastPositionMs.value
          : this.lastPositionMs,
      dandanAnimeId: data.dandanAnimeId.present
          ? data.dandanAnimeId.value
          : this.dandanAnimeId,
      dandanEpisodeId: data.dandanEpisodeId.present
          ? data.dandanEpisodeId.value
          : this.dandanEpisodeId,
      bgmSubjectId: data.bgmSubjectId.present
          ? data.bgmSubjectId.value
          : this.bgmSubjectId,
      bgmEpisodeId: data.bgmEpisodeId.present
          ? data.bgmEpisodeId.value
          : this.bgmEpisodeId,
      episodeSort: data.episodeSort.present
          ? data.episodeSort.value
          : this.episodeSort,
      episodeType: data.episodeType.present
          ? data.episodeType.value
          : this.episodeType,
      matchSource: data.matchSource.present
          ? data.matchSource.value
          : this.matchSource,
      bgmSynced: data.bgmSynced.present ? data.bgmSynced.value : this.bgmSynced,
      lastPlayedAt: data.lastPlayedAt.present
          ? data.lastPlayedAt.value
          : this.lastPlayedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalMediaFile(')
          ..write('id: $id, ')
          ..write('folderId: $folderId, ')
          ..write('filePath: $filePath, ')
          ..write('fileName: $fileName, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileHash16mb: $fileHash16mb, ')
          ..write('durationMs: $durationMs, ')
          ..write('lastPositionMs: $lastPositionMs, ')
          ..write('dandanAnimeId: $dandanAnimeId, ')
          ..write('dandanEpisodeId: $dandanEpisodeId, ')
          ..write('bgmSubjectId: $bgmSubjectId, ')
          ..write('bgmEpisodeId: $bgmEpisodeId, ')
          ..write('episodeSort: $episodeSort, ')
          ..write('episodeType: $episodeType, ')
          ..write('matchSource: $matchSource, ')
          ..write('bgmSynced: $bgmSynced, ')
          ..write('lastPlayedAt: $lastPlayedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    folderId,
    filePath,
    fileName,
    fileSize,
    fileHash16mb,
    durationMs,
    lastPositionMs,
    dandanAnimeId,
    dandanEpisodeId,
    bgmSubjectId,
    bgmEpisodeId,
    episodeSort,
    episodeType,
    matchSource,
    bgmSynced,
    lastPlayedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalMediaFile &&
          other.id == this.id &&
          other.folderId == this.folderId &&
          other.filePath == this.filePath &&
          other.fileName == this.fileName &&
          other.fileSize == this.fileSize &&
          other.fileHash16mb == this.fileHash16mb &&
          other.durationMs == this.durationMs &&
          other.lastPositionMs == this.lastPositionMs &&
          other.dandanAnimeId == this.dandanAnimeId &&
          other.dandanEpisodeId == this.dandanEpisodeId &&
          other.bgmSubjectId == this.bgmSubjectId &&
          other.bgmEpisodeId == this.bgmEpisodeId &&
          other.episodeSort == this.episodeSort &&
          other.episodeType == this.episodeType &&
          other.matchSource == this.matchSource &&
          other.bgmSynced == this.bgmSynced &&
          other.lastPlayedAt == this.lastPlayedAt);
}

class LocalMediaFilesCompanion extends UpdateCompanion<LocalMediaFile> {
  final Value<int> id;
  final Value<int?> folderId;
  final Value<String> filePath;
  final Value<String> fileName;
  final Value<int> fileSize;
  final Value<String> fileHash16mb;
  final Value<int> durationMs;
  final Value<int> lastPositionMs;
  final Value<int?> dandanAnimeId;
  final Value<int?> dandanEpisodeId;
  final Value<int?> bgmSubjectId;
  final Value<int?> bgmEpisodeId;
  final Value<double?> episodeSort;
  final Value<int?> episodeType;
  final Value<String> matchSource;
  final Value<bool> bgmSynced;
  final Value<DateTime?> lastPlayedAt;
  const LocalMediaFilesCompanion({
    this.id = const Value.absent(),
    this.folderId = const Value.absent(),
    this.filePath = const Value.absent(),
    this.fileName = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.fileHash16mb = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.lastPositionMs = const Value.absent(),
    this.dandanAnimeId = const Value.absent(),
    this.dandanEpisodeId = const Value.absent(),
    this.bgmSubjectId = const Value.absent(),
    this.bgmEpisodeId = const Value.absent(),
    this.episodeSort = const Value.absent(),
    this.episodeType = const Value.absent(),
    this.matchSource = const Value.absent(),
    this.bgmSynced = const Value.absent(),
    this.lastPlayedAt = const Value.absent(),
  });
  LocalMediaFilesCompanion.insert({
    this.id = const Value.absent(),
    this.folderId = const Value.absent(),
    required String filePath,
    required String fileName,
    required int fileSize,
    required String fileHash16mb,
    this.durationMs = const Value.absent(),
    this.lastPositionMs = const Value.absent(),
    this.dandanAnimeId = const Value.absent(),
    this.dandanEpisodeId = const Value.absent(),
    this.bgmSubjectId = const Value.absent(),
    this.bgmEpisodeId = const Value.absent(),
    this.episodeSort = const Value.absent(),
    this.episodeType = const Value.absent(),
    this.matchSource = const Value.absent(),
    this.bgmSynced = const Value.absent(),
    this.lastPlayedAt = const Value.absent(),
  }) : filePath = Value(filePath),
       fileName = Value(fileName),
       fileSize = Value(fileSize),
       fileHash16mb = Value(fileHash16mb);
  static Insertable<LocalMediaFile> custom({
    Expression<int>? id,
    Expression<int>? folderId,
    Expression<String>? filePath,
    Expression<String>? fileName,
    Expression<int>? fileSize,
    Expression<String>? fileHash16mb,
    Expression<int>? durationMs,
    Expression<int>? lastPositionMs,
    Expression<int>? dandanAnimeId,
    Expression<int>? dandanEpisodeId,
    Expression<int>? bgmSubjectId,
    Expression<int>? bgmEpisodeId,
    Expression<double>? episodeSort,
    Expression<int>? episodeType,
    Expression<String>? matchSource,
    Expression<bool>? bgmSynced,
    Expression<DateTime>? lastPlayedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (folderId != null) 'folder_id': folderId,
      if (filePath != null) 'file_path': filePath,
      if (fileName != null) 'file_name': fileName,
      if (fileSize != null) 'file_size': fileSize,
      if (fileHash16mb != null) 'file_hash16mb': fileHash16mb,
      if (durationMs != null) 'duration_ms': durationMs,
      if (lastPositionMs != null) 'last_position_ms': lastPositionMs,
      if (dandanAnimeId != null) 'dandan_anime_id': dandanAnimeId,
      if (dandanEpisodeId != null) 'dandan_episode_id': dandanEpisodeId,
      if (bgmSubjectId != null) 'bgm_subject_id': bgmSubjectId,
      if (bgmEpisodeId != null) 'bgm_episode_id': bgmEpisodeId,
      if (episodeSort != null) 'episode_sort': episodeSort,
      if (episodeType != null) 'episode_type': episodeType,
      if (matchSource != null) 'match_source': matchSource,
      if (bgmSynced != null) 'bgm_synced': bgmSynced,
      if (lastPlayedAt != null) 'last_played_at': lastPlayedAt,
    });
  }

  LocalMediaFilesCompanion copyWith({
    Value<int>? id,
    Value<int?>? folderId,
    Value<String>? filePath,
    Value<String>? fileName,
    Value<int>? fileSize,
    Value<String>? fileHash16mb,
    Value<int>? durationMs,
    Value<int>? lastPositionMs,
    Value<int?>? dandanAnimeId,
    Value<int?>? dandanEpisodeId,
    Value<int?>? bgmSubjectId,
    Value<int?>? bgmEpisodeId,
    Value<double?>? episodeSort,
    Value<int?>? episodeType,
    Value<String>? matchSource,
    Value<bool>? bgmSynced,
    Value<DateTime?>? lastPlayedAt,
  }) {
    return LocalMediaFilesCompanion(
      id: id ?? this.id,
      folderId: folderId ?? this.folderId,
      filePath: filePath ?? this.filePath,
      fileName: fileName ?? this.fileName,
      fileSize: fileSize ?? this.fileSize,
      fileHash16mb: fileHash16mb ?? this.fileHash16mb,
      durationMs: durationMs ?? this.durationMs,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      dandanAnimeId: dandanAnimeId ?? this.dandanAnimeId,
      dandanEpisodeId: dandanEpisodeId ?? this.dandanEpisodeId,
      bgmSubjectId: bgmSubjectId ?? this.bgmSubjectId,
      bgmEpisodeId: bgmEpisodeId ?? this.bgmEpisodeId,
      episodeSort: episodeSort ?? this.episodeSort,
      episodeType: episodeType ?? this.episodeType,
      matchSource: matchSource ?? this.matchSource,
      bgmSynced: bgmSynced ?? this.bgmSynced,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (folderId.present) {
      map['folder_id'] = Variable<int>(folderId.value);
    }
    if (filePath.present) {
      map['file_path'] = Variable<String>(filePath.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (fileSize.present) {
      map['file_size'] = Variable<int>(fileSize.value);
    }
    if (fileHash16mb.present) {
      map['file_hash16mb'] = Variable<String>(fileHash16mb.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (lastPositionMs.present) {
      map['last_position_ms'] = Variable<int>(lastPositionMs.value);
    }
    if (dandanAnimeId.present) {
      map['dandan_anime_id'] = Variable<int>(dandanAnimeId.value);
    }
    if (dandanEpisodeId.present) {
      map['dandan_episode_id'] = Variable<int>(dandanEpisodeId.value);
    }
    if (bgmSubjectId.present) {
      map['bgm_subject_id'] = Variable<int>(bgmSubjectId.value);
    }
    if (bgmEpisodeId.present) {
      map['bgm_episode_id'] = Variable<int>(bgmEpisodeId.value);
    }
    if (episodeSort.present) {
      map['episode_sort'] = Variable<double>(episodeSort.value);
    }
    if (episodeType.present) {
      map['episode_type'] = Variable<int>(episodeType.value);
    }
    if (matchSource.present) {
      map['match_source'] = Variable<String>(matchSource.value);
    }
    if (bgmSynced.present) {
      map['bgm_synced'] = Variable<bool>(bgmSynced.value);
    }
    if (lastPlayedAt.present) {
      map['last_played_at'] = Variable<DateTime>(lastPlayedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalMediaFilesCompanion(')
          ..write('id: $id, ')
          ..write('folderId: $folderId, ')
          ..write('filePath: $filePath, ')
          ..write('fileName: $fileName, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileHash16mb: $fileHash16mb, ')
          ..write('durationMs: $durationMs, ')
          ..write('lastPositionMs: $lastPositionMs, ')
          ..write('dandanAnimeId: $dandanAnimeId, ')
          ..write('dandanEpisodeId: $dandanEpisodeId, ')
          ..write('bgmSubjectId: $bgmSubjectId, ')
          ..write('bgmEpisodeId: $bgmEpisodeId, ')
          ..write('episodeSort: $episodeSort, ')
          ..write('episodeType: $episodeType, ')
          ..write('matchSource: $matchSource, ')
          ..write('bgmSynced: $bgmSynced, ')
          ..write('lastPlayedAt: $lastPlayedAt')
          ..write(')'))
        .toString();
  }
}

class $DanmakuCacheTable extends DanmakuCache
    with TableInfo<$DanmakuCacheTable, DanmakuCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DanmakuCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _dandanEpisodeIdMeta = const VerificationMeta(
    'dandanEpisodeId',
  );
  @override
  late final GeneratedColumn<int> dandanEpisodeId = GeneratedColumn<int>(
    'dandan_episode_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _commentsJsonMeta = const VerificationMeta(
    'commentsJson',
  );
  @override
  late final GeneratedColumn<String> commentsJson = GeneratedColumn<String>(
    'comments_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _commentCountMeta = const VerificationMeta(
    'commentCount',
  );
  @override
  late final GeneratedColumn<int> commentCount = GeneratedColumn<int>(
    'comment_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    dandanEpisodeId,
    commentsJson,
    commentCount,
    fetchedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'danmaku_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<DanmakuCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('dandan_episode_id')) {
      context.handle(
        _dandanEpisodeIdMeta,
        dandanEpisodeId.isAcceptableOrUnknown(
          data['dandan_episode_id']!,
          _dandanEpisodeIdMeta,
        ),
      );
    }
    if (data.containsKey('comments_json')) {
      context.handle(
        _commentsJsonMeta,
        commentsJson.isAcceptableOrUnknown(
          data['comments_json']!,
          _commentsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_commentsJsonMeta);
    }
    if (data.containsKey('comment_count')) {
      context.handle(
        _commentCountMeta,
        commentCount.isAcceptableOrUnknown(
          data['comment_count']!,
          _commentCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_commentCountMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {dandanEpisodeId};
  @override
  DanmakuCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DanmakuCacheData(
      dandanEpisodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}dandan_episode_id'],
      )!,
      commentsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comments_json'],
      )!,
      commentCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comment_count'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $DanmakuCacheTable createAlias(String alias) {
    return $DanmakuCacheTable(attachedDatabase, alias);
  }
}

class DanmakuCacheData extends DataClass
    implements Insertable<DanmakuCacheData> {
  final int dandanEpisodeId;
  final String commentsJson;
  final int commentCount;
  final DateTime fetchedAt;
  const DanmakuCacheData({
    required this.dandanEpisodeId,
    required this.commentsJson,
    required this.commentCount,
    required this.fetchedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['dandan_episode_id'] = Variable<int>(dandanEpisodeId);
    map['comments_json'] = Variable<String>(commentsJson);
    map['comment_count'] = Variable<int>(commentCount);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  DanmakuCacheCompanion toCompanion(bool nullToAbsent) {
    return DanmakuCacheCompanion(
      dandanEpisodeId: Value(dandanEpisodeId),
      commentsJson: Value(commentsJson),
      commentCount: Value(commentCount),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory DanmakuCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DanmakuCacheData(
      dandanEpisodeId: serializer.fromJson<int>(json['dandanEpisodeId']),
      commentsJson: serializer.fromJson<String>(json['commentsJson']),
      commentCount: serializer.fromJson<int>(json['commentCount']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'dandanEpisodeId': serializer.toJson<int>(dandanEpisodeId),
      'commentsJson': serializer.toJson<String>(commentsJson),
      'commentCount': serializer.toJson<int>(commentCount),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  DanmakuCacheData copyWith({
    int? dandanEpisodeId,
    String? commentsJson,
    int? commentCount,
    DateTime? fetchedAt,
  }) => DanmakuCacheData(
    dandanEpisodeId: dandanEpisodeId ?? this.dandanEpisodeId,
    commentsJson: commentsJson ?? this.commentsJson,
    commentCount: commentCount ?? this.commentCount,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
  DanmakuCacheData copyWithCompanion(DanmakuCacheCompanion data) {
    return DanmakuCacheData(
      dandanEpisodeId: data.dandanEpisodeId.present
          ? data.dandanEpisodeId.value
          : this.dandanEpisodeId,
      commentsJson: data.commentsJson.present
          ? data.commentsJson.value
          : this.commentsJson,
      commentCount: data.commentCount.present
          ? data.commentCount.value
          : this.commentCount,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DanmakuCacheData(')
          ..write('dandanEpisodeId: $dandanEpisodeId, ')
          ..write('commentsJson: $commentsJson, ')
          ..write('commentCount: $commentCount, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(dandanEpisodeId, commentsJson, commentCount, fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DanmakuCacheData &&
          other.dandanEpisodeId == this.dandanEpisodeId &&
          other.commentsJson == this.commentsJson &&
          other.commentCount == this.commentCount &&
          other.fetchedAt == this.fetchedAt);
}

class DanmakuCacheCompanion extends UpdateCompanion<DanmakuCacheData> {
  final Value<int> dandanEpisodeId;
  final Value<String> commentsJson;
  final Value<int> commentCount;
  final Value<DateTime> fetchedAt;
  const DanmakuCacheCompanion({
    this.dandanEpisodeId = const Value.absent(),
    this.commentsJson = const Value.absent(),
    this.commentCount = const Value.absent(),
    this.fetchedAt = const Value.absent(),
  });
  DanmakuCacheCompanion.insert({
    this.dandanEpisodeId = const Value.absent(),
    required String commentsJson,
    required int commentCount,
    this.fetchedAt = const Value.absent(),
  }) : commentsJson = Value(commentsJson),
       commentCount = Value(commentCount);
  static Insertable<DanmakuCacheData> custom({
    Expression<int>? dandanEpisodeId,
    Expression<String>? commentsJson,
    Expression<int>? commentCount,
    Expression<DateTime>? fetchedAt,
  }) {
    return RawValuesInsertable({
      if (dandanEpisodeId != null) 'dandan_episode_id': dandanEpisodeId,
      if (commentsJson != null) 'comments_json': commentsJson,
      if (commentCount != null) 'comment_count': commentCount,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
    });
  }

  DanmakuCacheCompanion copyWith({
    Value<int>? dandanEpisodeId,
    Value<String>? commentsJson,
    Value<int>? commentCount,
    Value<DateTime>? fetchedAt,
  }) {
    return DanmakuCacheCompanion(
      dandanEpisodeId: dandanEpisodeId ?? this.dandanEpisodeId,
      commentsJson: commentsJson ?? this.commentsJson,
      commentCount: commentCount ?? this.commentCount,
      fetchedAt: fetchedAt ?? this.fetchedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (dandanEpisodeId.present) {
      map['dandan_episode_id'] = Variable<int>(dandanEpisodeId.value);
    }
    if (commentsJson.present) {
      map['comments_json'] = Variable<String>(commentsJson.value);
    }
    if (commentCount.present) {
      map['comment_count'] = Variable<int>(commentCount.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DanmakuCacheCompanion(')
          ..write('dandanEpisodeId: $dandanEpisodeId, ')
          ..write('commentsJson: $commentsJson, ')
          ..write('commentCount: $commentCount, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }
}

class $SyncQueueTable extends SyncQueue
    with TableInfo<$SyncQueueTable, SyncQueueData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncQueueTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _mediaFileIdMeta = const VerificationMeta(
    'mediaFileId',
  );
  @override
  late final GeneratedColumn<int> mediaFileId = GeneratedColumn<int>(
    'media_file_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bgmSubjectIdMeta = const VerificationMeta(
    'bgmSubjectId',
  );
  @override
  late final GeneratedColumn<int> bgmSubjectId = GeneratedColumn<int>(
    'bgm_subject_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bgmEpisodeIdMeta = const VerificationMeta(
    'bgmEpisodeId',
  );
  @override
  late final GeneratedColumn<int> bgmEpisodeId = GeneratedColumn<int>(
    'bgm_episode_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetTypeMeta = const VerificationMeta(
    'targetType',
  );
  @override
  late final GeneratedColumn<int> targetType = GeneratedColumn<int>(
    'target_type',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(2),
  );
  static const VerificationMeta _retryCountMeta = const VerificationMeta(
    'retryCount',
  );
  @override
  late final GeneratedColumn<int> retryCount = GeneratedColumn<int>(
    'retry_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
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
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    mediaFileId,
    bgmSubjectId,
    bgmEpisodeId,
    targetType,
    retryCount,
    status,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_queue';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncQueueData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('media_file_id')) {
      context.handle(
        _mediaFileIdMeta,
        mediaFileId.isAcceptableOrUnknown(
          data['media_file_id']!,
          _mediaFileIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_mediaFileIdMeta);
    }
    if (data.containsKey('bgm_subject_id')) {
      context.handle(
        _bgmSubjectIdMeta,
        bgmSubjectId.isAcceptableOrUnknown(
          data['bgm_subject_id']!,
          _bgmSubjectIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bgmSubjectIdMeta);
    }
    if (data.containsKey('bgm_episode_id')) {
      context.handle(
        _bgmEpisodeIdMeta,
        bgmEpisodeId.isAcceptableOrUnknown(
          data['bgm_episode_id']!,
          _bgmEpisodeIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bgmEpisodeIdMeta);
    }
    if (data.containsKey('target_type')) {
      context.handle(
        _targetTypeMeta,
        targetType.isAcceptableOrUnknown(data['target_type']!, _targetTypeMeta),
      );
    }
    if (data.containsKey('retry_count')) {
      context.handle(
        _retryCountMeta,
        retryCount.isAcceptableOrUnknown(data['retry_count']!, _retryCountMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncQueueData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncQueueData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      mediaFileId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}media_file_id'],
      )!,
      bgmSubjectId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bgm_subject_id'],
      )!,
      bgmEpisodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bgm_episode_id'],
      )!,
      targetType: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_type'],
      )!,
      retryCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}retry_count'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SyncQueueTable createAlias(String alias) {
    return $SyncQueueTable(attachedDatabase, alias);
  }
}

class SyncQueueData extends DataClass implements Insertable<SyncQueueData> {
  final int id;
  final int mediaFileId;
  final int bgmSubjectId;
  final int bgmEpisodeId;

  /// Bangumi episode collection type (2 = watched).
  final int targetType;
  final int retryCount;

  /// 'pending' | 'failed' | 'done'
  final String status;
  final DateTime createdAt;
  const SyncQueueData({
    required this.id,
    required this.mediaFileId,
    required this.bgmSubjectId,
    required this.bgmEpisodeId,
    required this.targetType,
    required this.retryCount,
    required this.status,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['media_file_id'] = Variable<int>(mediaFileId);
    map['bgm_subject_id'] = Variable<int>(bgmSubjectId);
    map['bgm_episode_id'] = Variable<int>(bgmEpisodeId);
    map['target_type'] = Variable<int>(targetType);
    map['retry_count'] = Variable<int>(retryCount);
    map['status'] = Variable<String>(status);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  SyncQueueCompanion toCompanion(bool nullToAbsent) {
    return SyncQueueCompanion(
      id: Value(id),
      mediaFileId: Value(mediaFileId),
      bgmSubjectId: Value(bgmSubjectId),
      bgmEpisodeId: Value(bgmEpisodeId),
      targetType: Value(targetType),
      retryCount: Value(retryCount),
      status: Value(status),
      createdAt: Value(createdAt),
    );
  }

  factory SyncQueueData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncQueueData(
      id: serializer.fromJson<int>(json['id']),
      mediaFileId: serializer.fromJson<int>(json['mediaFileId']),
      bgmSubjectId: serializer.fromJson<int>(json['bgmSubjectId']),
      bgmEpisodeId: serializer.fromJson<int>(json['bgmEpisodeId']),
      targetType: serializer.fromJson<int>(json['targetType']),
      retryCount: serializer.fromJson<int>(json['retryCount']),
      status: serializer.fromJson<String>(json['status']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'mediaFileId': serializer.toJson<int>(mediaFileId),
      'bgmSubjectId': serializer.toJson<int>(bgmSubjectId),
      'bgmEpisodeId': serializer.toJson<int>(bgmEpisodeId),
      'targetType': serializer.toJson<int>(targetType),
      'retryCount': serializer.toJson<int>(retryCount),
      'status': serializer.toJson<String>(status),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SyncQueueData copyWith({
    int? id,
    int? mediaFileId,
    int? bgmSubjectId,
    int? bgmEpisodeId,
    int? targetType,
    int? retryCount,
    String? status,
    DateTime? createdAt,
  }) => SyncQueueData(
    id: id ?? this.id,
    mediaFileId: mediaFileId ?? this.mediaFileId,
    bgmSubjectId: bgmSubjectId ?? this.bgmSubjectId,
    bgmEpisodeId: bgmEpisodeId ?? this.bgmEpisodeId,
    targetType: targetType ?? this.targetType,
    retryCount: retryCount ?? this.retryCount,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
  );
  SyncQueueData copyWithCompanion(SyncQueueCompanion data) {
    return SyncQueueData(
      id: data.id.present ? data.id.value : this.id,
      mediaFileId: data.mediaFileId.present
          ? data.mediaFileId.value
          : this.mediaFileId,
      bgmSubjectId: data.bgmSubjectId.present
          ? data.bgmSubjectId.value
          : this.bgmSubjectId,
      bgmEpisodeId: data.bgmEpisodeId.present
          ? data.bgmEpisodeId.value
          : this.bgmEpisodeId,
      targetType: data.targetType.present
          ? data.targetType.value
          : this.targetType,
      retryCount: data.retryCount.present
          ? data.retryCount.value
          : this.retryCount,
      status: data.status.present ? data.status.value : this.status,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncQueueData(')
          ..write('id: $id, ')
          ..write('mediaFileId: $mediaFileId, ')
          ..write('bgmSubjectId: $bgmSubjectId, ')
          ..write('bgmEpisodeId: $bgmEpisodeId, ')
          ..write('targetType: $targetType, ')
          ..write('retryCount: $retryCount, ')
          ..write('status: $status, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    mediaFileId,
    bgmSubjectId,
    bgmEpisodeId,
    targetType,
    retryCount,
    status,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncQueueData &&
          other.id == this.id &&
          other.mediaFileId == this.mediaFileId &&
          other.bgmSubjectId == this.bgmSubjectId &&
          other.bgmEpisodeId == this.bgmEpisodeId &&
          other.targetType == this.targetType &&
          other.retryCount == this.retryCount &&
          other.status == this.status &&
          other.createdAt == this.createdAt);
}

class SyncQueueCompanion extends UpdateCompanion<SyncQueueData> {
  final Value<int> id;
  final Value<int> mediaFileId;
  final Value<int> bgmSubjectId;
  final Value<int> bgmEpisodeId;
  final Value<int> targetType;
  final Value<int> retryCount;
  final Value<String> status;
  final Value<DateTime> createdAt;
  const SyncQueueCompanion({
    this.id = const Value.absent(),
    this.mediaFileId = const Value.absent(),
    this.bgmSubjectId = const Value.absent(),
    this.bgmEpisodeId = const Value.absent(),
    this.targetType = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.status = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  SyncQueueCompanion.insert({
    this.id = const Value.absent(),
    required int mediaFileId,
    required int bgmSubjectId,
    required int bgmEpisodeId,
    this.targetType = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.status = const Value.absent(),
    this.createdAt = const Value.absent(),
  }) : mediaFileId = Value(mediaFileId),
       bgmSubjectId = Value(bgmSubjectId),
       bgmEpisodeId = Value(bgmEpisodeId);
  static Insertable<SyncQueueData> custom({
    Expression<int>? id,
    Expression<int>? mediaFileId,
    Expression<int>? bgmSubjectId,
    Expression<int>? bgmEpisodeId,
    Expression<int>? targetType,
    Expression<int>? retryCount,
    Expression<String>? status,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (mediaFileId != null) 'media_file_id': mediaFileId,
      if (bgmSubjectId != null) 'bgm_subject_id': bgmSubjectId,
      if (bgmEpisodeId != null) 'bgm_episode_id': bgmEpisodeId,
      if (targetType != null) 'target_type': targetType,
      if (retryCount != null) 'retry_count': retryCount,
      if (status != null) 'status': status,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  SyncQueueCompanion copyWith({
    Value<int>? id,
    Value<int>? mediaFileId,
    Value<int>? bgmSubjectId,
    Value<int>? bgmEpisodeId,
    Value<int>? targetType,
    Value<int>? retryCount,
    Value<String>? status,
    Value<DateTime>? createdAt,
  }) {
    return SyncQueueCompanion(
      id: id ?? this.id,
      mediaFileId: mediaFileId ?? this.mediaFileId,
      bgmSubjectId: bgmSubjectId ?? this.bgmSubjectId,
      bgmEpisodeId: bgmEpisodeId ?? this.bgmEpisodeId,
      targetType: targetType ?? this.targetType,
      retryCount: retryCount ?? this.retryCount,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (mediaFileId.present) {
      map['media_file_id'] = Variable<int>(mediaFileId.value);
    }
    if (bgmSubjectId.present) {
      map['bgm_subject_id'] = Variable<int>(bgmSubjectId.value);
    }
    if (bgmEpisodeId.present) {
      map['bgm_episode_id'] = Variable<int>(bgmEpisodeId.value);
    }
    if (targetType.present) {
      map['target_type'] = Variable<int>(targetType.value);
    }
    if (retryCount.present) {
      map['retry_count'] = Variable<int>(retryCount.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncQueueCompanion(')
          ..write('id: $id, ')
          ..write('mediaFileId: $mediaFileId, ')
          ..write('bgmSubjectId: $bgmSubjectId, ')
          ..write('bgmEpisodeId: $bgmEpisodeId, ')
          ..write('targetType: $targetType, ')
          ..write('retryCount: $retryCount, ')
          ..write('status: $status, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $LibraryFoldersTable libraryFolders = $LibraryFoldersTable(this);
  late final $FolderBindingsTable folderBindings = $FolderBindingsTable(this);
  late final $AnimeSubjectsTable animeSubjects = $AnimeSubjectsTable(this);
  late final $LocalMediaFilesTable localMediaFiles = $LocalMediaFilesTable(
    this,
  );
  late final $DanmakuCacheTable danmakuCache = $DanmakuCacheTable(this);
  late final $SyncQueueTable syncQueue = $SyncQueueTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    libraryFolders,
    folderBindings,
    animeSubjects,
    localMediaFiles,
    danmakuCache,
    syncQueue,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'library_folders',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('folder_bindings', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'library_folders',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('local_media_files', kind: UpdateKind.update)],
    ),
  ]);
}

typedef $$LibraryFoldersTableCreateCompanionBuilder =
    LibraryFoldersCompanion Function({
      Value<int> id,
      required String path,
      required String name,
      Value<DateTime?> lastScannedAt,
    });
typedef $$LibraryFoldersTableUpdateCompanionBuilder =
    LibraryFoldersCompanion Function({
      Value<int> id,
      Value<String> path,
      Value<String> name,
      Value<DateTime?> lastScannedAt,
    });

final class $$LibraryFoldersTableReferences
    extends BaseReferences<_$AppDatabase, $LibraryFoldersTable, LibraryFolder> {
  $$LibraryFoldersTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static MultiTypedResultKey<$FolderBindingsTable, List<FolderBinding>>
  _folderBindingsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.folderBindings,
    aliasName: 'library_folders__id__folder_bindings__folder_id',
  );

  $$FolderBindingsTableProcessedTableManager get folderBindingsRefs {
    final manager = $$FolderBindingsTableTableManager(
      $_db,
      $_db.folderBindings,
    ).filter((f) => f.folderId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_folderBindingsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$LocalMediaFilesTable, List<LocalMediaFile>>
  _localMediaFilesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.localMediaFiles,
    aliasName: 'library_folders__id__local_media_files__folder_id',
  );

  $$LocalMediaFilesTableProcessedTableManager get localMediaFilesRefs {
    final manager = $$LocalMediaFilesTableTableManager(
      $_db,
      $_db.localMediaFiles,
    ).filter((f) => f.folderId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _localMediaFilesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$LibraryFoldersTableFilterComposer
    extends Composer<_$AppDatabase, $LibraryFoldersTable> {
  $$LibraryFoldersTableFilterComposer({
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

  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastScannedAt => $composableBuilder(
    column: $table.lastScannedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> folderBindingsRefs(
    Expression<bool> Function($$FolderBindingsTableFilterComposer f) f,
  ) {
    final $$FolderBindingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.folderBindings,
      getReferencedColumn: (t) => t.folderId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$FolderBindingsTableFilterComposer(
            $db: $db,
            $table: $db.folderBindings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> localMediaFilesRefs(
    Expression<bool> Function($$LocalMediaFilesTableFilterComposer f) f,
  ) {
    final $$LocalMediaFilesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.localMediaFiles,
      getReferencedColumn: (t) => t.folderId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LocalMediaFilesTableFilterComposer(
            $db: $db,
            $table: $db.localMediaFiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$LibraryFoldersTableOrderingComposer
    extends Composer<_$AppDatabase, $LibraryFoldersTable> {
  $$LibraryFoldersTableOrderingComposer({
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

  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastScannedAt => $composableBuilder(
    column: $table.lastScannedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LibraryFoldersTableAnnotationComposer
    extends Composer<_$AppDatabase, $LibraryFoldersTable> {
  $$LibraryFoldersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<DateTime> get lastScannedAt => $composableBuilder(
    column: $table.lastScannedAt,
    builder: (column) => column,
  );

  Expression<T> folderBindingsRefs<T extends Object>(
    Expression<T> Function($$FolderBindingsTableAnnotationComposer a) f,
  ) {
    final $$FolderBindingsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.folderBindings,
      getReferencedColumn: (t) => t.folderId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$FolderBindingsTableAnnotationComposer(
            $db: $db,
            $table: $db.folderBindings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> localMediaFilesRefs<T extends Object>(
    Expression<T> Function($$LocalMediaFilesTableAnnotationComposer a) f,
  ) {
    final $$LocalMediaFilesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.localMediaFiles,
      getReferencedColumn: (t) => t.folderId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LocalMediaFilesTableAnnotationComposer(
            $db: $db,
            $table: $db.localMediaFiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$LibraryFoldersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LibraryFoldersTable,
          LibraryFolder,
          $$LibraryFoldersTableFilterComposer,
          $$LibraryFoldersTableOrderingComposer,
          $$LibraryFoldersTableAnnotationComposer,
          $$LibraryFoldersTableCreateCompanionBuilder,
          $$LibraryFoldersTableUpdateCompanionBuilder,
          (LibraryFolder, $$LibraryFoldersTableReferences),
          LibraryFolder,
          PrefetchHooks Function({
            bool folderBindingsRefs,
            bool localMediaFilesRefs,
          })
        > {
  $$LibraryFoldersTableTableManager(
    _$AppDatabase db,
    $LibraryFoldersTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LibraryFoldersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LibraryFoldersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LibraryFoldersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> path = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<DateTime?> lastScannedAt = const Value.absent(),
              }) => LibraryFoldersCompanion(
                id: id,
                path: path,
                name: name,
                lastScannedAt: lastScannedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String path,
                required String name,
                Value<DateTime?> lastScannedAt = const Value.absent(),
              }) => LibraryFoldersCompanion.insert(
                id: id,
                path: path,
                name: name,
                lastScannedAt: lastScannedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LibraryFoldersTable, LibraryFolder>(table),
                  $$LibraryFoldersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({folderBindingsRefs = false, localMediaFilesRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (folderBindingsRefs) db.folderBindings,
                    if (localMediaFilesRefs) db.localMediaFiles,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (folderBindingsRefs)
                        await $_getPrefetchedDataByColumns<
                          LibraryFolder,
                          $LibraryFoldersTable,
                          FolderBinding,
                          $FolderBindingsTable
                        >(
                          currentTable: table,
                          referencedTable: $$LibraryFoldersTableReferences
                              ._folderBindingsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$LibraryFoldersTableReferences(
                                db,
                                table,
                                p0,
                              ).folderBindingsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'folder_id',
                          typedResults: items,
                        ),
                      if (localMediaFilesRefs)
                        await $_getPrefetchedDataByColumns<
                          LibraryFolder,
                          $LibraryFoldersTable,
                          LocalMediaFile,
                          $LocalMediaFilesTable
                        >(
                          currentTable: table,
                          referencedTable: $$LibraryFoldersTableReferences
                              ._localMediaFilesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$LibraryFoldersTableReferences(
                                db,
                                table,
                                p0,
                              ).localMediaFilesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'folder_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$LibraryFoldersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LibraryFoldersTable,
      LibraryFolder,
      $$LibraryFoldersTableFilterComposer,
      $$LibraryFoldersTableOrderingComposer,
      $$LibraryFoldersTableAnnotationComposer,
      $$LibraryFoldersTableCreateCompanionBuilder,
      $$LibraryFoldersTableUpdateCompanionBuilder,
      (LibraryFolder, $$LibraryFoldersTableReferences),
      LibraryFolder,
      PrefetchHooks Function({
        bool folderBindingsRefs,
        bool localMediaFilesRefs,
      })
    >;
typedef $$FolderBindingsTableCreateCompanionBuilder =
    FolderBindingsCompanion Function({
      required int folderId,
      required String directory,
      required String seriesKey,
      required int subjectId,
      required int episodeOffset,
      Value<int> rowid,
    });
typedef $$FolderBindingsTableUpdateCompanionBuilder =
    FolderBindingsCompanion Function({
      Value<int> folderId,
      Value<String> directory,
      Value<String> seriesKey,
      Value<int> subjectId,
      Value<int> episodeOffset,
      Value<int> rowid,
    });

final class $$FolderBindingsTableReferences
    extends BaseReferences<_$AppDatabase, $FolderBindingsTable, FolderBinding> {
  $$FolderBindingsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $LibraryFoldersTable _folderIdTable(_$AppDatabase db) => db
      .libraryFolders
      .createAlias('folder_bindings__folder_id__library_folders__id');

  $$LibraryFoldersTableProcessedTableManager get folderId {
    final $_column = $_itemColumn<int>('folder_id')!;

    final manager = $$LibraryFoldersTableTableManager(
      $_db,
      $_db.libraryFolders,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_folderIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$FolderBindingsTableFilterComposer
    extends Composer<_$AppDatabase, $FolderBindingsTable> {
  $$FolderBindingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get directory => $composableBuilder(
    column: $table.directory,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get seriesKey => $composableBuilder(
    column: $table.seriesKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get subjectId => $composableBuilder(
    column: $table.subjectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get episodeOffset => $composableBuilder(
    column: $table.episodeOffset,
    builder: (column) => ColumnFilters(column),
  );

  $$LibraryFoldersTableFilterComposer get folderId {
    final $$LibraryFoldersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.libraryFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryFoldersTableFilterComposer(
            $db: $db,
            $table: $db.libraryFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FolderBindingsTableOrderingComposer
    extends Composer<_$AppDatabase, $FolderBindingsTable> {
  $$FolderBindingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get directory => $composableBuilder(
    column: $table.directory,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get seriesKey => $composableBuilder(
    column: $table.seriesKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get subjectId => $composableBuilder(
    column: $table.subjectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get episodeOffset => $composableBuilder(
    column: $table.episodeOffset,
    builder: (column) => ColumnOrderings(column),
  );

  $$LibraryFoldersTableOrderingComposer get folderId {
    final $$LibraryFoldersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.libraryFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryFoldersTableOrderingComposer(
            $db: $db,
            $table: $db.libraryFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FolderBindingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FolderBindingsTable> {
  $$FolderBindingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get directory =>
      $composableBuilder(column: $table.directory, builder: (column) => column);

  GeneratedColumn<String> get seriesKey =>
      $composableBuilder(column: $table.seriesKey, builder: (column) => column);

  GeneratedColumn<int> get subjectId =>
      $composableBuilder(column: $table.subjectId, builder: (column) => column);

  GeneratedColumn<int> get episodeOffset => $composableBuilder(
    column: $table.episodeOffset,
    builder: (column) => column,
  );

  $$LibraryFoldersTableAnnotationComposer get folderId {
    final $$LibraryFoldersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.libraryFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryFoldersTableAnnotationComposer(
            $db: $db,
            $table: $db.libraryFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FolderBindingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FolderBindingsTable,
          FolderBinding,
          $$FolderBindingsTableFilterComposer,
          $$FolderBindingsTableOrderingComposer,
          $$FolderBindingsTableAnnotationComposer,
          $$FolderBindingsTableCreateCompanionBuilder,
          $$FolderBindingsTableUpdateCompanionBuilder,
          (FolderBinding, $$FolderBindingsTableReferences),
          FolderBinding,
          PrefetchHooks Function({bool folderId})
        > {
  $$FolderBindingsTableTableManager(
    _$AppDatabase db,
    $FolderBindingsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FolderBindingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FolderBindingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FolderBindingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> folderId = const Value.absent(),
                Value<String> directory = const Value.absent(),
                Value<String> seriesKey = const Value.absent(),
                Value<int> subjectId = const Value.absent(),
                Value<int> episodeOffset = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FolderBindingsCompanion(
                folderId: folderId,
                directory: directory,
                seriesKey: seriesKey,
                subjectId: subjectId,
                episodeOffset: episodeOffset,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int folderId,
                required String directory,
                required String seriesKey,
                required int subjectId,
                required int episodeOffset,
                Value<int> rowid = const Value.absent(),
              }) => FolderBindingsCompanion.insert(
                folderId: folderId,
                directory: directory,
                seriesKey: seriesKey,
                subjectId: subjectId,
                episodeOffset: episodeOffset,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FolderBindingsTable, FolderBinding>(table),
                  $$FolderBindingsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({folderId = false}) {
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
                    if (folderId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.folderId,
                                referencedTable: $$FolderBindingsTableReferences
                                    ._folderIdTable(db),
                                referencedColumn:
                                    $$FolderBindingsTableReferences
                                        ._folderIdTable(db)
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

typedef $$FolderBindingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FolderBindingsTable,
      FolderBinding,
      $$FolderBindingsTableFilterComposer,
      $$FolderBindingsTableOrderingComposer,
      $$FolderBindingsTableAnnotationComposer,
      $$FolderBindingsTableCreateCompanionBuilder,
      $$FolderBindingsTableUpdateCompanionBuilder,
      (FolderBinding, $$FolderBindingsTableReferences),
      FolderBinding,
      PrefetchHooks Function({bool folderId})
    >;
typedef $$AnimeSubjectsTableCreateCompanionBuilder =
    AnimeSubjectsCompanion Function({
      Value<int> id,
      Value<int?> bgmSubjectId,
      Value<int?> dandanAnimeId,
      required String title,
      Value<String?> titleCn,
      Value<String?> coverUrl,
      Value<int?> totalEpisodes,
      Value<int?> collectionType,
      Value<DateTime> updatedAt,
    });
typedef $$AnimeSubjectsTableUpdateCompanionBuilder =
    AnimeSubjectsCompanion Function({
      Value<int> id,
      Value<int?> bgmSubjectId,
      Value<int?> dandanAnimeId,
      Value<String> title,
      Value<String?> titleCn,
      Value<String?> coverUrl,
      Value<int?> totalEpisodes,
      Value<int?> collectionType,
      Value<DateTime> updatedAt,
    });

class $$AnimeSubjectsTableFilterComposer
    extends Composer<_$AppDatabase, $AnimeSubjectsTable> {
  $$AnimeSubjectsTableFilterComposer({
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

  ColumnFilters<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dandanAnimeId => $composableBuilder(
    column: $table.dandanAnimeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleCn => $composableBuilder(
    column: $table.titleCn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalEpisodes => $composableBuilder(
    column: $table.totalEpisodes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get collectionType => $composableBuilder(
    column: $table.collectionType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AnimeSubjectsTableOrderingComposer
    extends Composer<_$AppDatabase, $AnimeSubjectsTable> {
  $$AnimeSubjectsTableOrderingComposer({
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

  ColumnOrderings<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dandanAnimeId => $composableBuilder(
    column: $table.dandanAnimeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleCn => $composableBuilder(
    column: $table.titleCn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalEpisodes => $composableBuilder(
    column: $table.totalEpisodes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get collectionType => $composableBuilder(
    column: $table.collectionType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AnimeSubjectsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AnimeSubjectsTable> {
  $$AnimeSubjectsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dandanAnimeId => $composableBuilder(
    column: $table.dandanAnimeId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get titleCn =>
      $composableBuilder(column: $table.titleCn, builder: (column) => column);

  GeneratedColumn<String> get coverUrl =>
      $composableBuilder(column: $table.coverUrl, builder: (column) => column);

  GeneratedColumn<int> get totalEpisodes => $composableBuilder(
    column: $table.totalEpisodes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get collectionType => $composableBuilder(
    column: $table.collectionType,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$AnimeSubjectsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AnimeSubjectsTable,
          AnimeSubject,
          $$AnimeSubjectsTableFilterComposer,
          $$AnimeSubjectsTableOrderingComposer,
          $$AnimeSubjectsTableAnnotationComposer,
          $$AnimeSubjectsTableCreateCompanionBuilder,
          $$AnimeSubjectsTableUpdateCompanionBuilder,
          (
            AnimeSubject,
            BaseReferences<_$AppDatabase, $AnimeSubjectsTable, AnimeSubject>,
          ),
          AnimeSubject,
          PrefetchHooks Function()
        > {
  $$AnimeSubjectsTableTableManager(_$AppDatabase db, $AnimeSubjectsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AnimeSubjectsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AnimeSubjectsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AnimeSubjectsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> bgmSubjectId = const Value.absent(),
                Value<int?> dandanAnimeId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> titleCn = const Value.absent(),
                Value<String?> coverUrl = const Value.absent(),
                Value<int?> totalEpisodes = const Value.absent(),
                Value<int?> collectionType = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => AnimeSubjectsCompanion(
                id: id,
                bgmSubjectId: bgmSubjectId,
                dandanAnimeId: dandanAnimeId,
                title: title,
                titleCn: titleCn,
                coverUrl: coverUrl,
                totalEpisodes: totalEpisodes,
                collectionType: collectionType,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> bgmSubjectId = const Value.absent(),
                Value<int?> dandanAnimeId = const Value.absent(),
                required String title,
                Value<String?> titleCn = const Value.absent(),
                Value<String?> coverUrl = const Value.absent(),
                Value<int?> totalEpisodes = const Value.absent(),
                Value<int?> collectionType = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => AnimeSubjectsCompanion.insert(
                id: id,
                bgmSubjectId: bgmSubjectId,
                dandanAnimeId: dandanAnimeId,
                title: title,
                titleCn: titleCn,
                coverUrl: coverUrl,
                totalEpisodes: totalEpisodes,
                collectionType: collectionType,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AnimeSubjectsTable, AnimeSubject>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $AnimeSubjectsTable,
                    AnimeSubject
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AnimeSubjectsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AnimeSubjectsTable,
      AnimeSubject,
      $$AnimeSubjectsTableFilterComposer,
      $$AnimeSubjectsTableOrderingComposer,
      $$AnimeSubjectsTableAnnotationComposer,
      $$AnimeSubjectsTableCreateCompanionBuilder,
      $$AnimeSubjectsTableUpdateCompanionBuilder,
      (
        AnimeSubject,
        BaseReferences<_$AppDatabase, $AnimeSubjectsTable, AnimeSubject>,
      ),
      AnimeSubject,
      PrefetchHooks Function()
    >;
typedef $$LocalMediaFilesTableCreateCompanionBuilder =
    LocalMediaFilesCompanion Function({
      Value<int> id,
      Value<int?> folderId,
      required String filePath,
      required String fileName,
      required int fileSize,
      required String fileHash16mb,
      Value<int> durationMs,
      Value<int> lastPositionMs,
      Value<int?> dandanAnimeId,
      Value<int?> dandanEpisodeId,
      Value<int?> bgmSubjectId,
      Value<int?> bgmEpisodeId,
      Value<double?> episodeSort,
      Value<int?> episodeType,
      Value<String> matchSource,
      Value<bool> bgmSynced,
      Value<DateTime?> lastPlayedAt,
    });
typedef $$LocalMediaFilesTableUpdateCompanionBuilder =
    LocalMediaFilesCompanion Function({
      Value<int> id,
      Value<int?> folderId,
      Value<String> filePath,
      Value<String> fileName,
      Value<int> fileSize,
      Value<String> fileHash16mb,
      Value<int> durationMs,
      Value<int> lastPositionMs,
      Value<int?> dandanAnimeId,
      Value<int?> dandanEpisodeId,
      Value<int?> bgmSubjectId,
      Value<int?> bgmEpisodeId,
      Value<double?> episodeSort,
      Value<int?> episodeType,
      Value<String> matchSource,
      Value<bool> bgmSynced,
      Value<DateTime?> lastPlayedAt,
    });

final class $$LocalMediaFilesTableReferences
    extends
        BaseReferences<_$AppDatabase, $LocalMediaFilesTable, LocalMediaFile> {
  $$LocalMediaFilesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $LibraryFoldersTable _folderIdTable(_$AppDatabase db) => db
      .libraryFolders
      .createAlias('local_media_files__folder_id__library_folders__id');

  $$LibraryFoldersTableProcessedTableManager? get folderId {
    final $_column = $_itemColumn<int>('folder_id');
    if ($_column == null) return null;
    final manager = $$LibraryFoldersTableTableManager(
      $_db,
      $_db.libraryFolders,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_folderIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$LocalMediaFilesTableFilterComposer
    extends Composer<_$AppDatabase, $LocalMediaFilesTable> {
  $$LocalMediaFilesTableFilterComposer({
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

  ColumnFilters<String> get filePath => $composableBuilder(
    column: $table.filePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileHash16mb => $composableBuilder(
    column: $table.fileHash16mb,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastPositionMs => $composableBuilder(
    column: $table.lastPositionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dandanAnimeId => $composableBuilder(
    column: $table.dandanAnimeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dandanEpisodeId => $composableBuilder(
    column: $table.dandanEpisodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bgmEpisodeId => $composableBuilder(
    column: $table.bgmEpisodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get episodeSort => $composableBuilder(
    column: $table.episodeSort,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get episodeType => $composableBuilder(
    column: $table.episodeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get matchSource => $composableBuilder(
    column: $table.matchSource,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get bgmSynced => $composableBuilder(
    column: $table.bgmSynced,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$LibraryFoldersTableFilterComposer get folderId {
    final $$LibraryFoldersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.libraryFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryFoldersTableFilterComposer(
            $db: $db,
            $table: $db.libraryFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$LocalMediaFilesTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalMediaFilesTable> {
  $$LocalMediaFilesTableOrderingComposer({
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

  ColumnOrderings<String> get filePath => $composableBuilder(
    column: $table.filePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileHash16mb => $composableBuilder(
    column: $table.fileHash16mb,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastPositionMs => $composableBuilder(
    column: $table.lastPositionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dandanAnimeId => $composableBuilder(
    column: $table.dandanAnimeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dandanEpisodeId => $composableBuilder(
    column: $table.dandanEpisodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bgmEpisodeId => $composableBuilder(
    column: $table.bgmEpisodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get episodeSort => $composableBuilder(
    column: $table.episodeSort,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get episodeType => $composableBuilder(
    column: $table.episodeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get matchSource => $composableBuilder(
    column: $table.matchSource,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get bgmSynced => $composableBuilder(
    column: $table.bgmSynced,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$LibraryFoldersTableOrderingComposer get folderId {
    final $$LibraryFoldersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.libraryFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryFoldersTableOrderingComposer(
            $db: $db,
            $table: $db.libraryFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$LocalMediaFilesTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalMediaFilesTable> {
  $$LocalMediaFilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get filePath =>
      $composableBuilder(column: $table.filePath, builder: (column) => column);

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => column);

  GeneratedColumn<String> get fileHash16mb => $composableBuilder(
    column: $table.fileHash16mb,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastPositionMs => $composableBuilder(
    column: $table.lastPositionMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dandanAnimeId => $composableBuilder(
    column: $table.dandanAnimeId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dandanEpisodeId => $composableBuilder(
    column: $table.dandanEpisodeId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get bgmEpisodeId => $composableBuilder(
    column: $table.bgmEpisodeId,
    builder: (column) => column,
  );

  GeneratedColumn<double> get episodeSort => $composableBuilder(
    column: $table.episodeSort,
    builder: (column) => column,
  );

  GeneratedColumn<int> get episodeType => $composableBuilder(
    column: $table.episodeType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get matchSource => $composableBuilder(
    column: $table.matchSource,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get bgmSynced =>
      $composableBuilder(column: $table.bgmSynced, builder: (column) => column);

  GeneratedColumn<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => column,
  );

  $$LibraryFoldersTableAnnotationComposer get folderId {
    final $$LibraryFoldersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.libraryFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryFoldersTableAnnotationComposer(
            $db: $db,
            $table: $db.libraryFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$LocalMediaFilesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalMediaFilesTable,
          LocalMediaFile,
          $$LocalMediaFilesTableFilterComposer,
          $$LocalMediaFilesTableOrderingComposer,
          $$LocalMediaFilesTableAnnotationComposer,
          $$LocalMediaFilesTableCreateCompanionBuilder,
          $$LocalMediaFilesTableUpdateCompanionBuilder,
          (LocalMediaFile, $$LocalMediaFilesTableReferences),
          LocalMediaFile,
          PrefetchHooks Function({bool folderId})
        > {
  $$LocalMediaFilesTableTableManager(
    _$AppDatabase db,
    $LocalMediaFilesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalMediaFilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalMediaFilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalMediaFilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> folderId = const Value.absent(),
                Value<String> filePath = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<String> fileHash16mb = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<int> lastPositionMs = const Value.absent(),
                Value<int?> dandanAnimeId = const Value.absent(),
                Value<int?> dandanEpisodeId = const Value.absent(),
                Value<int?> bgmSubjectId = const Value.absent(),
                Value<int?> bgmEpisodeId = const Value.absent(),
                Value<double?> episodeSort = const Value.absent(),
                Value<int?> episodeType = const Value.absent(),
                Value<String> matchSource = const Value.absent(),
                Value<bool> bgmSynced = const Value.absent(),
                Value<DateTime?> lastPlayedAt = const Value.absent(),
              }) => LocalMediaFilesCompanion(
                id: id,
                folderId: folderId,
                filePath: filePath,
                fileName: fileName,
                fileSize: fileSize,
                fileHash16mb: fileHash16mb,
                durationMs: durationMs,
                lastPositionMs: lastPositionMs,
                dandanAnimeId: dandanAnimeId,
                dandanEpisodeId: dandanEpisodeId,
                bgmSubjectId: bgmSubjectId,
                bgmEpisodeId: bgmEpisodeId,
                episodeSort: episodeSort,
                episodeType: episodeType,
                matchSource: matchSource,
                bgmSynced: bgmSynced,
                lastPlayedAt: lastPlayedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int?> folderId = const Value.absent(),
                required String filePath,
                required String fileName,
                required int fileSize,
                required String fileHash16mb,
                Value<int> durationMs = const Value.absent(),
                Value<int> lastPositionMs = const Value.absent(),
                Value<int?> dandanAnimeId = const Value.absent(),
                Value<int?> dandanEpisodeId = const Value.absent(),
                Value<int?> bgmSubjectId = const Value.absent(),
                Value<int?> bgmEpisodeId = const Value.absent(),
                Value<double?> episodeSort = const Value.absent(),
                Value<int?> episodeType = const Value.absent(),
                Value<String> matchSource = const Value.absent(),
                Value<bool> bgmSynced = const Value.absent(),
                Value<DateTime?> lastPlayedAt = const Value.absent(),
              }) => LocalMediaFilesCompanion.insert(
                id: id,
                folderId: folderId,
                filePath: filePath,
                fileName: fileName,
                fileSize: fileSize,
                fileHash16mb: fileHash16mb,
                durationMs: durationMs,
                lastPositionMs: lastPositionMs,
                dandanAnimeId: dandanAnimeId,
                dandanEpisodeId: dandanEpisodeId,
                bgmSubjectId: bgmSubjectId,
                bgmEpisodeId: bgmEpisodeId,
                episodeSort: episodeSort,
                episodeType: episodeType,
                matchSource: matchSource,
                bgmSynced: bgmSynced,
                lastPlayedAt: lastPlayedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalMediaFilesTable, LocalMediaFile>(table),
                  $$LocalMediaFilesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({folderId = false}) {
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
                    if (folderId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.folderId,
                                referencedTable:
                                    $$LocalMediaFilesTableReferences
                                        ._folderIdTable(db),
                                referencedColumn:
                                    $$LocalMediaFilesTableReferences
                                        ._folderIdTable(db)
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

typedef $$LocalMediaFilesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalMediaFilesTable,
      LocalMediaFile,
      $$LocalMediaFilesTableFilterComposer,
      $$LocalMediaFilesTableOrderingComposer,
      $$LocalMediaFilesTableAnnotationComposer,
      $$LocalMediaFilesTableCreateCompanionBuilder,
      $$LocalMediaFilesTableUpdateCompanionBuilder,
      (LocalMediaFile, $$LocalMediaFilesTableReferences),
      LocalMediaFile,
      PrefetchHooks Function({bool folderId})
    >;
typedef $$DanmakuCacheTableCreateCompanionBuilder =
    DanmakuCacheCompanion Function({
      Value<int> dandanEpisodeId,
      required String commentsJson,
      required int commentCount,
      Value<DateTime> fetchedAt,
    });
typedef $$DanmakuCacheTableUpdateCompanionBuilder =
    DanmakuCacheCompanion Function({
      Value<int> dandanEpisodeId,
      Value<String> commentsJson,
      Value<int> commentCount,
      Value<DateTime> fetchedAt,
    });

class $$DanmakuCacheTableFilterComposer
    extends Composer<_$AppDatabase, $DanmakuCacheTable> {
  $$DanmakuCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get dandanEpisodeId => $composableBuilder(
    column: $table.dandanEpisodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get commentsJson => $composableBuilder(
    column: $table.commentsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get commentCount => $composableBuilder(
    column: $table.commentCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DanmakuCacheTableOrderingComposer
    extends Composer<_$AppDatabase, $DanmakuCacheTable> {
  $$DanmakuCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get dandanEpisodeId => $composableBuilder(
    column: $table.dandanEpisodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get commentsJson => $composableBuilder(
    column: $table.commentsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get commentCount => $composableBuilder(
    column: $table.commentCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DanmakuCacheTableAnnotationComposer
    extends Composer<_$AppDatabase, $DanmakuCacheTable> {
  $$DanmakuCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get dandanEpisodeId => $composableBuilder(
    column: $table.dandanEpisodeId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get commentsJson => $composableBuilder(
    column: $table.commentsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get commentCount => $composableBuilder(
    column: $table.commentCount,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$DanmakuCacheTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DanmakuCacheTable,
          DanmakuCacheData,
          $$DanmakuCacheTableFilterComposer,
          $$DanmakuCacheTableOrderingComposer,
          $$DanmakuCacheTableAnnotationComposer,
          $$DanmakuCacheTableCreateCompanionBuilder,
          $$DanmakuCacheTableUpdateCompanionBuilder,
          (
            DanmakuCacheData,
            BaseReferences<_$AppDatabase, $DanmakuCacheTable, DanmakuCacheData>,
          ),
          DanmakuCacheData,
          PrefetchHooks Function()
        > {
  $$DanmakuCacheTableTableManager(_$AppDatabase db, $DanmakuCacheTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DanmakuCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DanmakuCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DanmakuCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> dandanEpisodeId = const Value.absent(),
                Value<String> commentsJson = const Value.absent(),
                Value<int> commentCount = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
              }) => DanmakuCacheCompanion(
                dandanEpisodeId: dandanEpisodeId,
                commentsJson: commentsJson,
                commentCount: commentCount,
                fetchedAt: fetchedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> dandanEpisodeId = const Value.absent(),
                required String commentsJson,
                required int commentCount,
                Value<DateTime> fetchedAt = const Value.absent(),
              }) => DanmakuCacheCompanion.insert(
                dandanEpisodeId: dandanEpisodeId,
                commentsJson: commentsJson,
                commentCount: commentCount,
                fetchedAt: fetchedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DanmakuCacheTable, DanmakuCacheData>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $DanmakuCacheTable,
                    DanmakuCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DanmakuCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DanmakuCacheTable,
      DanmakuCacheData,
      $$DanmakuCacheTableFilterComposer,
      $$DanmakuCacheTableOrderingComposer,
      $$DanmakuCacheTableAnnotationComposer,
      $$DanmakuCacheTableCreateCompanionBuilder,
      $$DanmakuCacheTableUpdateCompanionBuilder,
      (
        DanmakuCacheData,
        BaseReferences<_$AppDatabase, $DanmakuCacheTable, DanmakuCacheData>,
      ),
      DanmakuCacheData,
      PrefetchHooks Function()
    >;
typedef $$SyncQueueTableCreateCompanionBuilder =
    SyncQueueCompanion Function({
      Value<int> id,
      required int mediaFileId,
      required int bgmSubjectId,
      required int bgmEpisodeId,
      Value<int> targetType,
      Value<int> retryCount,
      Value<String> status,
      Value<DateTime> createdAt,
    });
typedef $$SyncQueueTableUpdateCompanionBuilder =
    SyncQueueCompanion Function({
      Value<int> id,
      Value<int> mediaFileId,
      Value<int> bgmSubjectId,
      Value<int> bgmEpisodeId,
      Value<int> targetType,
      Value<int> retryCount,
      Value<String> status,
      Value<DateTime> createdAt,
    });

class $$SyncQueueTableFilterComposer
    extends Composer<_$AppDatabase, $SyncQueueTable> {
  $$SyncQueueTableFilterComposer({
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

  ColumnFilters<int> get mediaFileId => $composableBuilder(
    column: $table.mediaFileId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bgmEpisodeId => $composableBuilder(
    column: $table.bgmEpisodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetType => $composableBuilder(
    column: $table.targetType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncQueueTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncQueueTable> {
  $$SyncQueueTableOrderingComposer({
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

  ColumnOrderings<int> get mediaFileId => $composableBuilder(
    column: $table.mediaFileId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bgmEpisodeId => $composableBuilder(
    column: $table.bgmEpisodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetType => $composableBuilder(
    column: $table.targetType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncQueueTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncQueueTable> {
  $$SyncQueueTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get mediaFileId => $composableBuilder(
    column: $table.mediaFileId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get bgmSubjectId => $composableBuilder(
    column: $table.bgmSubjectId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get bgmEpisodeId => $composableBuilder(
    column: $table.bgmEpisodeId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get targetType => $composableBuilder(
    column: $table.targetType,
    builder: (column) => column,
  );

  GeneratedColumn<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SyncQueueTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncQueueTable,
          SyncQueueData,
          $$SyncQueueTableFilterComposer,
          $$SyncQueueTableOrderingComposer,
          $$SyncQueueTableAnnotationComposer,
          $$SyncQueueTableCreateCompanionBuilder,
          $$SyncQueueTableUpdateCompanionBuilder,
          (
            SyncQueueData,
            BaseReferences<_$AppDatabase, $SyncQueueTable, SyncQueueData>,
          ),
          SyncQueueData,
          PrefetchHooks Function()
        > {
  $$SyncQueueTableTableManager(_$AppDatabase db, $SyncQueueTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncQueueTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncQueueTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncQueueTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> mediaFileId = const Value.absent(),
                Value<int> bgmSubjectId = const Value.absent(),
                Value<int> bgmEpisodeId = const Value.absent(),
                Value<int> targetType = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => SyncQueueCompanion(
                id: id,
                mediaFileId: mediaFileId,
                bgmSubjectId: bgmSubjectId,
                bgmEpisodeId: bgmEpisodeId,
                targetType: targetType,
                retryCount: retryCount,
                status: status,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int mediaFileId,
                required int bgmSubjectId,
                required int bgmEpisodeId,
                Value<int> targetType = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => SyncQueueCompanion.insert(
                id: id,
                mediaFileId: mediaFileId,
                bgmSubjectId: bgmSubjectId,
                bgmEpisodeId: bgmEpisodeId,
                targetType: targetType,
                retryCount: retryCount,
                status: status,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncQueueTable, SyncQueueData>(table),
                  BaseReferences<_$AppDatabase, $SyncQueueTable, SyncQueueData>(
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

typedef $$SyncQueueTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncQueueTable,
      SyncQueueData,
      $$SyncQueueTableFilterComposer,
      $$SyncQueueTableOrderingComposer,
      $$SyncQueueTableAnnotationComposer,
      $$SyncQueueTableCreateCompanionBuilder,
      $$SyncQueueTableUpdateCompanionBuilder,
      (
        SyncQueueData,
        BaseReferences<_$AppDatabase, $SyncQueueTable, SyncQueueData>,
      ),
      SyncQueueData,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$LibraryFoldersTableTableManager get libraryFolders =>
      $$LibraryFoldersTableTableManager(_db, _db.libraryFolders);
  $$FolderBindingsTableTableManager get folderBindings =>
      $$FolderBindingsTableTableManager(_db, _db.folderBindings);
  $$AnimeSubjectsTableTableManager get animeSubjects =>
      $$AnimeSubjectsTableTableManager(_db, _db.animeSubjects);
  $$LocalMediaFilesTableTableManager get localMediaFiles =>
      $$LocalMediaFilesTableTableManager(_db, _db.localMediaFiles);
  $$DanmakuCacheTableTableManager get danmakuCache =>
      $$DanmakuCacheTableTableManager(_db, _db.danmakuCache);
  $$SyncQueueTableTableManager get syncQueue =>
      $$SyncQueueTableTableManager(_db, _db.syncQueue);
}
