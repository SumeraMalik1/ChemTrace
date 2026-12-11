import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha1;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import 'secrets.dart';

/// One row of any table. Synced rows always carry
/// id, updated_at (ms since epoch), deleted (0/1) and dirty (0/1).
typedef Rec = Map<String, Object?>;

/// Columns of every synced table, apart from the four sync columns.
/// Columns ending in `_json` hold JSON text.
const Map<String, List<String>> kSchema = {
  'users': ['email', 'name', 'degree', 'role', 'state', 'device', 'joined_at'],
  'samples': ['owner_id', 'compound', 'codes_json', 'doc_id', 'notes', 'created_at'],
  'tests': ['sample_id', 'tech', 'codes_json', 'attachment_json', 'stage', 'lab', 'sent_at', 'results_at', 'files_json', 'replaced_json'],
  'catalog': ['name', 'active', 'sort'],
  'labs': ['name', 'place', 'contact'],
  'docs': [
    'owner_id',
    'title',
    'kind',
    'journal',
    'sub_journal',
    'status',
    'rev',
    'plag',
    'asked_at',
    'versions_json',
    'sample_ids_json',
    'excluded_json',
    'history_json',
    'review_note',
    'review_file_json',
    'plag_file_json',
    'created_at',
  ],
  'statuses': ['text', 'at'],
  'status_requests': ['scholar_id', 'from_id', 'from_role', 'item', 'question', 'at', 'answered', 'reply', 'replied_at'],
  'notifications': ['user_id', 'icon', 'title', 'body', 'go', 'ref', 'at', 'read', 'role'],
  'lab_settings': ['value'],
  'devices': ['name', 'platform', 'user_email', 'last_sync', 'app_version'],
  'logs': ['at', 'level', 'device', 'message'],
};

const _intCols = {
  'joined_at',
  'created_at',
  'stage',
  'sent_at',
  'results_at',
  'active',
  'sort',
  'rev',
  'plag',
  'asked_at',
  'at',
  'answered',
  'replied_at',
  'read',
  'last_sync',
};

/// The id of a person's record, made from their Google email. Two
/// computers that add the same person before syncing make the same record,
/// not two.
String userIdFor(String email) => 'u-${sha1.convert(utf8.encode(email.trim().toLowerCase())).toString().substring(0, 24)}';

/// Columns that say whose a row is. Sync uses them to send a row to the
/// right student's folder, so deleted rows keep them.
const Map<String, List<String>> kRouteCols = {
  'users': ['role'],
  'samples': ['owner_id'],
  'docs': ['owner_id'],
  'tests': ['sample_id'],
  'status_requests': ['scholar_id'],
  'notifications': ['user_id'],
};

List<String> get kSyncedTables => kSchema.keys.toList();

class AppDb {
  AppDb._(this.db);
  final Database db;
  static const uuid = Uuid();

  /// Called after every local or merged change.
  void Function()? onChange;

  /// Opens this device's database. It is encrypted with the device secret
  /// (SQLite3MultipleCiphers). A database from an older ChemTrace that is
  /// not encrypted yet is encrypted in place the first time.
  static Future<AppDb> open({String? path, String? key}) async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    var file = path;
    if (file == null) {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      file = p.join(dir.path, 'chemtrace.db');
    }
    final secret = key ?? await DeviceSecrets.dbKey();
    if (_isPlain(file)) {
      final plain = await factory.openDatabase(file, options: OpenDatabaseOptions(singleInstance: false));
      await plain.rawQuery("PRAGMA rekey = '$secret'");
      await plain.close();
    }
    Future<Database> openKeyed() => factory.openDatabase(
      file!,
      options: OpenDatabaseOptions(
        version: 2,
        singleInstance: false,
        onConfigure: (d) async => d.rawQuery("PRAGMA key = '$secret'"),
        onCreate: _create,
        onUpgrade: _addMissingColumns,
      ),
    );
    Database? db;
    try {
      db = await openKeyed();
      await db.rawQuery('SELECT count(*) FROM sqlite_master');
    } on DatabaseException {
      await db?.close();
      // The secret is gone (for example, Windows was reinstalled). The data
      // can't be read, so start again: it all comes back from the lab Drive.
      final old = File(file);
      if (await old.exists()) await old.rename('$file.unreadable-${now()}');
      db = await openKeyed();
    }
    return AppDb._(db);
  }

  static bool _isPlain(String file) {
    final f = File(file);
    if (!f.existsSync() || f.lengthSync() < 16) return false;
    final head = f.openSync()..setPositionSync(0);
    try {
      return String.fromCharCodes(head.readSync(15)) == 'SQLite format 3';
    } finally {
      head.closeSync();
    }
  }

  static Future<void> _create(Database db, int version) async {
    for (final e in kSchema.entries) {
      await _createTable(db, e.key, e.value);
    }
    // Device-only data: never synced.
    await db.execute('CREATE TABLE local(key TEXT PRIMARY KEY, value TEXT)');
    await db.execute('CREATE TABLE seen_changes(file_id TEXT PRIMARY KEY, at INTEGER)');
  }

  static Future<void> _createTable(Database db, String name, List<String> columns) async {
    final cols = columns.map((c) => '$c ${_intCols.contains(c) ? 'INTEGER' : 'TEXT'}').join(', ');
    await db.execute(
      'CREATE TABLE IF NOT EXISTS $name(id TEXT PRIMARY KEY, $cols, '
      'updated_at INTEGER NOT NULL, deleted INTEGER NOT NULL DEFAULT 0, dirty INTEGER NOT NULL DEFAULT 0)',
    );
  }

  /// Newer versions add columns: 2 added notifications.role.
  static Future<void> _addMissingColumns(Database db, int from, int to) async {
    for (final e in kSchema.entries) {
      final have = (await db.rawQuery('PRAGMA table_info(${e.key})')).map((r) => r['name']).toSet();
      if (have.isEmpty) {
        await _createTable(db, e.key, e.value);
        continue;
      }
      for (final c in e.value.where((c) => !have.contains(c))) {
        await db.execute('ALTER TABLE ${e.key} ADD COLUMN $c ${_intCols.contains(c) ? 'INTEGER' : 'TEXT'}');
      }
    }
  }

  static String newId() => uuid.v4();
  static int now() => DateTime.now().millisecondsSinceEpoch;

  // ---------- reading ----------

  Future<List<Rec>> all(String table) async => (await db.query(table, where: 'deleted = 0')).map((r) => Map<String, Object?>.of(r)).toList();

  Future<Rec?> byId(String table, String id) async {
    final r = await db.query(table, where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  // ---------- writing (marks the row for the next push) ----------

  Future<String> save(String table, Rec row) async {
    final cols = kSchema[table]!.toSet();
    final id = (row['id'] as String?) ?? newId();
    final existing = await byId(table, id);
    final data = <String, Object?>{...?existing};
    row.forEach((k, v) {
      if (cols.contains(k)) data[k] = v is List || v is Map ? jsonEncode(v) : v;
    });
    data['id'] = id;
    data['updated_at'] = _stamp(existing);
    data['deleted'] = row['deleted'] ?? existing?['deleted'] ?? 0;
    data['dirty'] = 1;
    await db.insert(table, data, conflictAlgorithm: ConflictAlgorithm.replace);
    onChange?.call();
    return id;
  }

  Future<void> remove(String table, String id) async {
    final existing = await byId(table, id);
    if (existing == null) return;
    await db.update(table, {'deleted': 1, 'updated_at': _stamp(existing), 'dirty': 1}, where: 'id = ?', whereArgs: [id]);
    onChange?.call();
  }

  /// Deletes a row for good: every value is cleared and only a deleted
  /// marker stays, so other devices learn about it at their next sync. The
  /// marker keeps only who the row belonged to (an id), so it still reaches
  /// that student's own folder.
  Future<void> wipe(String table, String id) async {
    final existing = await byId(table, id);
    if (existing == null) return;
    await db.update(
      table,
      {for (final c in kSchema[table]!) if (!(kRouteCols[table]?.contains(c) ?? false)) c: null, 'deleted': 1, 'updated_at': _stamp(existing), 'dirty': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
    onChange?.call();
  }

  /// A new timestamp that is always later than the row's current one,
  /// so a local edit wins even if this computer's clock is behind.
  int _stamp(Rec? existing) {
    final t = now();
    final old = (existing?['updated_at'] as int?) ?? 0;
    return t > old ? t : old + 1;
  }

  // ---------- device-only settings ----------

  Future<String?> local(String key) async {
    final r = await db.query('local', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> setLocal(String key, String? value) async {
    if (value == null) {
      await db.delete('local', where: 'key = ?', whereArgs: [key]);
    } else {
      await db.insert('local', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  // ---------- sync support ----------

  /// Rows changed on this device since the last push.
  Future<Map<String, List<Rec>>> dirtyRows() async {
    final out = <String, List<Rec>>{};
    for (final t in kSyncedTables) {
      final rows = await db.query(t, where: 'dirty = 1');
      if (rows.isNotEmpty) out[t] = rows.map((r) => Map<String, Object?>.from(r)..remove('dirty')).toList();
    }
    return out;
  }

  /// After a push: clear the flag on rows that did not change again meanwhile.
  Future<void> markPushed(Map<String, List<Rec>> pushed) async {
    await db.transaction((txn) async {
      for (final e in pushed.entries) {
        for (final r in e.value) {
          await txn.update(e.key, {'dirty': 0}, where: 'id = ? AND updated_at = ?', whereArgs: [r['id'], r['updated_at']]);
        }
      }
    });
  }

  /// Every row of every synced table, deleted ones included.
  Future<Map<String, List<Rec>>> snapshot() async {
    final out = <String, List<Rec>>{};
    for (final t in kSyncedTables) {
      out[t] = (await db.query(t)).map((r) => Map<String, Object?>.from(r)..remove('dirty')).toList();
    }
    return out;
  }

  /// Merges rows from another device: per row, the newest updated_at wins.
  /// Returns how many local rows changed.
  Future<int> merge(Map<String, dynamic> remote) async {
    var changed = 0;
    await db.transaction((txn) async {
      for (final t in kSyncedTables) {
        final rows = (remote[t] as List?) ?? const [];
        final cols = {...kSchema[t]!, 'id', 'updated_at', 'deleted'};
        for (final raw in rows) {
          final r = Map<String, Object?>.from(raw as Map)..removeWhere((k, _) => !cols.contains(k));
          final id = r['id'];
          if (id == null) continue;
          final local = await txn.query(t, columns: ['updated_at'], where: 'id = ?', whereArgs: [id]);
          final remoteTs = (r['updated_at'] as num?)?.toInt() ?? 0;
          if (local.isEmpty || ((local.first['updated_at'] as int?) ?? 0) < remoteTs) {
            r['dirty'] = 0;
            // A deleted row arrives with its values cleared; clear them here too.
            if ((r['deleted'] as num?)?.toInt() == 1) {
              for (final c in kSchema[t]!) {
                r.putIfAbsent(c, () => null);
              }
            }
            await txn.insert(t, r, conflictAlgorithm: ConflictAlgorithm.replace);
            changed++;
          }
        }
      }
    });
    if (changed > 0) onChange?.call();
    return changed;
  }

  /// Replaces the lab's data with a backup. Every restored row gets a fresh
  /// timestamp so it wins on every device; rows missing from the backup are
  /// deleted. Device list and logs are left as they are.
  Future<void> restore(Map<String, dynamic> backup) async {
    var t = now();
    await db.transaction((txn) async {
      for (final table in kSyncedTables) {
        if (table == 'devices' || table == 'logs') continue;
        final rows = ((backup[table] as List?) ?? const []).map((e) => Map<String, Object?>.from(e as Map)).toList();
        final keep = rows.map((r) => r['id']).toSet();
        final cols = {...kSchema[table]!, 'id', 'deleted'};
        for (final r in rows) {
          r.removeWhere((k, _) => !cols.contains(k));
          r['updated_at'] = ++t;
          r['dirty'] = 1;
          await txn.insert(table, r, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        final existing = await txn.query(table, columns: ['id'], where: 'deleted = 0');
        for (final e in existing) {
          if (!keep.contains(e['id'])) {
            await txn.update(table, {'deleted': 1, 'updated_at': ++t, 'dirty': 1}, where: 'id = ?', whereArgs: [e['id']]);
          }
        }
      }
    });
    onChange?.call();
  }

  /// Forgets all lab data on this device (for example, when a student signs
  /// out of a shared computer). Device settings stay.
  Future<void> clearLabData() async {
    await db.transaction((txn) async {
      for (final t in kSyncedTables) {
        await txn.delete(t);
      }
      await txn.delete('seen_changes');
    });
    onChange?.call();
  }

  Future<bool> seenChange(String fileId) async => (await db.query('seen_changes', where: 'file_id = ?', whereArgs: [fileId])).isNotEmpty;

  Future<void> markChangeSeen(String fileId) => db.insert('seen_changes', {'file_id': fileId, 'at': now()}, conflictAlgorithm: ConflictAlgorithm.replace);
}

// ---------- helpers for reading rows ----------

extension RecX on Rec {
  String s(String k) => (this[k] as String?) ?? '';
  int i(String k) => (this[k] as num?)?.toInt() ?? 0;
  bool b(String k) => i(k) != 0;
  String get id => this['id'] as String;

  List<dynamic> list(String k) {
    final v = this[k];
    if (v is List) return v;
    if (v is String && v.isNotEmpty) {
      try {
        final d = jsonDecode(v);
        if (d is List) return d;
      } catch (_) {}
    }
    return const [];
  }

  Map<String, dynamic> map(String k) {
    final v = this[k];
    if (v is Map) return Map<String, dynamic>.from(v);
    if (v is String && v.isNotEmpty) {
      try {
        final d = jsonDecode(v);
        if (d is Map) return Map<String, dynamic>.from(d);
      } catch (_) {}
    }
    return {};
  }

  Map<String, dynamic>? fileRef(String k) {
    final m = map(k);
    return m.isEmpty ? null : m;
  }
}
