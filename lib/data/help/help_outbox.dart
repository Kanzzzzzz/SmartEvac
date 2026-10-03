import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import 'help_request.dart';

/// Where help requests are kept on the phone. An interface so the provider can
/// be tested without SQLite; [SqliteHelpOutbox] is the real one.
abstract class HelpOutboxStore {
  /// Every request, oldest first.
  Future<List<HelpRequestRecord>> all();

  /// Inserts the request, or replaces the one with the same id.
  Future<void> save(HelpRequestRecord request);

  /// Removes the request with this id, if there is one.
  Future<void> delete(String requestId);

  /// Stores [record] in place of the request that was saved as [oldId], in one
  /// step. When the server merges a request into one the phone already holds,
  /// [record] carries the server's id and a row with that id is replaced too,
  /// so the phone never ends up with two rows for one server request.
  Future<void> replace(String oldId, HelpRequestRecord record);
}

/// [HelpOutboxStore] over the `Help_Outbox` table.
class SqliteHelpOutbox implements HelpOutboxStore {
  SqliteHelpOutbox({DatabaseHelper? helper})
      : _helper = helper ?? DatabaseHelper();

  final DatabaseHelper _helper;

  @override
  Future<List<HelpRequestRecord>> all() async {
    final db = await _helper.database;
    final rows = await db.query(DatabaseHelper.tableHelpOutbox,
        orderBy: 'created_at ASC, request_id ASC');
    return [for (final r in rows) HelpRequestRecord.fromMap(r)];
  }

  @override
  Future<void> save(HelpRequestRecord request) async {
    final db = await _helper.database;
    await db.insert(DatabaseHelper.tableHelpOutbox, request.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> delete(String requestId) async {
    final db = await _helper.database;
    await db.delete(DatabaseHelper.tableHelpOutbox,
        where: 'request_id = ?', whereArgs: [requestId]);
  }

  @override
  Future<void> replace(String oldId, HelpRequestRecord record) async {
    final db = await _helper.database;
    await db.transaction((txn) async {
      await txn.delete(DatabaseHelper.tableHelpOutbox,
          where: 'request_id IN (?, ?)', whereArgs: [oldId, record.requestId]);
      await txn.insert(DatabaseHelper.tableHelpOutbox, record.toMap());
    });
  }
}

/// What the phone remembers about itself for help requests, in
/// SharedPreferences: a random id made once, and whether the resident has seen
/// the privacy notice. No account, no name, no phone number.
class HelpIdentity {
  HelpIdentity({Random? random, Future<SharedPreferences>? prefs})
      : _random = random ?? Random.secure(),
        _prefs = prefs;

  static const String deviceIdKey = 'help_device_id';
  static const String privacyKey = 'help_privacy_acknowledged';

  final Random _random;
  final Future<SharedPreferences>? _prefs;

  Future<SharedPreferences> get _store => _prefs ?? SharedPreferences.getInstance();

  /// The device's random id. Created on the first call and kept, so every
  /// request from this phone carries the same one (which is what lets the
  /// server keep one open request per device).
  Future<String> deviceId() async {
    final prefs = await _store;
    final saved = prefs.getString(deviceIdKey);
    if (saved != null && isUuid(saved)) return saved;
    final fresh = newUuid(_random);
    await prefs.setString(deviceIdKey, fresh);
    return fresh;
  }

  Future<bool> privacyAcknowledged() async =>
      (await _store).getBool(privacyKey) ?? false;

  Future<void> acknowledgePrivacy() async =>
      (await _store).setBool(privacyKey, true);
}

final RegExp _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

bool isUuid(String value) => _uuidPattern.hasMatch(value);

/// A random version 4 UUID, the format the server's `uuid` columns take.
String newUuid([Random? random]) {
  final r = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10
  String hex(int from, int to) => [
        for (var i = from; i < to; i++) bytes[i].toRadixString(16).padLeft(2, '0')
      ].join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}
