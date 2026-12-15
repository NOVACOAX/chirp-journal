import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive/hive.dart';

part 'journal_model.g.dart';

/// The `JournalModel` class represents a model for journal entries with various fields such as `id`,
/// `json`, `images`, `videos`, `audio`, `labels`, `location coordinates`, `address`, `timestamps`, `backup status`, and
/// `favorite flag`.
@HiveType(typeId: 0)
class JournalModel extends HiveObject {
  @HiveField(0)
  String? id;
  @HiveField(1)
  String? json;
  @HiveField(2)
  List<String>? images = [];
  @HiveField(3)
  List<String>? videos = [];
  @HiveField(4)
  List<String>? audio = [];
  @HiveField(5)
  List<String>? labels = [];
  @HiveField(6)
  double? latitude;
  @HiveField(7)
  double? longitude;
  @HiveField(8)
  String? address;
  @HiveField(9)
  DateTime? timestamp;
  @HiveField(10)
  DateTime? lastBackup;
  @HiveField(11, defaultValue: false)
  bool favorite = false;
  @HiveField(12)
  bool? localChanges;

  // * Fields 13-19 were added together in Phase 1. Records written before
  // * then have none of them, so each one needs a default.

  /// Last time the entry was changed on this device. Sync resolves conflicts
  /// with it (last writer wins). Records from before field 13 fall back to
  /// [timestamp], or the epoch when that is missing too.
  @HiveField(13)
  DateTime updatedAt = _epoch;

  /// Set when the entry is deleted. The record stays as a tombstone so a
  /// restore or sync can't bring the entry back. See [markDeleted].
  @HiveField(14)
  DateTime? deletedAt;

  @HiveField(15)
  int? mood;

  @HiveField(16, defaultValue: false)
  bool pinned = false;

  @HiveField(17)
  String? backgroundId;

  @HiveField(18)
  String? promptId;

  /// 0 = visible. 1 = waiting to go into the vault (hidden, never synced).
  /// 2 = in the vault: a stub while locked (see [sealed]), an opened entry
  /// in `VaultEntries` while unlocked.
  @HiveField(19, defaultValue: 0)
  int privacyLevel = 0;

  /// Ids of the feelings picked for this entry, such as `calm`. Ids this
  /// build doesn't know are kept, so a newer version's feelings survive a
  /// round trip. Never null.
  @HiveField(20, defaultValue: <String>[])
  List<String> feelings = [];

  /// What kind of entry this is: null for a normal entry, `'rant'` or
  /// `'tea'`. Values this build doesn't know are kept and treated as normal.
  @HiveField(21)
  String? kind;

  /// People named in a tea entry. Never null.
  @HiveField(22, defaultValue: <String>[])
  List<String> people = [];

  /// On a vault stub: `"<vaultId>:<base64>"`, the whole entry sealed with
  /// the vault key. Null on every other entry, opened vault entries too.
  @HiveField(23)
  String? sealed;

  /// On a vault stub: the days its tea "Add update" headings were written,
  /// as `yyyymmdd`, so the streak reads the same locked and unlocked.
  /// Empty on every other entry. Never null.
  @HiveField(24, defaultValue: <int>[])
  List<int> updateDays = [];

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(
    0,
    isUtc: true,
  );

  /// How long a tombstone is kept before it is purged.
  static const Duration tombstoneLifetime = Duration(days: 60);

  bool get isDeleted => deletedAt != null;

  bool get isRant => kind == 'rant';

  bool get isTea => kind == 'tea';

  /// The summary of a talk with Nib.
  bool get isNib => kind == 'nib';

  /// One day's clip for One second a day: `videos` holds the clip, `date`
  /// is the day. Kept out of every journal view (see `clipEntriesList`).
  bool get isClip => kind == 'clip';

  /// Waiting for the vault or in it.
  bool get isPrivate => privacyLevel > 0;

  /// A sealed placeholder for a vault entry: only its dates are readable.
  bool get isVaultStub => privacyLevel >= 2 && sealed != null;

  /// Hidden until the vault next unlocks and seals it. Never synced.
  bool get waitingForVault => privacyLevel == 1;

  /// In the vault, sealed or opened.
  bool get inVault => privacyLevel >= 2;

  /// Kept out of every view: waiting entries and sealed stubs. Opened
  /// vault entries are not hidden.
  bool get hiddenByVault => waitingForVault || isVaultStub;

  JournalModel({
    this.id,
    this.json,
    this.images = const [],
    this.videos = const [],
    this.audio = const [],
    this.labels = const [],
    this.latitude,
    this.longitude,
    this.address,
    this.timestamp,
    this.lastBackup,
    this.favorite = false,
    this.localChanges,
    DateTime? updatedAt,
    this.deletedAt,
    this.mood,
    this.pinned = false,
    this.backgroundId,
    this.promptId,
    this.privacyLevel = 0,
    List<String> feelings = const [],
    this.kind,
    List<String> people = const [],
    this.sealed,
    List<int> updateDays = const [],
  }) {
    this.updatedAt = updatedAt ?? timestamp ?? _epoch;
    this.feelings = List<String>.of(feelings);
    this.people = List<String>.of(people);
    this.updateDays = List<int>.of(updateDays);
  }

  /// Turns this entry into a tombstone: keeps the id and dates, drops the
  /// content so nothing the user deleted stays on disk or in backups.
  /// The caller deletes the media files.
  void markDeleted(DateTime now) {
    deletedAt = now;
    updatedAt = now;
    json = null;
    images = [];
    videos = [];
    audio = [];
    labels = [];
    latitude = null;
    longitude = null;
    address = null;
    favorite = false;
    pinned = false;
    mood = null;
    feelings = [];
    kind = null;
    people = [];
    backgroundId = null;
    promptId = null;
    sealed = null;
    updateDays = [];
  }

  /// The `toMap` function in Dart returns a map containing various properties of an object.
  ///
  /// Returns:
  ///   A Map<String, dynamic> is being returned. The keys in the map are `id`, `json`, `images`,
  /// `videos`, `audio`, `labels`, `latitude`, `longitude`, `address`, `timestamp`, `lastBackup`,
  /// `favorite`, and `localChanges`, with their corresponding values from the variables in the method.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'json': json,
      'images': images,
      'videos': videos,
      'audio': audio,
      'labels': labels,
      'latitude': latitude,
      'longitude': longitude,
      'address': address,
      'timestamp': timestamp,
      'lastBackup': lastBackup,
      'favorite': favorite,
      'localChanges': localChanges,
      'updatedAt': updatedAt,
      'deletedAt': deletedAt,
      'mood': mood,
      'pinned': pinned,
      'backgroundId': backgroundId,
      'promptId': promptId,
      'privacyLevel': privacyLevel,
      'feelings': feelings,
      'kind': kind,
      'people': people,
      'sealed': sealed,
      'updateDays': updateDays,
    };
  }

  // * Convert a JournalModel instance to JSON
  /// The function `toJson()` converts object properties to a map with string keys and dynamic values.
  ///
  /// Returns:
  ///   A Map<String, dynamic> is being returned. It contains key-value pairs for various properties
  /// such as `id`, `json`, `images`, `videos`, `audio`, `labels`, `latitude`, `longitude`, `address`,
  /// `timestamp`, `lastBackup`, `favorite`, and `localChanges`. The values for `timestamp` and
  /// `lastBackup` are converted to ISO 8601
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'json': json,
      'images': images,
      'videos': videos,
      'audio': audio,
      'labels': labels,
      'latitude': latitude,
      'longitude': longitude,
      'address': address,
      'timestamp': timestamp?.toIso8601String(),
      'lastBackup': lastBackup?.toIso8601String(),
      'favorite': favorite,
      'localChanges': localChanges,
      'updatedAt': updatedAt.toIso8601String(),
      'deletedAt': deletedAt?.toIso8601String(),
      'mood': mood,
      'pinned': pinned,
      'backgroundId': backgroundId,
      'promptId': promptId,
      'privacyLevel': privacyLevel,
      'feelings': feelings,
      'kind': kind,
      'people': people,
      'sealed': sealed,
      'updateDays': updateDays,
    };
  }

  // * Create a JournalModel instance from JSON
  /// This factory method parses a JSON map into a JournalModel object in Dart, handling various data
  /// types and default values.
  ///
  /// Args:
  ///   json (Map<String, dynamic>): The `fromJson` factory method you provided is used to create a
  /// `JournalModel` object from a JSON map. Here's a breakdown of the parameters being used in the
  /// method:
  ///
  /// Returns:
  ///   A `JournalModel` object is being returned with the properties initialized using the values from
  /// the provided `json` map.
  factory JournalModel.fromJson(Map<String, dynamic> json) {
    return JournalModel(
      id: json['id'],
      json: json['json'],
      images: List<String>.from(json['images'] ?? []),
      videos: List<String>.from(json['videos'] ?? []),
      audio: List<String>.from(json['audio'] ?? []),
      labels: List<String>.from(json['labels'] ?? []),
      latitude: json['latitude'],
      longitude: json['longitude'],
      address: json['address'],
      timestamp: json['timestamp'] != null
          ? DateTime.parse(json['timestamp'])
          : null,
      lastBackup: json['lastBackup'] != null
          ? DateTime.parse(json['lastBackup'])
          : null,
      favorite: json['favorite'] ?? false,
      localChanges: json['localChanges'],
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'])
          : null,
      deletedAt: json['deletedAt'] != null
          ? DateTime.parse(json['deletedAt'])
          : null,
      mood: json['mood'],
      pinned: json['pinned'] ?? false,
      backgroundId: json['backgroundId'],
      promptId: json['promptId'],
      privacyLevel: json['privacyLevel'] ?? 0,
      feelings: List<String>.from(json['feelings'] ?? []),
      kind: json['kind'],
      people: List<String>.from(json['people'] ?? []),
      sealed: json['sealed'],
      updateDays: List<int>.from(json['updateDays'] ?? []),
    );
  }

  /// The `JournalModel.fromMap` method is a constructor in Dart that initializes a `JournalModel`
  /// object using values from a `Map<String, dynamic>`.
  JournalModel.fromMap(Map<String, dynamic> map) {
    id = map['id'];
    json = map['json'];
    images = List<String>.from(map['images'] ?? []);
    videos = List<String>.from(map['videos'] ?? []);
    audio = List<String>.from(map['audio'] ?? []);
    labels = List<String>.from(map['labels'] ?? []);
    latitude = map['latitude'];
    longitude = map['longitude'];
    address = map['address'];
    timestamp = map['timestamp'];
    lastBackup = map['lastBackup'];
    favorite = map['favorite'] ?? false;
    localChanges = map['localChanges'];
    updatedAt = map['updatedAt'] ?? timestamp ?? _epoch;
    deletedAt = map['deletedAt'];
    mood = map['mood'];
    pinned = map['pinned'] ?? false;
    backgroundId = map['backgroundId'];
    promptId = map['promptId'];
    privacyLevel = map['privacyLevel'] ?? 0;
    feelings = List<String>.from(map['feelings'] ?? []);
    kind = map['kind'];
    people = List<String>.from(map['people'] ?? []);
    sealed = map['sealed'];
    updateDays = List<int>.from(map['updateDays'] ?? []);
  }

  /// The `JournalModel.fromDocumentSnapshot` method is a constructor in Dart that takes a Firestore
  /// `DocumentSnapshot` object as a parameter and initializes a `JournalModel` object using the data
  /// retrieved from that snapshot.
  JournalModel.fromDocumentSnapshot({required DocumentSnapshot doc}) {
    id = doc.id;
    json = doc.get('json');
    images = List<String>.from(
      doc.data().toString().contains('images') ? doc.get('images') : [],
    );
    videos = List<String>.from(
      doc.data().toString().contains('videos') ? doc.get('videos') : [],
    );
    audio = List<String>.from(
      doc.data().toString().contains('audio') ? doc.get('audio') : [],
    );
    labels = List<String>.from(
      doc.data().toString().contains('labels') ? doc.get('labels') : [],
    );
    feelings = List<String>.from(
      doc.data().toString().contains('feelings') ? doc.get('feelings') : [],
    );
    latitude = doc.data().toString().contains('latitude')
        ? doc.get('latitude')
        : null;
    longitude = doc.data().toString().contains('longitude')
        ? doc.get('longitude')
        : null;
    address = doc.data().toString().contains('address')
        ? doc.get('address')
        : null;
    timestamp = doc.get('timestamp') as DateTime?;
    lastBackup = doc.data().toString().contains('lastBackup')
        ? doc.get('lastBackup') as DateTime?
        : null;
    favorite = doc.data().toString().contains('favorite')
        ? doc.get('favorite')
        : false;
    localChanges = doc.data().toString().contains('localChanges')
        ? doc.get('localChanges')
        : false;
    updatedAt = timestamp ?? _epoch;
  }
}

/// Entries that haven't been deleted.
List<JournalModel> liveEntries(Iterable<JournalModel> entries) =>
    entries.where((entry) => !entry.isDeleted).toList();

/// Ids of tombstones older than [JournalModel.tombstoneLifetime] at [now].
List<String> expiredTombstoneIds(Iterable<JournalModel> entries, DateTime now) {
  final cutoff = now.subtract(JournalModel.tombstoneLifetime);
  return [
    for (final entry in entries)
      if (entry.id != null &&
          entry.deletedAt != null &&
          entry.deletedAt!.isBefore(cutoff))
        entry.id!,
  ];
}
