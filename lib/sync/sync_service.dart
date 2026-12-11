import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../core/config.dart';
import '../core/db.dart';
import '../core/google.dart';
import '../core/google_android.dart';
import '../core/models.dart';
import 'drive_store.dart';
import 'routing.dart';

/// A student's folder is no longer there (moved, or access was taken away).
class SpaceGone implements Exception {
  const SpaceGone();
}

class SyncReport {
  SyncReport(this.pulled, this.pushed);
  final int pulled;
  final int pushed;
}

/// A student's own lab folder, found through the student's Google account.
class StudentSpace {
  StudentSpace({required this.folderId, required this.publicId, required this.rootId, required this.userId});
  final String folderId;
  final String publicId;
  final String rootId;
  final String userId;

  Map<String, String> toJson() => {'folderId': folderId, 'publicId': publicId, 'rootId': rootId, 'userId': userId};
  factory StudentSpace.fromJson(Map<String, dynamic> j) =>
      StudentSpace(folderId: j['folderId'] as String, publicId: j['publicId'] as String, rootId: j['rootId'] as String, userId: j['userId'] as String);
}

/// Keeps this device's copy of the lab data in step with the lab Drive.
///
/// Staff computers hold the lab key and see everything. Each push uploads one
/// small "change file" to the lab folder, and copies of the rows that concern
/// a student to that student's own folder (and tests, labs and staff names to
/// the public folder). Staff computers also read what students' computers
/// wrote in their folders, keeping only rows a student may change.
///
/// A student's computer has no lab key. It signs in with the student's own
/// Google account and only reads the public folder and the student's own
/// folder. Google enforces this: nothing else is shared with the student.
class SyncService {
  SyncService(this.db);
  final AppDb db;

  /// The lab key (staff computers only).
  LabConnection? lab;

  /// The signed-in person's own Google sign-in: {'kind': 'oauth',
  /// 'credentials': {...}} or {'kind': 'android'}.
  Map<String, dynamic>? personal;

  /// A student's folder (student computers only).
  StudentSpace? space;

  /// Staff computers: user id → {'folder', 'changes', 'email'} for every
  /// student folder, plus 'public' and 'key'.
  Map<String, Map<String, String>> spaces = {};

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
    final pr = await db.local('personal_auth');
    if (pr != null) personal = jsonDecode(pr) as Map<String, dynamic>;
    final sp = await db.local('student_space');
    if (sp != null) space = StudentSpace.fromJson(jsonDecode(sp) as Map<String, dynamic>);
    final ss = await db.local('spaces');
    if (ss != null) {
      spaces = {for (final e in (jsonDecode(ss) as Map).entries) e.key as String: Map<String, String>.from(e.value as Map)};
    }
  }

  bool get connected => lab != null || space != null;
  bool get isStaffDevice => lab != null;
  bool get hasPersonal => personal != null;

  /// The lab key from older versions can only open files ChemTrace made, so
  /// it can't read what students upload. IT signing in again fixes it.
  bool get labKeyNeedsUpgrade => lab != null && !GoogleAuth.hasDriveScope(lab!.credentials);

  Future<void> setLab(LabConnection? c) async {
    lab = c;
    await db.setLocal('lab_connection', c == null ? null : jsonEncode(c.toJson()));
    if (c == null) {
      await db.setLocal('last_pull', null);
      await db.setLocal('last_pull_students', null);
      spaces = {};
      await db.setLocal('spaces', null);
    }
  }

  Future<void> setPersonal(Map<String, dynamic>? p) async {
    personal = p;
    await db.setLocal('personal_auth', p == null ? null : jsonEncode(p));
  }

  Future<void> setSpace(StudentSpace? s) async {
    space = s;
    await db.setLocal('student_space', s == null ? null : jsonEncode(s.toJson()));
  }

  /// Emails of people deleted on this computer, whose Drive access goes at
  /// the next sharing check.
  Future<void> revokeLater(String email) async {
    if (email.isEmpty) return;
    final list = ((jsonDecode(await db.local('revoke_emails') ?? '[]') as List).cast<String>())..add(email.toLowerCase());
    await db.setLocal('revoke_emails', jsonEncode(list));
    await sharingChanged();
  }

  Future<void> _saveSpaces() => db.setLocal('spaces', jsonEncode(spaces));

  /// Staff: check sharing at the next sync (someone was added, changed or removed).
  Future<void> sharingChanged() => db.setLocal('sharing_checked', null);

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
      throw StateError('The lab Google account no longer allows ChemTrace. IT Support must sign in again.');
    } finally {
      client.close();
    }
  }

  /// Runs [fn] with the signed-in person's own Google Drive.
  Future<T> withPersonal<T>(Future<T> Function(drive.DriveApi api) fn) async {
    final p = personal;
    if (p == null) throw StateError('Sign in to ChemTrace again.');
    http.Client client;
    if (p['kind'] == 'android') {
      client = await AndroidGoogleSignIn.driveClient();
    } else {
      final id = GoogleAuth.clientId(lab: lab);
      if (id == null) throw StateError('ChemTrace was built without the lab Google client.');
      final creds = Map<String, dynamic>.from(p['credentials'] as Map);
      client = GoogleAuth.clientFor(id, creds, (c) {
        if (identical(p, personal)) {
          personal = {...p, 'credentials': credentialsJson(c)};
          db.setLocal('personal_auth', jsonEncode(personal));
        }
      });
    }
    try {
      return await fn(drive.DriveApi(client));
    } on AccessDeniedException {
      throw StateError('Google ended your sign-in. Sign in to ChemTrace again.');
    } finally {
      client.close();
    }
  }

  Future<SyncReport> sync() {
    return _running ??= (lab != null ? _syncStaff() : _syncStudent()).whenComplete(() => _running = null);
  }

  // ---------- staff computers ----------

  Future<SyncReport> _syncStaff() async {
    busy = true;
    try {
      return await withStore((store, api) async {
        // 1. Has the lab moved to another folder?
        final meta = await store.readJson('lab.json');
        final moved = meta?['moved_to'] as String?;
        if (moved != null && moved.isNotEmpty && moved != lab!.folderId) {
          await setLab(lab!.copyWith(folderId: moved, folderName: (meta?['moved_to_name'] as String?) ?? lab!.folderName));
          await db.setLocal('last_pull', null);
          await db.setLocal('last_pull_students', null);
          spaces = {};
          await _saveSpaces();
          await sharingChanged();
          return SyncReport(0, 0);
        }

        // 2. Pull what other staff computers wrote.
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
        final from = since?.subtract(const Duration(minutes: 10));
        final files = await store.changesSince(from);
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

        // 3. People who asked to join with the lab code, then sharing: who
        // may open which folder.
        await _joinRequests(store, api);
        await _ensureSharing(store, api);

        // 4. What students' computers wrote in their own folders. Only files
        // inside a student's own changes folder count, and only for that
        // student.
        if (!labKeyNeedsUpgrade) {
          final rawS = await db.local('last_pull_students');
          final sinceS = rawS == null ? from : DateTime.parse(rawS).subtract(const Duration(minutes: 10));
          DateTime? newestS = rawS == null ? null : DateTime.parse(rawS);
          var discovered = false;
          final touched = <String>{};
          for (final f in await store.studentChangesSince(sinceS)) {
            if (await db.seenChange(f.id!)) continue;
            var uid = _ownerOfChanges(f.parents);
            if (uid == null && !discovered) {
              discovered = true;
              await _discoverSpaces(store, api);
              uid = _ownerOfChanges(f.parents);
            }
            if (uid != null) {
              touched.add(uid);
              final data = jsonDecode(utf8.decode(await store.download(f.id!))) as Map<String, dynamic>;
              final rows = await rowsFromStudent(uid, (data['tables'] as Map).cast<String, dynamic>(), db.byId);
              pulled += await db.merge(rows);
            }
            await db.markChangeSeen(f.id!);
            final created = f.createdTime;
            if (created != null && (newestS == null || created.isAfter(newestS))) newestS = created;
          }
          if (newestS != null) await db.setLocal('last_pull_students', newestS.toUtc().toIso8601String());
          // New uploads come with new rows: take those files over now.
          await _claimFiles(store, api, touched);
        }

        // 5. Say this device is alive (at most every 6 hours), then push.
        await _touchDevice();
        final dirty = await db.dirtyRows();
        var pushed = 0;
        if (dirty.isNotEmpty) {
          final payload = {'format': 1, 'device': deviceId, 'written_at': DateTime.now().toUtc().toIso8601String()};
          await store.pushChanges(deviceId, {...payload, 'tables': dirty});
          // Another staff computer may have made a student's folder today.
          final students = (await db.all('users')).where((u) => u.s('role') == Role.student).map((u) => u.id);
          if (students.any((id) => !spaces.containsKey(id))) await _discoverSpaces(store, api);
          final routes = await Routes.load(db, _studentIds);
          for (final e in routes.split(dirty).entries) {
            final folder = spaces[e.key]?['folder'];
            if (folder == null) continue;
            await DriveStore(api, folder).pushChanges(deviceId, {...payload, 'tables': e.value}, tags: {DriveStore.kTag: 'routed', 'lab': store.rootId});
          }
          await db.markPushed(dirty);
          pushed = dirty.values.fold(0, (a, l) => a + l.length);
        }

        // 6. Daily backup, and fresh snapshots for every student folder.
        await _daily(store, api);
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

  /// Join requests: a person who isn't in ChemTrace yet types the lab code,
  /// and their computer shares a small request file with the lab storage
  /// account. A right code puts them on IT's "Waiting for a role" list.
  /// Google says who owns the file, so nobody can ask in someone else's name.
  Future<void> _joinRequests(DriveStore store, drive.DriveApi api) async {
    if (labKeyNeedsUpgrade) return;
    final code = ((await db.byId('lab_settings', 'lab_code'))?['value'] as String?) ?? '';
    final r = await api.files.list(
      q: "sharedWithMe and appProperties has { key='${DriveStore.kTag}' and value='joinreq' } and trashed = false",
      $fields: 'files(id, owners(emailAddress, displayName), modifiedTime)',
      pageSize: 100,
    );
    for (final f in r.files ?? const <drive.File>[]) {
      final seenKey = 'jr:${f.id}:${f.modifiedTime?.millisecondsSinceEpoch ?? 0}';
      if (await db.seenChange(seenKey)) continue;
      await db.markChangeSeen(seenKey);
      final owner = f.owners?.firstOrNull;
      final email = (owner?.emailAddress ?? '').toLowerCase();
      if (email.isEmpty) continue;
      Map<String, dynamic> req;
      try {
        req = jsonDecode(utf8.decode(await store.download(f.id!))) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }
      if (code.isEmpty || !LabCode.same((req['code'] as String?) ?? '', code)) {
        await log('warning', 'Join request from $email with a wrong lab code');
        continue;
      }
      final users = await db.all('users');
      if (users.any((u) => u.s('email').toLowerCase() == email)) continue;
      // Someone IT deleted: a request they sent before that stays ignored.
      // A new request, sent after, still counts.
      final gone = await db.byId('users', userIdFor(email));
      final sent = f.modifiedTime?.millisecondsSinceEpoch ?? 0;
      if (gone != null && gone['deleted'] == 1 && ((gone['updated_at'] as int?) ?? 0) >= sent) {
        await log('info', 'Ignored an old join request from someone who was deleted');
        continue;
      }
      final name = ((req['name'] as String?) ?? '').trim();
      await db.save('users', {
        'id': userIdFor(email),
        'email': email,
        'name': name.isEmpty ? (owner?.displayName ?? email) : name,
        'role': Role.pending,
        'state': 'active',
        'device': (req['device'] as String?) ?? '',
        'joined_at': AppDb.now(),
      });
      final itEmail = ((await db.byId('lab_settings', 'it_email'))?['value'] as String?)?.toLowerCase();
      for (final u in users.where((u) => u.s('role') == Role.it || u.s('email').toLowerCase() == itEmail)) {
        await db.save('notifications', {
          'user_id': u.id,
          'role': u.s('role'),
          'icon': 'users',
          'title': 'New sign-in waiting for a role',
          'body': '${name.isEmpty ? email : name} · $email used the lab code. Open the IT console to give a role.',
          'go': 'home',
          'ref': '',
          'at': AppDb.now(),
          'read': 0,
        });
      }
      await log('info', 'Join request from $email accepted; waiting for a role');
    }
  }

  /// Sends a join request from this computer (signed in as [email]).
  Future<void> requestToJoin(String email, String name, String code) async {
    if (BuildConfig.labEmail.isEmpty) {
      throw StateError('This copy of ChemTrace can’t send join requests. Ask your supervisor or IT Support to add $email instead.');
    }
    await withPersonal((api) async {
      final body = utf8.encode(jsonEncode({'email': email, 'name': name, 'code': code.trim(), 'device': deviceName, 'at': DateTime.now().toUtc().toIso8601String()}));
      final mine = await api.files.list(
        q: "'me' in owners and appProperties has { key='${DriveStore.kTag}' and value='joinreq' } and trashed = false",
        $fields: 'files(id)',
        pageSize: 1,
      );
      final media = drive.Media(Stream.value(body), body.length, contentType: 'application/json');
      String id;
      if (mine.files?.isNotEmpty ?? false) {
        id = mine.files!.first.id!;
        await api.files.update(drive.File(), id, uploadMedia: media);
      } else {
        id = (await api.files.create(
          drive.File()
            ..name = 'ChemTrace join request.json'
            ..appProperties = {DriveStore.kTag: 'joinreq'},
          uploadMedia: media,
          $fields: 'id',
        )).id!;
      }
      try {
        await api.permissions.create(
          drive.Permission()
            ..type = 'user'
            ..role = 'reader'
            ..emailAddress = BuildConfig.labEmail,
          id,
          sendNotificationEmail: false,
        );
      } on drive.DetailedApiRequestError catch (e) {
        // Already shared is fine.
        if (e.status != 400 && e.status != 409) rethrow;
      }
    });
  }

  String? _ownerOfChanges(List<String>? parents) {
    for (final e in spaces.entries) {
      if (e.key == kPublic || e.key == 'key') continue;
      if (parents?.contains(e.value['changes']) ?? false) return e.key;
    }
    return null;
  }

  /// Another staff computer may have made student folders today.
  Future<void> _discoverSpaces(DriveStore store, drive.DriveApi api) async {
    for (final f in await DriveStore.findTagged(api, {DriveStore.kTag: 'space', 'lab': store.rootId})) {
      final uid = f.appProperties?['uid'];
      if (uid == null || spaces.containsKey(uid)) continue;
      final changes = await DriveStore(api, f.id!).folder('changes');
      spaces[uid] = {'folder': f.id!, 'changes': changes, 'email': f.appProperties?['email'] ?? ''};
    }
    await _saveSpaces();
  }

  Set<String> get _studentIds => {for (final k in spaces.keys) if (k != kPublic && k != 'key') k};

  /// Makes sure every student has their own folder shared only with them,
  /// everyone in the lab can read the public folder, and staff can read the
  /// lab key. Removes access from people who left or changed role.
  Future<void> _ensureSharing(DriveStore store, drive.DriveApi api) async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    if (await db.local('sharing_checked') == today) return;
    final owner = lab!.accountEmail.toLowerCase();
    final all = (await db.db.query('users')).map((r) => Map<String, Object?>.from(r)).toList();
    final active = all.where((u) => u['deleted'] == 0 && u.s('state') != 'disabled' && u.s('email').isNotEmpty).toList();
    final students = active.where((u) => u.s('role') == Role.student).toList();
    final staff = active.where((u) => kStaffRoles.contains(u.s('role'))).toList();
    final members = [...students, ...staff];
    final known = {
      for (final u in all)
        if (u.s('email').isNotEmpty) u.s('email').toLowerCase(),
      // Deleted people keep no email; their folder or this computer
      // remembers it.
      for (final e in spaces.entries)
        if (all.any((u) => u.id == e.key && u['deleted'] == 1)) e.value['email'] ?? '',
      ...(jsonDecode(await db.local('revoke_emails') ?? '[]') as List).cast<String>(),
    };

    Future<void> setReaders(String fileId, Iterable<String> emails, String role) async {
      final want = {for (final e in emails) e.toLowerCase()}..remove(owner);
      final have = await store.sharedWith(fileId);
      for (final e in want) {
        final cur = have[e];
        if (cur != null && (cur.$2 == role || cur.$2 == 'owner')) continue;
        try {
          if (cur != null) await store.unshare(fileId, cur.$1);
          await store.share(fileId, e, role: role);
        } catch (err) {
          await log('error', 'Could not share a lab folder with $e: $err');
        }
      }
      for (final e in have.entries) {
        if (want.contains(e.key) || e.key == owner || e.value.$2 == 'owner') continue;
        // Only take access from people this computer knows about, so a
        // computer that is behind never locks someone out.
        if (!known.contains(e.key)) continue;
        try {
          await store.unshare(fileId, e.value.$1);
        } catch (_) {}
      }
    }

    final root = store.rootId;
    // The public folder: tests, labs and staff names.
    final pub = await store.taggedFolder('people/public', {DriveStore.kTag: 'public', 'lab': root});
    final pubChanges = await store.folder('people/public/changes');
    final newPublic = spaces[kPublic]?['folder'] != pub;
    spaces[kPublic] = {'folder': pub, 'changes': pubChanges};
    await setReaders(pub, members.map((u) => u.s('email')), 'reader');

    // The lab key, for staff computers.
    final keyFolder = await store.taggedFolder('staff', {DriveStore.kTag: 'staffkeys', 'lab': root});
    if (!labKeyNeedsUpgrade) {
      final key = {...lab!.toJson(), 'written_at': DateTime.now().toUtc().toIso8601String()};
      await store.writeJson('lab-key.json', key, parent: keyFolder);
      final r = await api.files.list(q: "name = 'lab-key.json' and '$keyFolder' in parents and trashed = false", $fields: 'files(id, appProperties)', pageSize: 1);
      final f = r.files?.firstOrNull;
      if (f != null) {
        if (f.appProperties?[DriveStore.kTag] != 'labkey') {
          await api.files.update(drive.File()..appProperties = {DriveStore.kTag: 'labkey', 'lab': root}, f.id!);
        }
        spaces['key'] = {'folder': keyFolder, 'file': f.id!};
        await setReaders(f.id!, staff.map((u) => u.s('email')), 'reader');
      }
    }

    // One folder per student.
    final fresh = <String>[];
    for (final u in students) {
      final uid = u.id;
      final email = u.s('email').toLowerCase();
      final folder = await store.taggedFolder('people/$uid', {DriveStore.kTag: 'space', 'lab': root, 'uid': uid, 'email': email});
      final changes = await store.folder('people/$uid/changes');
      if (spaces[uid]?['folder'] != folder) {
        fresh.add(uid);
        for (final k in kBlobKinds) {
          await store.folder('people/$uid/files/$k');
        }
      }
      spaces[uid] = {'folder': folder, 'changes': changes, 'email': email};
      await setReaders(folder, [email], 'writer');
    }
    // Students who left or became staff lose their folder's sharing; the
    // folders of people who were deleted go. A folder whose person this
    // computer doesn't know (yet) is left alone.
    for (final uid in _studentIds.toList()) {
      if (students.any((u) => u.id == uid)) continue;
      final row = all.where((u) => u.id == uid).firstOrNull;
      if (row == null) continue;
      final folder = spaces[uid]!['folder']!;
      try {
        if (row['deleted'] == 1) {
          await api.files.delete(folder);
        } else {
          await setReaders(folder, const [], 'writer');
        }
      } catch (_) {}
      spaces.remove(uid);
    }
    await _saveSpaces();

    // New folders get everything the student already has.
    if (fresh.isNotEmpty || newPublic) await writeSnapshots(store, api, only: {...fresh, if (newPublic) kPublic});
    await db.setLocal('revoke_emails', null);
    await db.setLocal('sharing_checked', today);
  }

  /// Writes snapshot.json into the public folder and student folders, so a
  /// new computer can start from it. New student folders also get copies of
  /// the student's files that are only in the lab folder.
  Future<void> writeSnapshots(DriveStore store, drive.DriveApi api, {Set<String>? only}) async {
    final routes = await Routes.load(db, _studentIds);
    final buckets = routes.split(await db.snapshot());
    for (final target in only ?? spaces.keys.where((k) => k != 'key').toSet()) {
      final folder = spaces[target]?['folder'];
      if (folder == null) continue;
      final rows = buckets[target] ?? {};
      final space = DriveStore(api, folder);
      await space.writeJson('snapshot.json', {'format': 1, 'written_at': DateTime.now().toUtc().toIso8601String(), 'tables': rows});
      if (only != null && target != kPublic) {
        // Their files move into the new folder (one copy, not two).
        for (final key in blobKeysIn(rows)) {
          try {
            if (await space.blobId(key) != null) continue;
            final from = await store.blobId(key) ?? (await store.findBlobCopies(key)).where((f) => f.ownedByMe == true).firstOrNull?.id;
            if (from != null) await space.moveBlobIn(from, key);
          } catch (e) {
            await log('error', 'Could not move $key to a student folder: $e');
          }
        }
      }
    }
  }

  Future<void> _daily(DriveStore store, drive.DriveApi api) async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    if (await db.local('backup_checked') == today) return;
    final setting = await db.byId('lab_settings', 'daily_backup');
    if (setting == null || setting['value'] != '0') {
      final backups = await store.listBackups();
      if (!backups.any((b) => b.name == DriveStore.backupName(DateTime.now()))) {
        await store.writeBackup(await backupPayload());
        await store.deleteChangesBefore(DateTime.now().subtract(const Duration(days: 40)));
      }
    }
    await writeSnapshots(store, api);
    await _claimFiles(store, api, _studentIds);
    for (final s in spaces.entries) {
      if (s.key == 'key') continue;
      try {
        await DriveStore(api, s.value['folder']!).deleteChangesBefore(DateTime.now().subtract(const Duration(days: 40)));
      } catch (_) {}
    }
    await db.setLocal('backup_checked', today);
  }

  // ---------- student computers ----------

  Future<SyncReport> _syncStudent() async {
    final sp = space;
    if (sp == null) throw StateError('This computer is not connected to the lab yet.');
    busy = true;
    try {
      return await withPersonal((api) async {
        final mine = DriveStore(api, sp.folderId);
        final pub = DriveStore(api, sp.publicId);
        var pulled = 0;
        final lastPullRaw = await db.local('last_pull');
        DateTime? since = lastPullRaw == null ? null : DateTime.parse(lastPullRaw);
        if (since == null || DateTime.now().difference(since).inDays > 30) {
          DateTime? oldest;
          for (final s in [pub, mine]) {
            final snap = await s.readJsonWithTime('snapshot.json');
            if (snap == null) continue;
            pulled += await db.merge((snap.$1['tables'] as Map).cast<String, dynamic>());
            final t = snap.$2;
            if (t != null && (oldest == null || t.isBefore(oldest))) oldest = t;
          }
          since = oldest?.subtract(const Duration(hours: 1));
        }
        final from = since?.subtract(const Duration(minutes: 10));
        DateTime? newest = since;
        for (final s in [pub, mine]) {
          for (final f in await s.changesSince(from)) {
            final created = f.createdTime;
            if (created != null && (newest == null || created.isAfter(newest))) newest = created;
            if (await db.seenChange(f.id!)) continue;
            if (!(f.name ?? '').endsWith('-$deviceId.json')) {
              final data = jsonDecode(utf8.decode(await s.download(f.id!))) as Map<String, dynamic>;
              pulled += await db.merge((data['tables'] as Map).cast<String, dynamic>());
            }
            await db.markChangeSeen(f.id!);
          }
        }
        if (newest != null) await db.setLocal('last_pull', newest.toUtc().toIso8601String());

        await _touchDevice();
        final dirty = await db.dirtyRows();
        var pushed = 0;
        if (dirty.isNotEmpty) {
          await mine.pushChanges(deviceId, {
            'format': 1,
            'device': deviceId,
            'written_at': DateTime.now().toUtc().toIso8601String(),
            'tables': dirty,
          }, tags: {DriveStore.kTag: 'schange', 'lab': sp.rootId, 'uid': sp.userId});
          await db.markPushed(dirty);
          pushed = dirty.values.fold(0, (a, l) => a + l.length);
        }
        final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
        if (await db.local('backup_checked') != today) {
          try {
            await _offerAll(api, mine, sp);
          } catch (_) {}
          // Once a day, also merge the fresh snapshots, in case a change
          // file was missed.
          for (final s in [pub, mine]) {
            final snap = await s.readJsonWithTime('snapshot.json');
            if (snap != null) pulled += await db.merge((snap.$1['tables'] as Map).cast<String, dynamic>());
          }
          await mine.deleteChangesBefore(DateTime.now().subtract(const Duration(days: 40)));
          await db.setLocal('backup_checked', today);
        }
        await db.setLocal('last_sync', DateTime.now().toIso8601String());
        return SyncReport(pulled, pushed);
      });
    } on drive.DetailedApiRequestError catch (e) {
      if (e.status == 404) throw const SpaceGone();
      await log('error', 'Sync failed: $e');
      rethrow;
    } catch (e) {
      await log('error', 'Sync failed: $e');
      rethrow;
    } finally {
      busy = false;
    }
  }

  /// Staff: takes every shared folder back (before the lab moves).
  Future<void> unshareAll(DriveStore store) async {
    final owner = lab?.accountEmail.toLowerCase() ?? '';
    for (final e in spaces.entries) {
      final id = e.value['file'] ?? e.value['folder'];
      if (id == null) continue;
      try {
        for (final p in (await store.sharedWith(id)).entries) {
          if (p.key == owner || p.value.$2 == 'owner') continue;
          await store.unshare(id, p.value.$1);
        }
      } catch (_) {}
    }
  }

  /// The lab storage account's email, as owner of the student's folder.
  Future<String?> _labOwner(drive.DriveApi api, StudentSpace sp) async {
    final known = await db.local('lab_owner_email');
    if (known != null) return known;
    final f = await api.files.get(sp.folderId, $fields: 'owners(emailAddress)') as drive.File;
    final e = f.owners?.firstOrNull?.emailAddress?.toLowerCase();
    if (e != null) await db.setLocal('lab_owner_email', e);
    return e;
  }

  /// Student computers, once a day: offer the lab every file and folder
  /// this student still owns in their lab folder (older uploads too).
  Future<void> _offerAll(drive.DriveApi api, DriveStore mine, StudentSpace sp) async {
    final to = await _labOwner(api, sp);
    if (to == null) return;
    final ids = <String>[];
    for (final path in ['files', ...kBlobKinds.map((k) => 'files/$k')]) {
      final id = await mine.folder(path);
      if (await mine.ownedByMe(id)) ids.add(id);
      if (path != 'files') ids.addAll((await mine.children(id, onlyMine: true)).map((f) => f.id!));
    }
    for (final id in ids) {
      if (await db.seenChange('offer:$id')) continue;
      try {
        await mine.offerOwnership(id, to);
        await db.markChangeSeen('offer:$id');
      } catch (e) {
        await log('error', 'Could not hand a file over to the lab: $e');
      }
    }
  }

  /// Staff computers: accept the files students offered, so the lab owns
  /// them and they use the lab's storage. A lab-only copy is also kept in
  /// the lab folder, which students can't open or change.
  Future<int> _claimFiles(DriveStore store, drive.DriveApi api, Iterable<String> uids) async {
    if (labKeyNeedsUpgrade) return 0;
    final me = lab!.accountEmail;
    var n = 0;
    for (final uid in uids) {
      final folder = spaces[uid]?['folder'];
      if (folder == null) continue;
      final space = DriveStore(api, folder);
      try {
        for (final path in ['files', ...kBlobKinds.map((k) => 'files/$k')]) {
          final id = await space.folder(path);
          if (!await space.ownedByMe(id)) await space.acceptOwnership(id, me);
          if (path == 'files') continue;
          final kind = path.substring('files/'.length);
          for (final f in await space.children(id)) {
            if (f.mimeType == kFolderMime) continue;
            if (f.ownedByMe != true) {
              if (!await space.acceptOwnership(f.id!, me)) continue;
              n++;
            }
            // The lab owns the student's copy now, so a second copy in the
            // lab folder (made by older versions) only takes up space.
            final key = '$kind/${f.name}';
            final extra = await store.blobId(key);
            if (extra != null) {
              try {
                await api.files.delete(extra);
              } catch (_) {}
            }
          }
        }
      } catch (e) {
        await log('error', 'Could not take over a student’s files: $e');
      }
    }
    if (n > 0) await log('info', 'The lab took over $n files students uploaded');
    return n;
  }

  // ---------- stored files ----------

  /// Uploads a file, once. A file that belongs to a student ([owner]) goes
  /// only into that student's folder, where they can open it; it is still
  /// the lab's (the lab account owns it). Everything else goes into the lab
  /// folder.
  Future<String> putBlob(String kind, String name, List<int> bytes, {String? owner}) async {
    if (lab == null) {
      final sp = space ?? (throw StateError('This computer is not connected to the lab yet.'));
      return withPersonal((api) async {
        final mine = DriveStore(api, sp.folderId);
        final key = await mine.putBlob(kind, name, bytes);
        // The file belongs to the lab: hand it over straight away. If this
        // fails (offline), the daily check hands it over later.
        try {
          final to = await _labOwner(api, sp);
          if (to != null && mine.lastBlobId != null) await mine.offerOwnership(mine.lastBlobId!, to);
        } catch (_) {}
        return key;
      });
    }
    return withStore((store, api) async {
      final folder = owner == null ? null : spaces[owner]?['folder'];
      if (folder != null) return DriveStore(api, folder).putBlob(kind, name, bytes);
      return store.putBlob(kind, name, bytes);
    });
  }

  Future<List<int>> getBlob(String key) async {
    if (lab == null) {
      final sp = space ?? (throw StateError('This computer is not connected to the lab yet.'));
      return withPersonal((api) => DriveStore(api, sp.folderId).getBlob(key));
    }
    return withStore((store, api) async {
      final id = await store.blobId(key);
      if (id != null) return store.download(id);
      // A student's file: it lives in their folder only.
      final copies = await store.findBlobCopies(key);
      if (copies.isEmpty) throw StateError('The file is not in the lab Drive yet. Try again after the next sync.');
      return store.download(copies.first.id!);
    });
  }

  /// Staff: removes every copy of a stored file. A copy owned by a student
  /// (one they uploaded) can only be taken out of the lab's folders.
  Future<void> deleteBlobEverywhere(String key) async {
    await withStore((store, api) async {
      await store.deleteBlob(key);
      if (labKeyNeedsUpgrade) return;
      for (final f in await store.findBlobCopies(key)) {
        try {
          await api.files.delete(f.id!);
        } catch (_) {
          try {
            await api.files.update(drive.File(), f.id!, removeParents: (f.parents ?? const []).join(','));
          } catch (_) {}
        }
      }
    });
  }

  Future<void> _touchDevice() async {
    final row = await db.byId('devices', deviceId);
    final last = row == null ? 0 : (row['last_sync'] as int? ?? 0);
    if (AppDb.now() - last < const Duration(hours: 6).inMilliseconds) return;
    await db.save('devices', {
      'id': deviceId,
      'name': deviceName,
      'platform': Platform.operatingSystem,
      'user_email': await db.local('user_email') ?? '',
      'last_sync': AppDb.now(),
      'app_version': BuildConfig.appVersion,
    });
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

/// Keys of stored files mentioned anywhere in some rows.
Set<String> blobKeysIn(Map<String, List<Rec>> tables) {
  final out = <String>{};
  final re = RegExp(r'"k"\s*:\s*"([^"]+)"');
  for (final rows in tables.values) {
    for (final r in rows) {
      for (final v in r.values) {
        if (v is String && v.contains('"k"')) {
          for (final m in re.allMatches(v)) {
            out.add(m.group(1)!);
          }
        }
      }
    }
  }
  return out;
}
