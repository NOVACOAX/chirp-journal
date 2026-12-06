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
  });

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
      timestamp:
          json['timestamp'] != null ? DateTime.parse(json['timestamp']) : null,
      lastBackup: json['lastBackup'] != null
          ? DateTime.parse(json['lastBackup'])
          : null,
      favorite: json['favorite'] ?? false,
      localChanges: json['localChanges'],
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
  }

  /// The `JournalModel.fromDocumentSnapshot` method is a constructor in Dart that takes a Firestore
  /// `DocumentSnapshot` object as a parameter and initializes a `JournalModel` object using the data
  /// retrieved from that snapshot.
  JournalModel.fromDocumentSnapshot({required DocumentSnapshot doc}) {
    id = doc.id;
    json = doc.get('json');
    images = List<String>.from(
        doc.data().toString().contains('images') ? doc.get('images') : []);
    videos = List<String>.from(
        doc.data().toString().contains('videos') ? doc.get('videos') : []);
    audio = List<String>.from(
        doc.data().toString().contains('audio') ? doc.get('audio') : []);
    labels = List<String>.from(
        doc.data().toString().contains('labels') ? doc.get('labels') : []);
    latitude =
        doc.data().toString().contains('latitude') ? doc.get('latitude') : null;
    longitude = doc.data().toString().contains('longitude')
        ? doc.get('longitude')
        : null;
    address =
        doc.data().toString().contains('address') ? doc.get('address') : null;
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
  }
}
