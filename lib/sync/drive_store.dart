import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:intl/intl.dart';

const kFolderMime = 'application/vnd.google-apps.folder';

/// Kinds of stored files. Each has its own subfolder under files/.
const kBlobKinds = ['results', 'docs', 'attachments', 'reviews', 'plagiarism'];

/// The lab's Google Drive folder, owned by the lab storage account:
///
///   ChemTrace Lab Data/
///     lab.json            lab details; says if the lab moved to another folder
///     changes/            one small JSON file per push from each staff device
///     Backups/            backup-YYYY-MM-DD.json, the last 30 are kept
///     files/results/ docs/ attachments/ reviews/ plagiarism/
///     staff/lab-key.json  the lab key, shared only with staff
///     people/public/      tests, labs and staff names; shared with everyone
///     people/USER-ID/     one student's own data, shared only with that
///                         student (changes/, files/, snapshot.json)
///
/// Only staff computers hold the lab key. A student's computer signs in with
/// the student's own Google account, so Google only lets it open
/// people/public and that student's own folder.
class DriveStore {
  DriveStore(this.api, this.rootId);
  final drive.DriveApi api;
  final String rootId;
  final Map<String, String> _folders = {};

  /// appProperties ChemTrace puts on its folders and files.
  static const kTag = 'ct';

  static String _q(String s) => s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  // ---------- folders ----------

  static Future<String> createRoot(drive.DriveApi api, String name) async {
    final f = await api.files.create(
      drive.File()
        ..name = name
        ..mimeType = kFolderMime
        ..appProperties = {kTag: 'root'},
    );
    final store = DriveStore(api, f.id!);
    await store.folder('changes');
    await store.folder('Backups');
    for (final k in kBlobKinds) {
      await store.folder('files/$k');
    }
    return f.id!;
  }

  /// ChemTrace lab folders in the storage account's Drive (top level only).
  static Future<List<drive.File>> listRoots(drive.DriveApi api) async {
    final r = await api.files.list(
      q:
          "mimeType = '$kFolderMime' and 'root' in parents and trashed = false"
          " and (appProperties has { key='$kTag' and value='root' } or name contains 'ChemTrace')",
      $fields: 'files(id, name, createdTime)',
      orderBy: 'createdTime desc',
      pageSize: 50,
    );
    return r.files ?? const [];
  }

  Future<String?> _find(String name, String parent, {bool folder = false}) async {
    final r = await api.files.list(
      q:
          "name = '${_q(name)}' and '$parent' in parents and trashed = false"
          "${folder ? " and mimeType = '$kFolderMime'" : ''}",
      $fields: 'files(id)',
      orderBy: 'createdTime',
      pageSize: 1,
    );
    return (r.files?.isNotEmpty ?? false) ? r.files!.first.id : null;
  }

  /// Finds or makes a folder by a path such as "files/results".
  Future<String> folder(String path) async {
    final known = _folders[path];
    if (known != null) return known;
    var parent = rootId;
    var sofar = '';
    for (final part in path.split('/')) {
      sofar = sofar.isEmpty ? part : '$sofar/$part';
      final cached = _folders[sofar];
      if (cached != null) {
        parent = cached;
        continue;
      }
      var id = await _find(part, parent, folder: true);
      if (id == null) {
        final made = (await api.files.create(
          drive.File()
            ..name = part
            ..mimeType = kFolderMime
            ..parents = [parent],
        )).id!;
        // Two computers may make the same folder at once: all of them use
        // the oldest, and an empty extra one goes.
        id = await _find(part, parent, folder: true) ?? made;
        if (id != made) {
          try {
            await api.files.delete(made);
          } catch (_) {}
        }
      }
      _folders[sofar] = id;
      parent = id;
    }
    return parent;
  }

  // ---------- plain files ----------

  Future<Uint8List> download(String fileId) async {
    final media = await api.files.get(fileId, downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
    final b = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      b.add(chunk);
    }
    return b.takeBytes();
  }

  Future<String> upload(String parent, String name, List<int> bytes, {String mime = 'application/octet-stream', Map<String, String>? tags}) async {
    final media = drive.Media(Stream.value(bytes), bytes.length, contentType: mime);
    final f = await api.files.create(
      drive.File()
        ..name = name
        ..parents = [parent]
        ..appProperties = tags,
      uploadMedia: media,
      $fields: 'id',
    );
    return f.id!;
  }

  Future<Map<String, dynamic>?> readJson(String name, {String? parent}) async {
    final id = await _find(name, parent ?? rootId);
    if (id == null) return null;
    final bytes = await download(id);
    return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  }

  Future<void> writeJson(String name, Map<String, dynamic> data, {String? parent}) async {
    final p = parent ?? rootId;
    final bytes = utf8.encode(jsonEncode(data));
    final media = drive.Media(Stream.value(bytes), bytes.length, contentType: 'application/json');
    final id = await _find(name, p);
    if (id == null) {
      await api.files.create(
        drive.File()
          ..name = name
          ..parents = [p],
        uploadMedia: media,
      );
    } else {
      await api.files.update(drive.File(), id, uploadMedia: media);
    }
  }

  // ---------- change files ----------

  Future<void> pushChanges(String deviceId, Map<String, dynamic> payload, {Map<String, String>? tags}) async {
    final parent = await folder('changes');
    final name = '${DateTime.now().toUtc().millisecondsSinceEpoch}-$deviceId.json';
    await upload(parent, name, utf8.encode(jsonEncode(payload)), mime: 'application/json', tags: tags);
  }

  /// Change files created after [since] (Drive's clock), oldest first.
  Future<List<drive.File>> changesSince(DateTime? since) async {
    final parent = await folder('changes');
    final out = <drive.File>[];
    String? page;
    do {
      final r = await api.files.list(
        q:
            "'$parent' in parents and trashed = false"
            "${since == null ? '' : " and createdTime > '${since.toUtc().toIso8601String()}'"}",
        $fields: 'nextPageToken, files(id, name, createdTime)',
        orderBy: 'createdTime',
        pageSize: 200,
        pageToken: page,
      );
      out.addAll(r.files ?? const []);
      page = r.nextPageToken;
    } while (page != null);
    return out;
  }

  /// Change files that students' computers wrote in their own folders.
  Future<List<drive.File>> studentChangesSince(DateTime? since) async {
    final out = <drive.File>[];
    String? page;
    do {
      final r = await api.files.list(
        q:
            "appProperties has { key='$kTag' and value='schange' } and appProperties has { key='lab' and value='${_q(rootId)}' } and trashed = false"
            "${since == null ? '' : " and createdTime > '${since.toUtc().toIso8601String()}'"}",
        $fields: 'nextPageToken, files(id, name, createdTime, parents)',
        orderBy: 'createdTime',
        pageSize: 200,
        pageToken: page,
      );
      out.addAll(r.files ?? const []);
      page = r.nextPageToken;
    } while (page != null);
    return out;
  }

  /// Deletes old change files. Files this account can't delete (another
  /// person's) are left.
  Future<int> deleteChangesBefore(DateTime before) async {
    final parent = await folder('changes');
    final r = await api.files.list(
      q: "'$parent' in parents and trashed = false and createdTime < '${before.toUtc().toIso8601String()}'",
      $fields: 'files(id)',
      pageSize: 500,
    );
    var n = 0;
    for (final f in r.files ?? const <drive.File>[]) {
      try {
        await api.files.delete(f.id!);
        n++;
      } catch (_) {}
    }
    return n;
  }

  /// A JSON file and when it last changed.
  Future<(Map<String, dynamic>, DateTime?)?> readJsonWithTime(String name) async {
    final r = await api.files.list(q: "name = '${_q(name)}' and '$rootId' in parents and trashed = false", $fields: 'files(id, modifiedTime)', pageSize: 1);
    final f = (r.files?.isNotEmpty ?? false) ? r.files!.first : null;
    if (f == null) return null;
    return (jsonDecode(utf8.decode(await download(f.id!))) as Map<String, dynamic>, f.modifiedTime);
  }

  // ---------- stored files (results, documents, reports) ----------

  /// Saves a file and returns its key, e.g. "results/1733812345678_XRD.zip".
  /// Pass [key] to store another copy of a file under the same key.
  Future<String> putBlob(String kind, String fileName, List<int> bytes, {String? key}) async {
    final parent = await folder('files/$kind');
    final safe = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final stored = key == null ? '${DateTime.now().millisecondsSinceEpoch}_$safe' : key.substring(key.indexOf('/') + 1);
    lastBlobId = await upload(parent, stored, bytes);
    return '$kind/$stored';
  }

  /// The Drive id of the file the last putBlob stored.
  String? lastBlobId;

  // ---------- ownership: every file belongs to the lab ----------

  /// The student's computer offers a file it uploaded to the lab storage
  /// account. Google only moves ownership once the lab accepts.
  Future<void> offerOwnership(String fileId, String toEmail) async {
    final p = drive.Permission()
      ..type = 'user'
      ..role = 'writer'
      ..emailAddress = toEmail
      ..pendingOwner = true;
    try {
      await api.permissions.create(p, fileId, sendNotificationEmail: false);
    } on drive.DetailedApiRequestError catch (e) {
      // Some accounts must be told by email; ask again with Google's email.
      if (e.status != 400 && e.status != 403) rethrow;
      await api.permissions.create(p, fileId);
    }
  }

  /// The lab accepts a file a student offered. Returns false if there is no
  /// offer (yet).
  Future<bool> acceptOwnership(String fileId, String myEmail) async {
    final r = await api.permissions.list(fileId, $fields: 'permissions(id, emailAddress, role, pendingOwner)');
    final mine = (r.permissions ?? const <drive.Permission>[])
        .where((p) => (p.emailAddress ?? '').toLowerCase() == myEmail.toLowerCase() && p.pendingOwner == true)
        .firstOrNull;
    if (mine == null) return false;
    await api.permissions.update(drive.Permission()..role = 'owner', fileId, mine.id!, transferOwnership: true);
    return true;
  }

  /// Files and folders directly in a folder, with whether this account owns them.
  Future<List<drive.File>> children(String parent, {bool onlyMine = false}) async {
    final out = <drive.File>[];
    String? page;
    do {
      final r = await api.files.list(
        q: "'$parent' in parents and trashed = false${onlyMine ? " and 'me' in owners" : ''}",
        $fields: 'nextPageToken, files(id, name, mimeType, ownedByMe)',
        pageSize: 500,
        pageToken: page,
      );
      out.addAll(r.files ?? const []);
      page = r.nextPageToken;
    } while (page != null);
    return out;
  }

  Future<bool> ownedByMe(String fileId) async => ((await api.files.get(fileId, $fields: 'ownedByMe')) as drive.File).ownedByMe ?? false;

  /// Is a stored file in this folder tree?
  Future<String?> blobId(String key) async {
    final slash = key.indexOf('/');
    if (slash < 0) return null;
    final parent = await folder('files/${key.substring(0, slash)}');
    return _find(key.substring(slash + 1), parent);
  }

  /// Every copy of a stored file this account can see, wherever it is.
  Future<List<drive.File>> findBlobCopies(String key) async {
    final name = key.substring(key.indexOf('/') + 1);
    final r = await api.files.list(q: "name = '${_q(name)}' and trashed = false and mimeType != '$kFolderMime'", $fields: 'files(id, parents, ownedByMe)', pageSize: 20);
    return r.files ?? const [];
  }

  /// Copies a stored file into this folder tree (owned by this account).
  Future<void> copyBlobIn(String fileId, String key) async {
    final slash = key.indexOf('/');
    final parent = await folder('files/${key.substring(0, slash)}');
    await api.files.copy(
      drive.File()
        ..name = key.substring(slash + 1)
        ..parents = [parent],
      fileId,
    );
  }

  /// Moves a stored file into this folder tree, out of wherever it was.
  Future<void> moveBlobIn(String fileId, String key) async {
    final parent = await folder('files/${key.substring(0, key.indexOf('/'))}');
    final f = await api.files.get(fileId, $fields: 'parents') as drive.File;
    await api.files.update(drive.File(), fileId, addParents: parent, removeParents: (f.parents ?? const []).join(','));
  }

  Future<Uint8List> getBlob(String key) async {
    final slash = key.indexOf('/');
    final parent = await folder('files/${key.substring(0, slash)}');
    final id = await _find(key.substring(slash + 1), parent);
    if (id == null) throw StateError('The file is not in the lab Drive yet. Try again after the next sync.');
    return download(id);
  }

  // ---------- sharing (people/ folders and the lab key) ----------

  /// Finds folders or files ChemTrace tagged, e.g. {'ct': 'space'}.
  static Future<List<drive.File>> findTagged(drive.DriveApi api, Map<String, String> tags) async {
    final q = [for (final e in tags.entries) "appProperties has { key='${_q(e.key)}' and value='${_q(e.value)}' }", 'trashed = false'].join(' and ');
    final r = await api.files.list(q: q, $fields: 'files(id, name, appProperties, modifiedTime)', orderBy: 'createdTime', pageSize: 50);
    return r.files ?? const [];
  }

  /// Finds or makes a folder by path and tags it. Only its owner may share it.
  Future<String> taggedFolder(String path, Map<String, String> tags) async {
    final id = await folder(path);
    final f = await api.files.get(id, $fields: 'appProperties, writersCanShare') as drive.File;
    final have = f.appProperties ?? const {};
    if (tags.entries.any((e) => have[e.key] != e.value) || f.writersCanShare != false) {
      await api.files.update(
        drive.File()
          ..appProperties = tags
          ..writersCanShare = false,
        id,
      );
    }
    return id;
  }

  /// People a folder or file is shared with: email → permission id and role.
  Future<Map<String, (String, String)>> sharedWith(String fileId) async {
    final out = <String, (String, String)>{};
    String? page;
    do {
      final r = await api.permissions.list(fileId, $fields: 'nextPageToken, permissions(id, emailAddress, role, type)', pageToken: page);
      for (final p in r.permissions ?? const <drive.Permission>[]) {
        if (p.type == 'user' && p.emailAddress != null) out[p.emailAddress!.toLowerCase()] = (p.id!, p.role ?? '');
      }
      page = r.nextPageToken;
    } while (page != null);
    return out;
  }

  /// Shares without sending Google's email (ChemTrace tells people itself).
  Future<void> share(String fileId, String email, {String role = 'reader'}) async {
    await api.permissions.create(
      drive.Permission()
        ..type = 'user'
        ..role = role
        ..emailAddress = email,
      fileId,
      sendNotificationEmail: false,
    );
  }

  Future<void> unshare(String fileId, String permissionId) async {
    await api.permissions.delete(fileId, permissionId);
  }

  /// Deletes a stored file for good. Returns false if it was not there.
  Future<bool> deleteBlob(String key) async {
    final slash = key.indexOf('/');
    if (slash < 0) return false;
    final parent = await folder('files/${key.substring(0, slash)}');
    final id = await _find(key.substring(slash + 1), parent);
    if (id == null) return false;
    await api.files.delete(id);
    return true;
  }

  /// Deletes every file in a folder such as "files/results" or "Backups".
  Future<int> emptyFolder(String path) async {
    final parent = await folder(path);
    var n = 0;
    String? page;
    do {
      final r = await api.files.list(q: "'$parent' in parents and trashed = false", $fields: 'nextPageToken, files(id)', pageSize: 500, pageToken: page);
      for (final f in r.files ?? const <drive.File>[]) {
        await api.files.delete(f.id!);
        n++;
      }
      page = r.nextPageToken;
    } while (page != null);
    return n;
  }

  // ---------- backups ----------

  static String backupName(DateTime d) => 'backup-${DateFormat('yyyy-MM-dd').format(d)}.json';

  Future<List<drive.File>> listBackups() async {
    final parent = await folder('Backups');
    final r = await api.files.list(
      q: "'$parent' in parents and trashed = false",
      $fields: 'files(id, name, size, createdTime)',
      orderBy: 'name desc',
      pageSize: 100,
    );
    return r.files ?? const [];
  }

  Future<void> writeBackup(Map<String, dynamic> snapshot, {int keep = 30}) async {
    final parent = await folder('Backups');
    await writeJson(backupName(DateTime.now()), snapshot, parent: parent);
    final all = await listBackups();
    for (final f in all.skip(keep)) {
      await api.files.delete(f.id!);
    }
  }

  // ---------- moving to a new folder ----------

  /// Copies every stored file into [target]. Calls [progress] with 0..1.
  Future<int> copyFilesTo(DriveStore target, void Function(double) progress) async {
    final items = <(String, drive.File)>[];
    for (final k in kBlobKinds) {
      final parent = await folder('files/$k');
      String? page;
      do {
        final r = await api.files.list(
          q: "'$parent' in parents and trashed = false",
          $fields: 'nextPageToken, files(id, name)',
          pageSize: 500,
          pageToken: page,
        );
        for (final f in r.files ?? const <drive.File>[]) {
          items.add((k, f));
        }
        page = r.nextPageToken;
      } while (page != null);
    }
    var done = 0;
    for (final (k, f) in items) {
      final dest = await target.folder('files/$k');
      await api.files.copy(
        drive.File()
          ..name = f.name
          ..parents = [dest],
        f.id!,
      );
      done++;
      progress(items.isEmpty ? 1 : done / items.length);
    }
    progress(1);
    return items.length;
  }
}
