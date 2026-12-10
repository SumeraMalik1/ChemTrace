import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:intl/intl.dart';

const kFolderMime = 'application/vnd.google-apps.folder';

/// Kinds of stored files. Each has its own subfolder under files/.
const kBlobKinds = ['results', 'docs', 'attachments', 'reviews', 'plagiarism'];

/// The lab's Google Drive folder:
///
///   ChemTrace Lab Data/
///     lab.json            lab details; says if the lab moved to another folder
///     changes/            one small JSON file per push from each device
///     Backups/            backup-YYYY-MM-DD.json, the last 30 are kept
///     files/results/ docs/ attachments/ reviews/ plagiarism/
class DriveStore {
  DriveStore(this.api, this.rootId);
  final drive.DriveApi api;
  final String rootId;
  final Map<String, String> _folders = {};

  static String _q(String s) => s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  // ---------- folders ----------

  static Future<String> createRoot(drive.DriveApi api, String name) async {
    final f = await api.files.create(
      drive.File()
        ..name = name
        ..mimeType = kFolderMime,
    );
    final store = DriveStore(api, f.id!);
    await store.folder('changes');
    await store.folder('Backups');
    for (final k in kBlobKinds) {
      await store.folder('files/$k');
    }
    return f.id!;
  }

  /// Folders this app made in the storage account's Drive (top level only).
  static Future<List<drive.File>> listRoots(drive.DriveApi api) async {
    final r = await api.files.list(
      q: "mimeType = '$kFolderMime' and 'root' in parents and trashed = false",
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
      id ??= (await api.files.create(
        drive.File()
          ..name = part
          ..mimeType = kFolderMime
          ..parents = [parent],
      )).id!;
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

  Future<String> upload(String parent, String name, List<int> bytes, {String mime = 'application/octet-stream'}) async {
    final media = drive.Media(Stream.value(bytes), bytes.length, contentType: mime);
    final f = await api.files.create(
      drive.File()
        ..name = name
        ..parents = [parent],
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

  Future<void> pushChanges(String deviceId, Map<String, dynamic> payload) async {
    final parent = await folder('changes');
    final name = '${DateTime.now().toUtc().millisecondsSinceEpoch}-$deviceId.json';
    await upload(parent, name, utf8.encode(jsonEncode(payload)), mime: 'application/json');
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

  Future<int> deleteChangesBefore(DateTime before) async {
    final parent = await folder('changes');
    final r = await api.files.list(
      q: "'$parent' in parents and trashed = false and createdTime < '${before.toUtc().toIso8601String()}'",
      $fields: 'files(id)',
      pageSize: 500,
    );
    for (final f in r.files ?? const <drive.File>[]) {
      await api.files.delete(f.id!);
    }
    return r.files?.length ?? 0;
  }

  // ---------- stored files (results, documents, reports) ----------

  /// Saves a file and returns its key, e.g. "results/1733812345678_XRD.zip".
  Future<String> putBlob(String kind, String fileName, List<int> bytes) async {
    final parent = await folder('files/$kind');
    final safe = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final stored = '${DateTime.now().millisecondsSinceEpoch}_$safe';
    await upload(parent, stored, bytes);
    return '$kind/$stored';
  }

  Future<Uint8List> getBlob(String key) async {
    final slash = key.indexOf('/');
    final parent = await folder('files/${key.substring(0, slash)}');
    final id = await _find(key.substring(slash + 1), parent);
    if (id == null) throw StateError('The file is not in the lab Drive yet. Try again after the next sync.');
    return download(id);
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
