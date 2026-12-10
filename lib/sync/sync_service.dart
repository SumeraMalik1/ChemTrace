import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart';
import 'package:intl/intl.dart';

import '../core/config.dart';
import '../core/db.dart';
import '../core/google.dart';
import 'drive_store.dart';

class SyncReport {
  SyncReport(this.pulled, this.pushed);
  final int pulled;
  final int pushed;
}

/// Keeps this device's copy of the lab data in step with the lab Drive folder.
///
/// Each push uploads one small "change file" with the rows edited here.
/// Each pull downloads change files from other devices and merges them
/// (newest edit of a row wins). Once a day the first device to sync saves a
/// full backup to Backups/ and old change files are cleaned up.
class SyncService {
  SyncService(this.db);
  final AppDb db;

  LabConnection? lab;
  String deviceId = '';
  bool busy = false;
  Future<SyncReport>? _running;

  Future<void> init() async {
    deviceId = (await db.local('device_id')) ?? '';
    if (deviceId.isEmpty) {
      deviceId = AppDb.newId().substring(0, 8);
      await db.setLocal('device_id', deviceId);
    }
    final raw = await db.local('lab_connection');
    if (raw != null) lab = LabConnection.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  bool get connected => lab != null;

  Future<void> setLab(LabConnection? c) async {
    lab = c;
    await db.setLocal('lab_connection', c == null ? null : jsonEncode(c.toJson()));
    if (c == null) {
      await db.setLocal('last_pull', null);
    }
  }

  Future<T> withStore<T>(Future<T> Function(DriveStore store, drive.DriveApi api) fn, {LabConnection? using}) async {
    final c = using ?? lab;
    if (c == null) throw StateError('This computer is not connected to the lab yet.');
    final client = GoogleAuth.storageClient(c, (creds) {
      if (identical(c, lab)) {
        lab = c.copyWith(credentials: credentialsJson(creds));
        db.setLocal('lab_connection', jsonEncode(lab!.toJson()));
      }
    });
    try {
      final api = drive.DriveApi(client);
      return await fn(DriveStore(api, c.folderId), api);
    } on AccessDeniedException {
      throw StateError('The lab Google account no longer allows ChemTrace. IT Support must connect it again.');
    } finally {
      client.close();
    }
  }

  Future<SyncReport> sync() {
    return _running ??= _sync().whenComplete(() => _running = null);
  }

  Future<SyncReport> _sync() async {
    busy = true;
    try {
      return await withStore((store, api) async {
        // 1. Has the lab moved to another folder?
        final meta = await store.readJson('lab.json');
        final moved = meta?['moved_to'] as String?;
        if (moved != null && moved.isNotEmpty && moved != lab!.folderId) {
          await setLab(lab!.copyWith(folderId: moved, folderName: (meta?['moved_to_name'] as String?) ?? lab!.folderName));
          await db.setLocal('last_pull', null);
          return SyncReport(0, 0);
        }

        // 2. Pull.
        var pulled = 0;
        final lastPullRaw = await db.local('last_pull');
        DateTime? since = lastPullRaw == null ? null : DateTime.parse(lastPullRaw);
        if (since == null || DateTime.now().difference(since).inDays > 30) {
          // New device, or away for a long time: start from the newest backup.
          final backups = await store.listBackups();
          if (backups.isNotEmpty) {
            final b = backups.first;
            final data = jsonDecode(utf8.decode(await store.download(b.id!))) as Map<String, dynamic>;
            pulled += await db.merge((data['tables'] as Map).cast<String, dynamic>());
            since = b.createdTime?.subtract(const Duration(hours: 1));
          }
        }
        final files = await store.changesSince(since?.subtract(const Duration(minutes: 10)));
        DateTime? newest = since;
        for (final f in files) {
          final created = f.createdTime;
          if (created != null && (newest == null || created.isAfter(newest))) newest = created;
          if (await db.seenChange(f.id!)) continue;
          if (!(f.name ?? '').endsWith('-$deviceId.json')) {
            final data = jsonDecode(utf8.decode(await store.download(f.id!))) as Map<String, dynamic>;
            pulled += await db.merge((data['tables'] as Map).cast<String, dynamic>());
          }
          await db.markChangeSeen(f.id!);
        }
        if (newest != null) await db.setLocal('last_pull', newest.toUtc().toIso8601String());

        // 3. Say this device is alive (at most every 6 hours), then push.
        await _touchDevice();
        final dirty = await db.dirtyRows();
        var pushed = 0;
        if (dirty.isNotEmpty) {
          await store.pushChanges(deviceId, {'format': 1, 'device': deviceId, 'written_at': DateTime.now().toUtc().toIso8601String(), 'tables': dirty});
          await db.markPushed(dirty);
          pushed = dirty.values.fold(0, (a, l) => a + l.length);
        }

        // 4. Daily backup.
        await _dailyBackup(store);
        await db.setLocal('last_sync', DateTime.now().toIso8601String());
        return SyncReport(pulled, pushed);
      });
    } catch (e) {
      await log('error', 'Sync failed: $e');
      rethrow;
    } finally {
      busy = false;
    }
  }

  Future<void> _touchDevice() async {
    final row = await db.byId('devices', deviceId);
    final last = row == null ? 0 : (row['last_sync'] as int? ?? 0);
    if (AppDb.now() - last < const Duration(hours: 6).inMilliseconds) return;
    await db.save('devices', {
      'id': deviceId,
      'name': Platform.localHostname,
      'platform': Platform.operatingSystem,
      'user_email': await db.local('user_email') ?? '',
      'last_sync': AppDb.now(),
      'app_version': BuildConfig.appVersion,
    });
  }

  Future<void> _dailyBackup(DriveStore store) async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    if (await db.local('backup_checked') == today) return;
    final setting = await db.byId('lab_settings', 'daily_backup');
    if (setting != null && setting['value'] == '0') return;
    final backups = await store.listBackups();
    if (!backups.any((b) => b.name == DriveStore.backupName(DateTime.now()))) {
      await store.writeBackup(await backupPayload());
      await store.deleteChangesBefore(DateTime.now().subtract(const Duration(days: 40)));
    }
    await db.setLocal('backup_checked', today);
  }

  Future<Map<String, dynamic>> backupPayload() async => {
    'format': 1,
    'written_at': DateTime.now().toUtc().toIso8601String(),
    'device': deviceId,
    'tables': await db.snapshot(),
  };

  Future<void> log(String level, String message) async {
    try {
      await db.save('logs', {'at': AppDb.now(), 'level': level, 'device': deviceId, 'message': message});
    } catch (_) {}
  }
}
