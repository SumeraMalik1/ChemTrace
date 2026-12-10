import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart' show ClientId;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../sync/drive_store.dart';
import '../sync/sync_service.dart';
import 'config.dart';
import 'db.dart';
import 'google.dart';
import 'google_android.dart';
import 'models.dart';

enum Phase { loading, signIn, needLab, waiting, declined, ready }

/// A file the person picked on this computer.
class PickedFile {
  PickedFile(this.name, this.bytes);
  final String name;
  final List<int> bytes;
  int get size => bytes.length;
}

/// Everything the screens need: the signed-in person, the lab's data held in
/// memory, and every action. Screens listen to it and rebuild on change.
class AppState extends ChangeNotifier {
  AppState(this.db) : sync = SyncService(db);

  final AppDb db;
  final SyncService sync;
  final messenger = GlobalKey<ScaffoldMessengerState>();

  Phase phase = Phase.loading;
  GoogleIdentity? identity;
  Rec? me;

  // Lab data (rows that are not deleted).
  List<Rec> users = [], samples = [], tests = [], catalog = [], labs = [], docs = [];
  List<Rec> statuses = [], requests = [], notifications = [], devices = [], logs = [];
  Map<String, String> labSettings = {};

  // Navigation.
  String screen = 'home';
  String? current; // sample or document id for detail screens
  final Set<String> hiddenTips = {};

  /// The three intro screens on a phone's first launch.
  bool introSeen = true;

  // Sync state.
  bool syncing = false;
  String? syncError;
  DateTime? lastSync;
  Timer? _timer;
  bool _reloadQueued = false;

  // ---------- start up ----------

  Future<void> boot() async {
    db.onChange = _queueReload;
    await sync.init();
    if (!sync.connected && BuildConfig.labJoinCode.isNotEmpty) {
      try {
        await sync.setLab(JoinCode.read(BuildConfig.labJoinCode, checkExpiry: false));
      } catch (_) {}
    }
    final idRaw = await db.local('identity');
    if (idRaw != null) identity = GoogleIdentity.fromJson(jsonDecode(idRaw) as Map<String, dynamic>);
    introSeen = !Platform.isAndroid || await db.local('intro_seen') == '1';
    final ls = await db.local('last_sync');
    if (ls != null) lastSync = DateTime.tryParse(ls);
    for (final t in (await db.local('hidden_tips') ?? '').split(',')) {
      if (t.isNotEmpty) hiddenTips.add(t);
    }
    await reload();
    await _decide();
    if (sync.connected && identity != null) unawaited(syncNow(quiet: true));
    _timer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (!sync.connected || identity == null) return;
      if (phase == Phase.waiting) {
        checkForRole();
      } else {
        syncNow(quiet: true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _queueReload() {
    if (_reloadQueued) return;
    _reloadQueued = true;
    scheduleMicrotask(() async {
      _reloadQueued = false;
      await reload();
    });
  }

  Future<void> reload() async {
    users = await db.all('users');
    samples = await db.all('samples');
    tests = await db.all('tests');
    catalog = await db.all('catalog')
      ..sort((a, b) => a.i('sort').compareTo(b.i('sort')));
    labs = await db.all('labs');
    docs = await db.all('docs');
    statuses = await db.all('statuses');
    requests = await db.all('status_requests');
    devices = await db.all('devices');
    logs = (await db.all('logs'))..sort((a, b) => b.i('at').compareTo(a.i('at')));
    labSettings = {for (final r in await db.all('lab_settings')) r.id: r.s('value')};
    me = identity == null ? null : userByEmail(identity!.email);
    final myId = me?.id;
    notifications = (await db.all('notifications')).where((n) => n.s('user_id') == myId).toList()..sort((a, b) => b.i('at').compareTo(a.i('at')));
    if (phase == Phase.waiting || phase == Phase.ready) await _decide(notify: false);
    notifyListeners();
  }

  Future<void> _decide({bool notify = true}) async {
    Phase next;
    if (identity == null) {
      next = Phase.signIn;
    } else if (!sync.connected) {
      next = Phase.needLab;
    } else if (me == null || me!.s('role') == Role.pending) {
      next = Phase.waiting;
    } else if (me!.s('role') == Role.declined || me!.s('state') == 'disabled') {
      next = Phase.declined;
    } else {
      next = Phase.ready;
    }
    if (next == Phase.ready && phase != Phase.ready) screen = 'home';
    phase = next;
    if (notify) notifyListeners();
  }

  // ---------- messages ----------

  void say(String msg, {String? actionLabel, VoidCallback? action}) {
    final m = messenger.currentState;
    if (m == null) return;
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(milliseconds: 4500),
        action: action == null ? null : SnackBarAction(label: actionLabel ?? 'Undo', onPressed: action),
      ),
    );
  }

  /// Runs an action and shows a friendly message if it fails.
  Future<bool> guard(Future<void> Function() fn) async {
    try {
      await fn();
      return true;
    } catch (e) {
      debugPrint('ChemTrace: $e');
      final text = e is StateError
          ? e.message
          : e is FormatException
          ? e.message
          : '$e';
      say(text.length > 220 ? '${text.substring(0, 220)}…' : text);
      unawaited(sync.log('error', text));
      return false;
    }
  }

  // ---------- who is who ----------

  String get role => me?.s('role') ?? Role.pending;
  bool get isStudent => role == Role.student;
  bool get isMentor => role == Role.mentor;
  bool get isSupervisor => role == Role.supervisor;
  bool get isIt => role == Role.it;

  /// Supervisors and IT Support see the supervisor's screens.
  bool get isAdmin => isSupervisor || isIt;
  bool get isItAccount => identity != null && identity!.email == labSettings['it_email'];

  Rec? userByEmail(String email) {
    final e = email.toLowerCase();
    final m = users.where((u) => u.s('email').toLowerCase() == e).toList();
    if (m.isEmpty) return null;
    m.sort((a, b) {
      int rank(Rec u) => u.s('role') == Role.pending ? 1 : 0;
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : a.i('joined_at').compareTo(b.i('joined_at'));
    });
    return m.first;
  }

  Rec? user(String id) {
    for (final u in users) {
      if (u.id == id) return u;
    }
    return null;
  }

  String nameOf(String id) {
    final u = user(id);
    if (u == null) return 'Unknown';
    final n = u.s('name');
    return n.isEmpty ? u.s('email') : n;
  }

  List<Rec> get scholars =>
      users.where((u) => u.s('role') == Role.student).toList()..sort((a, b) => a.s('name').toLowerCase().compareTo(b.s('name').toLowerCase()));

  String get supervisorName {
    final s = users.where((u) => u.s('role') == Role.supervisor).toList();
    return s.isEmpty ? 'the supervisor' : nameOf(s.first.id);
  }

  String get labName => labSettings['lab_name']?.isNotEmpty == true ? labSettings['lab_name']! : BuildConfig.labName;

  // ---------- sign-in, lab connection, sign-out ----------

  ClientId? get clientId => GoogleAuth.clientId(lab: sync.lab);

  Future<void> signIn() async {
    if (Platform.isAndroid) {
      await guard(() async {
        GoogleIdentity who;
        try {
          who = await AndroidGoogleSignIn.signIn();
        } on AndroidSignInNotRegistered {
          // The phone's account picker needs the Android client in Google
          // Cloud. Without it, sign in through the browser instead, with the
          // same Google client the Windows app uses.
          final id = clientId;
          if (id == null) {
            throw StateError('Google does not recognise this copy of ChemTrace yet. Ask IT Support to add the Android app in Google Cloud.');
          }
          say('Finish signing in in the browser, then come back to ChemTrace.');
          who = await GoogleAuth.signIn(id);
        }
        await _setIdentity(who);
      });
      return;
    }
    final id = clientId;
    if (id == null) {
      say('This copy of ChemTrace was built without the lab Google settings. Use the join code from IT Support first.');
      return;
    }
    await guard(() async {
      final who = await GoogleAuth.signIn(id);
      await _setIdentity(who);
    });
  }

  Future<void> _setIdentity(GoogleIdentity who) async {
    identity = who;
    await db.setLocal('identity', jsonEncode(who.toJson()));
    await db.setLocal('user_email', who.email);
    if (sync.connected) {
      await syncNow(quiet: true);
      await _ensureUser();
    }
    await reload();
    await _decide();
  }

  Future<void> _ensureUser() async {
    final who = identity;
    if (who == null) return;
    final existing = userByEmail(who.email);
    if (existing == null) {
      await db.save('users', {'email': who.email, 'name': who.name, 'role': Role.pending, 'state': 'active', 'device': deviceName, 'joined_at': AppDb.now()});
      await notifyRole(Role.it, 'users', 'New sign-in waiting for a role', '${who.name} · ${who.email}. Open the IT console to give a role.', 'home');
      unawaited(syncNow(quiet: true));
    } else if (existing.s('name').isEmpty && who.name.isNotEmpty) {
      await db.save('users', {'id': existing.id, 'name': who.name});
    }
  }

  Future<bool> useJoinCode(String code) async {
    return guard(() async {
      final c = JoinCode.read(code);
      await sync.setLab(c);
      await db.setLocal('last_pull', null);
      if (identity != null) {
        await syncNow(quiet: true);
        await _ensureUser();
      }
      await reload();
      await _decide();
    });
  }

  Future<void> checkForRole() async {
    await syncNow(quiet: true);
    await _ensureUser();
    await reload();
    await _decide();
  }

  Future<void> signOut() async {
    if (Platform.isAndroid) await AndroidGoogleSignIn.signOut();
    identity = null;
    me = null;
    await db.setLocal('identity', null);
    await db.setLocal('user_email', null);
    screen = 'home';
    await _decide();
  }

  // ---------- first-run setup (the installer becomes IT Support) ----------

  /// Step 1: sign in the lab's Google account. It becomes the IT account.
  Future<(GoogleIdentity, Map<String, dynamic>)?> setupConnectDrive() async {
    final id = clientId;
    if (id == null) {
      say('ChemTrace was built without the Google client ID. Add the GitHub secrets and build again.');
      return null;
    }
    (GoogleIdentity, Map<String, dynamic>)? out;
    await guard(() async {
      final (who, creds) = await GoogleAuth.connectStorage(id);
      out = (who, credentialsJson(creds));
    });
    return out;
  }

  /// Step 2: folders ChemTrace made earlier in that Drive.
  Future<List<drive.File>> setupListFolders(GoogleIdentity who, Map<String, dynamic> creds) async {
    final tmp = _tmpConnection(who, creds, 'root');
    return sync.withStore((store, api) => DriveStore.listRoots(api), using: tmp);
  }

  LabConnection _tmpConnection(GoogleIdentity who, Map<String, dynamic> creds, String folderId, [String? name]) => LabConnection(
    folderId: folderId,
    folderName: name ?? BuildConfig.defaultFolderName,
    credentials: creds,
    accountEmail: who.email,
    clientId: BuildConfig.clientId,
    clientSecret: BuildConfig.clientSecret,
  );

  /// Is the chosen folder already a ChemTrace lab with an IT code?
  Future<bool> setupFolderInUse(GoogleIdentity who, Map<String, dynamic> creds, String folderId) async {
    final tmp = _tmpConnection(who, creds, folderId);
    final meta = await sync.withStore((store, api) => store.readJson('lab.json'), using: tmp);
    return meta != null && meta['it_set'] == true;
  }

  /// Last step: create or open the folder, make the installer IT Support,
  /// and save the IT code.
  Future<bool> setupFinish({
    required GoogleIdentity who,
    required Map<String, dynamic> creds,
    String? existingFolderId,
    String? existingFolderName,
    required bool dailyBackup,
    required String itCode,
  }) async {
    return guard(() async {
      String folderId;
      var folderName = existingFolderName ?? BuildConfig.defaultFolderName;
      if (existingFolderId == null) {
        final tmp = _tmpConnection(who, creds, 'root');
        folderId = await sync.withStore((s, api) => DriveStore.createRoot(api, folderName), using: tmp);
      } else {
        folderId = existingFolderId;
      }
      await sync.setLab(_tmpConnection(who, creds, folderId, folderName));
      await db.setLocal('last_pull', null);
      identity = who;
      await db.setLocal('identity', jsonEncode(who.toJson()));
      await db.setLocal('user_email', who.email);
      await syncNow(quiet: true);
      await reload();

      final existing = userByEmail(who.email);
      await db.save('users', {
        if (existing != null) 'id': existing.id,
        'email': who.email,
        'name': who.name,
        'role': Role.it,
        'state': 'active',
        'device': deviceName,
        'joined_at': existing?.i('joined_at') ?? AppDb.now(),
      });
      await _setSetting('it_email', who.email);
      await _setItCodeRaw(itCode);
      await _setSetting('daily_backup', dailyBackup ? '1' : '0');
      await _setSetting('lab_name', BuildConfig.labName);
      if (catalog.isEmpty) {
        for (var i = 0; i < kDefaultTests.length; i++) {
          await db.save('catalog', {'name': kDefaultTests[i], 'active': 1, 'sort': i});
        }
      }
      if (labs.isEmpty) {
        for (final l in kDefaultLabs) {
          await db.save('labs', {'name': l.$1, 'place': l.$2, 'contact': l.$3});
        }
      }
      await sync.withStore(
        (store, api) =>
            store.writeJson('lab.json', {'app': 'ChemTrace', 'lab': BuildConfig.labName, 'it_set': true, 'created': DateTime.now().toUtc().toIso8601String()}),
      );
      await syncNow(quiet: true);
      await reload();
      await _decide();
    });
  }

  // ---------- sync ----------

  Future<void> syncNow({bool quiet = false}) async {
    if (!sync.connected || syncing) return;
    syncing = true;
    notifyListeners();
    try {
      await sync.sync();
      syncError = null;
      lastSync = DateTime.now();
      if (!quiet) say('Synced with the lab Google Drive.');
    } catch (e) {
      syncError = e is StateError ? e.message : 'Could not reach the lab Google Drive. Your changes are saved on this computer and will sync later.';
      if (!quiet) say(syncError!);
    } finally {
      syncing = false;
      await reload();
    }
  }

  String get syncLabel {
    if (syncing) return 'Syncing…';
    if (syncError != null) return 'Not synced · offline?';
    if (lastSync == null) return 'Not synced yet';
    final d = DateTime.now().difference(lastSync!);
    if (d.inMinutes < 1) return 'Synced just now';
    return 'Synced ${hm(lastSync!)}';
  }

  // ---------- navigation and tips ----------

  void go(String s, [String? id]) {
    screen = s;
    current = id;
    notifyListeners();
  }

  Future<void> finishIntro() async {
    introSeen = true;
    notifyListeners();
    await db.setLocal('intro_seen', '1');
  }

  bool tipHidden(String key) => hiddenTips.contains(key);

  Future<void> hideTip(String key) async {
    hiddenTips.add(key);
    notifyListeners();
    await db.setLocal('hidden_tips', hiddenTips.join(','));
  }

  Future<void> showTipsAgain() async {
    hiddenTips.clear();
    notifyListeners();
    await db.setLocal('hidden_tips', '');
    say('Tips are back on every screen.');
  }

  // ---------- notifications ----------

  Future<void> notifyUser(String userId, String icon, String title, String body, String go, {String ref = ''}) =>
      db.save('notifications', {'user_id': userId, 'icon': icon, 'title': title, 'body': body, 'go': go, 'ref': ref, 'at': AppDb.now(), 'read': 0});

  Future<void> notifyRole(String role, String icon, String title, String body, String go, {String ref = ''}) async {
    for (final u in users.where((u) => u.s('role') == role && u.s('state') != 'disabled')) {
      if (u.id == me?.id) continue;
      await notifyUser(u.id, icon, title, body, go, ref: ref);
    }
  }

  int get unread => notifications.where((n) => !n.b('read')).length;

  Future<void> openNotification(Rec n) async {
    if (!n.b('read')) await db.save('notifications', {'id': n.id, 'read': 1});
    final ref = n.s('ref');
    go(n.s('go'), ref.isEmpty ? null : ref);
  }

  Future<void> markAllRead() async {
    for (final n in notifications.where((n) => !n.b('read'))) {
      await db.save('notifications', {'id': n.id, 'read': 1});
    }
    say('All marked as read.');
  }

  // ---------- files ----------

  Future<List<PickedFile>> pickFiles({bool many = true, List<String>? extensions}) async {
    final List<PlatformFile> picked;
    if (many) {
      picked = await FilePicker.pickFiles(type: extensions == null ? FileType.any : FileType.custom, allowedExtensions: extensions);
    } else {
      final one = await FilePicker.pickFile(type: extensions == null ? FileType.any : FileType.custom, allowedExtensions: extensions);
      picked = one == null ? [] : [one];
    }
    final out = <PickedFile>[];
    for (final f in picked) {
      out.add(PickedFile(f.name, await f.readAsBytes()));
    }
    return out;
  }

  /// Uploads a file to the lab Drive and returns its reference.
  Future<Map<String, dynamic>> storeFile(String kind, PickedFile f) async {
    final key = await sync.withStore((store, api) => store.putBlob(kind, f.name, f.bytes));
    // Keep a copy here so this computer can open it straight away.
    final local = await _cachePath(key);
    await File(local).create(recursive: true);
    await File(local).writeAsBytes(f.bytes);
    return {'k': key, 'n': f.name, 's': f.size, 'at': AppDb.now(), 'by': me?.id ?? ''};
  }

  Future<String> _cachePath(String key) async {
    final dir = await getApplicationSupportDirectory();
    return p.join(dir.path, 'files', key.replaceAll('/', Platform.pathSeparator));
  }

  /// Downloads (if needed) and opens a stored file.
  Future<void> openFile(Map<String, dynamic> ref) async {
    await guard(() async {
      final key = ref['k'] as String;
      final local = await _cachePath(key);
      if (!await File(local).exists()) {
        say('Downloading ${ref['n']}…');
        final bytes = await sync.withStore((store, api) => store.getBlob(key));
        await File(local).create(recursive: true);
        await File(local).writeAsBytes(bytes);
      }
      // Open a copy with the real file name in Downloads/ChemTrace.
      final out = await _downloadsPath(ref['n'] as String);
      await File(local).copy(out);
      await _open(out);
    });
  }

  /// Opens a file in the app that handles it (Word, a PDF viewer...).
  Future<void> _open(String path) async {
    if (Platform.isAndroid) {
      final r = await OpenFilex.open(path);
      if (r.type == ResultType.noAppToOpen) {
        await _share([path], 'ChemTrace file');
      } else if (r.type != ResultType.done) {
        say('Could not open ${p.basename(path)}: ${r.message}');
      }
      return;
    }
    await launchUrl(Uri.file(path));
  }

  /// On a phone, files are handed to the share sheet so the person can save
  /// them to Files, Drive or send them on.
  Future<void> _share(List<String> paths, String title) async {
    await SharePlus.instance.share(ShareParams(files: [for (final x in paths) XFile(x)], title: title, subject: title));
  }

  Future<String> _downloadsPath(String name) async {
    if (Platform.isAndroid) {
      final folder = Directory(p.join((await getTemporaryDirectory()).path, 'ChemTrace'));
      await folder.create(recursive: true);
      return p.join(folder.path, name);
    }
    Directory? dir;
    try {
      dir = await getDownloadsDirectory();
    } catch (_) {}
    dir ??= await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(dir.path, 'ChemTrace'));
    await folder.create(recursive: true);
    return p.join(folder.path, name);
  }

  /// Saves several stored files to Downloads/ChemTrace/(folder) and opens it.
  Future<void> downloadAll(String folderName, List<Map<String, dynamic>> refs) async {
    if (refs.isEmpty) {
      say('No result files yet.');
      return;
    }
    await guard(() async {
      say('Downloading ${refs.length} files…');
      final base = await _downloadsPath(folderName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_'));
      await Directory(base).create(recursive: true);
      for (final ref in refs) {
        final key = ref['k'] as String;
        final local = await _cachePath(key);
        if (!await File(local).exists()) {
          final bytes = await sync.withStore((store, api) => store.getBlob(key));
          await File(local).create(recursive: true);
          await File(local).writeAsBytes(bytes);
        }
        await File(local).copy(p.join(base, ref['n'] as String));
      }
      if (Platform.isAndroid) {
        await _share([for (final ref in refs) p.join(base, ref['n'] as String)], folderName);
        return;
      }
      await launchUrl(Uri.directory(base));
      say('Saved ${refs.length} files to Downloads › ChemTrace.');
    });
  }

  Future<void> saveText(String name, String text) async {
    await guard(() async {
      final out = await _downloadsPath(name);
      await File(out).writeAsString(text);
      if (Platform.isAndroid) {
        await _share([out], name);
        return;
      }
      await launchUrl(Uri.file(out));
      say('Saved to Downloads › ChemTrace › $name');
    });
  }

  // ---------- samples and tests ----------

  List<Rec> get visibleSamples {
    final list = isStudent ? samples.where((s) => s.s('owner_id') == me?.id).toList() : samples.toList();
    list.sort((a, b) => b.i('created_at').compareTo(a.i('created_at')));
    return list;
  }

  Rec? sample(String? id) {
    for (final s in samples) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<Rec> testsOf(String sampleId) =>
      tests.where((t) => t.s('sample_id') == sampleId).toList()..sort((a, b) => _techOrder(a.s('tech')).compareTo(_techOrder(b.s('tech'))));

  int _techOrder(String t) {
    final i = catalog.indexWhere((c) => c.s('name') == t);
    return i < 0 ? 999 : i;
  }

  List<String> get activeTests => catalog.where((c) => c.b('active')).map((c) => c.s('name')).toList();
  List<String> get labNames => labs.map((l) => l.s('name')).toList()..sort();

  Future<bool> submitSample({
    required String compound,
    required String docChoice, // a doc id, 'new' or ''
    required String newDocTitle,
    required List<(String, String)> codes,
    required Map<String, List<String>> testCodes,
    required Map<String, PickedFile> attachments,
    required String notes,
  }) async {
    if (testCodes.isEmpty) {
      say('Pick at least one test first.');
      return false;
    }
    if (codes.isEmpty) {
      say('Add a code for at least one sample.');
      return false;
    }
    String? newId;
    final ok = await guard(() async {
      // Upload attachments first so nothing is half-saved if that fails.
      final att = <String, Map<String, dynamic>>{};
      for (final e in attachments.entries) {
        att[e.key] = await storeFile('attachments', e.value);
      }
      var docId = docChoice;
      if (docChoice == 'new') {
        docId = await _createDoc(newDocTitle.trim().isEmpty ? 'New research article' : newDocTitle.trim(), 'Research article', '', null);
      }
      final sid = await db.save('samples', {
        'owner_id': me!.id,
        'compound': compound.trim().isEmpty ? 'New sample' : compound.trim(),
        'codes_json': [
          for (final c in codes) {'code': c.$1, 'desc': c.$2},
        ],
        'doc_id': docId,
        'notes': notes,
        'created_at': AppDb.now(),
      });
      for (final e in testCodes.entries) {
        await db.save('tests', {
          'sample_id': sid,
          'tech': e.key,
          'codes_json': e.value,
          'stage': 0,
          'attachment_json': att[e.key],
          'files_json': [],
          'replaced_json': [],
        });
      }
      if (docId.isNotEmpty) {
        final d = await db.byId('docs', docId);
        if (d != null) {
          final ids = d.list('sample_ids_json').cast<String>().toList()..add(sid);
          await db.save('docs', {'id': docId, 'sample_ids_json': ids});
        }
      }
      await notifyRole(Role.mentor, 'inbox', 'New sample from ${nameOf(me!.id)}', '${compound.trim()} · ${testCodes.keys.join(', ')}', 'inbox');
      newId = sid;
    });
    if (ok) {
      final d = docs.where((x) => x.id == docChoice).toList();
      say(d.isEmpty ? 'Submitted. Your mentor has been notified.' : 'Submitted for “${d.first.s('title')}”. Your mentor has been notified.');
      go('sample', newId);
      unawaited(syncNow(quiet: true));
    }
    return ok;
  }

  Future<void> sendTest(Rec t, String lab) async {
    final s = sample(t.s('sample_id'));
    await db.save('tests', {'id': t.id, 'stage': 1, 'lab': lab, 'sent_at': AppDb.now()});
    if (s != null) {
      await notifyUser(
        s.s('owner_id'),
        'send',
        '${t.s('tech')} sent to $lab',
        '${s.s('compound')} · ${t.list('codes_json').length} samples',
        'sample',
        ref: s.id,
      );
    }
    say('${t.s('tech')} sent to $lab. The other tests stay here until you send them.');
    unawaited(syncNow(quiet: true));
  }

  Future<void> sendAll(Rec s, Map<String, String> labFor) async {
    for (final t in testsOf(s.id).where((t) => t.i('stage') == 0)) {
      await db.save('tests', {'id': t.id, 'stage': 1, 'lab': labFor[t.id] ?? labNames.first, 'sent_at': AppDb.now()});
    }
    await notifyUser(s.s('owner_id'), 'send', 'Your sample was sent to a laboratory', s.s('compound'), 'sample', ref: s.id);
    say('Sent. ${nameOf(s.s('owner_id'))} has been notified.');
    unawaited(syncNow(quiet: true));
  }

  Future<bool> uploadResults(Rec t, List<PickedFile> files) async {
    final s = sample(t.s('sample_id'));
    return guard(() async {
      final refs = <Map<String, dynamic>>[];
      for (final f in files) {
        refs.add(await storeFile('results', f));
      }
      final existing = t.list('files_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      await db.save('tests', {
        'id': t.id,
        'stage': 2,
        'results_at': AppDb.now(),
        'files_json': [...existing, ...refs],
      });
      if (s != null) {
        await notifyUser(s.s('owner_id'), 'flask', 'New results: ${t.s('tech')}', '${s.s('compound')} · ${files.length} files', 'sample', ref: s.id);
        say('Results attached. ${nameOf(s.s('owner_id'))} got a notification.');
      }
      unawaited(syncNow(quiet: true));
    });
  }

  Future<void> replaceResult(Rec t, int index, PickedFile f) async {
    final s = sample(t.s('sample_id'));
    await guard(() async {
      final files = t.list('files_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      final old = files[index];
      final ref = await storeFile('results', f)
        ..['updated'] = true;
      files[index] = ref;
      final replaced = t.list('replaced_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
        ..add({...old, 'replaced_at': AppDb.now(), 'replaced_by': me?.id ?? ''});
      await db.save('tests', {'id': t.id, 'files_json': files, 'replaced_json': replaced});
      if (s != null) {
        await notifyUser(s.s('owner_id'), 'history', 'Result updated: ${t.s('tech')}', s.s('compound'), 'sample', ref: s.id);
        say('File replaced. ${nameOf(s.s('owner_id'))} sees “Result updated”. The old file is kept in the history.');
      }
    });
  }

  /// IT console: put a replaced file back.
  Future<void> putBack(Rec t, int replacedIndex) async {
    final replaced = t.list('replaced_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    final old = replaced.removeAt(replacedIndex);
    final files = t.list('files_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    old.remove('replaced_at');
    old.remove('replaced_by');
    files.add(old);
    await db.save('tests', {'id': t.id, 'files_json': files, 'replaced_json': replaced});
    say('${old['n']} is back with the results.');
  }

  // ---------- theses and articles ----------

  List<Rec> get visibleDocs {
    final list = isStudent ? docs.where((d) => d.s('owner_id') == me?.id).toList() : docs.toList();
    list.sort((a, b) => _docUpdated(b).compareTo(_docUpdated(a)));
    return list;
  }

  int _docUpdated(Rec d) {
    final h = d.list('history_json');
    return h.isEmpty ? d.i('created_at') : ((h.last as Map)['at'] as num?)?.toInt() ?? 0;
  }

  Rec? doc(String? id) {
    for (final d in docs) {
      if (d.id == id) return d;
    }
    return null;
  }

  Future<String> _createDoc(String title, String kind, String journal, Map<String, dynamic>? firstFile) async {
    final id = await db.save('docs', {
      'owner_id': me!.id,
      'title': title,
      'kind': kind,
      'journal': kind == 'Thesis' ? '' : journal,
      'status': 'Planning',
      'rev': 0,
      'plag': 0,
      'versions_json': [
        if (firstFile != null) {...firstFile, 'note': 'First upload'},
      ],
      'sample_ids_json': [],
      'excluded_json': [],
      'history_json': [
        {'text': 'Planning', 'note': 'Started', 'at': AppDb.now()},
      ],
      'created_at': AppDb.now(),
    });
    await notifyRole(Role.supervisor, 'file', '${nameOf(me!.id)} started a new ${kind.toLowerCase()}', title, 'doc', ref: id);
    await notifyRole(Role.mentor, 'file', '${nameOf(me!.id)} started a new ${kind.toLowerCase()}', title, 'doc', ref: id);
    return id;
  }

  Future<void> startDoc(String title, String kind, String journal, PickedFile? file) async {
    String? id;
    final ok = await guard(() async {
      final ref = file == null ? null : await storeFile('docs', file);
      id = await _createDoc(title.trim().isEmpty ? 'New research article' : title.trim(), kind, journal.trim(), ref);
    });
    if (ok) {
      say('Started. Now attach the samples it uses.');
      go('doc', id);
    }
  }

  Future<void> uploadVersion(Rec d, PickedFile f) async {
    await guard(() async {
      final ref = await storeFile('docs', f);
      final versions = d.list('versions_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList()..add({...ref, 'note': 'Newer version'});
      await db.save('docs', {'id': d.id, 'versions_json': versions});
      await notifyRole(Role.supervisor, 'upload', '${nameOf(d.s('owner_id'))} uploaded version ${versions.length}', d.s('title'), 'doc', ref: d.id);
      say('Version ${versions.length} uploaded. Older versions stay in the list.');
    });
  }

  Future<void> linkSample(Rec d, String sampleId) async {
    final ids = d.list('sample_ids_json').cast<String>().toList();
    if (ids.contains(sampleId)) return;
    await db.save('docs', {
      'id': d.id,
      'sample_ids_json': [...ids, sampleId],
    });
    say('Sample attached. Tick the results you want to use.');
  }

  Future<void> unlinkSample(Rec d, String sampleId) async {
    final ids = d.list('sample_ids_json').cast<String>().toList()..remove(sampleId);
    await db.save('docs', {'id': d.id, 'sample_ids_json': ids});
    say('Sample removed from this ${d.s('kind').toLowerCase()}.', action: () => linkSample(doc(d.id)!, sampleId));
  }

  Future<void> toggleResult(Rec d, String testId) async {
    final ex = d.list('excluded_json').cast<String>().toSet();
    if (!ex.remove(testId)) ex.add(testId);
    await db.save('docs', {'id': d.id, 'excluded_json': ex.toList()});
  }

  Future<void> setDocStatus(Rec d, String status, {String note = '', String? journal}) async {
    final h = d.list('history_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
      ..add({'text': status, 'note': journal ?? note, 'at': AppDb.now()});
    await db.save('docs', {
      'id': d.id,
      'status': status,
      'history_json': h,
      'sub_journal': ?journal,
      if (journal != null && d.s('journal').isEmpty) 'journal': journal,
    });
    // Any open status request about this work is answered by the change.
    for (final q in requests.where((q) => q.s('item') == d.s('title') && !q.b('answered'))) {
      await db.save('status_requests', {'id': q.id, 'answered': 1, 'reply': note.isEmpty ? status : '$status: $note', 'replied_at': AppDb.now()});
    }
    final line = journal != null ? '$status · $journal' : status;
    await notifyRole(Role.supervisor, 'board', '${nameOf(d.s('owner_id'))}: $line', d.s('title'), 'doc', ref: d.id);
    await notifyRole(Role.mentor, 'board', '${nameOf(d.s('owner_id'))}: $line', d.s('title'), 'doc', ref: d.id);
    say('Status saved: $line.');
  }

  Future<void> setJournal(Rec d, String journal) => db.save('docs', {'id': d.id, 'journal': journal});

  Future<void> askReview(Rec d) async {
    await db.save('docs', {'id': d.id, 'rev': 1, 'asked_at': AppDb.now()});
    await notifyRole(Role.supervisor, 'review', 'Review requested by ${nameOf(d.s('owner_id'))}', d.s('title'), 'reviews');
    say('Review requested. $supervisorName has been notified.');
  }

  Future<void> startReview(Rec d) async {
    await db.save('docs', {'id': d.id, 'rev': 2});
    say('${nameOf(d.s('owner_id'))} can now see the review is in progress.');
  }

  Future<void> sendReview(Rec d, String comments, PickedFile? marked) async {
    await guard(() async {
      final ref = marked == null ? null : await storeFile('reviews', marked);
      await db.save('docs', {'id': d.id, 'rev': 3, 'review_note': comments, 'review_file_json': ?ref});
      await notifyUser(d.s('owner_id'), 'review', 'Your review is ready', d.s('title'), 'doc', ref: d.id);
      say('Review sent to ${nameOf(d.s('owner_id'))}.');
    });
  }

  Future<void> askPlag(Rec d) async {
    await db.save('docs', {'id': d.id, 'plag': 1, 'asked_at': AppDb.now()});
    await notifyRole(Role.mentor, 'search', 'Plagiarism report requested', '${nameOf(d.s('owner_id'))} · ${d.s('title')}', 'plag');
    await notifyRole(Role.supervisor, 'search', 'Plagiarism report requested', '${nameOf(d.s('owner_id'))} · ${d.s('title')}', 'plag');
    say('Requested. The mentor and supervisor have been notified.');
  }

  Future<void> attachPlag(Rec d, PickedFile f) async {
    await guard(() async {
      final ref = await storeFile('plagiarism', f);
      await db.save('docs', {'id': d.id, 'plag': 2, 'plag_file_json': ref});
      await notifyUser(d.s('owner_id'), 'search', 'Plagiarism report attached', d.s('title'), 'doc', ref: d.id);
      say('Report attached. ${nameOf(d.s('owner_id'))} has been notified.');
    });
  }

  // ---------- status and status requests ----------

  Rec? statusOf(String userId) {
    for (final s in statuses) {
      if (s.id == userId) return s;
    }
    return null;
  }

  Future<void> postStatus(String text) async {
    await db.save('statuses', {'id': me!.id, 'text': text.trim().isEmpty ? 'Working on my samples.' : text.trim(), 'at': AppDb.now()});
    say('Status shared with your mentor and supervisor.');
  }

  /// What a scholar can be asked about.
  List<String> askOptions(String scholarId) => [
    ...docs.where((d) => d.s('owner_id') == scholarId).map((d) => d.s('title')),
    ...samples.where((s) => s.s('owner_id') == scholarId).map((s) => 'Sample: ${s.s('compound')}'),
    'Thesis or overall work',
  ];

  Future<void> askUpdate(String scholarId, String item, String question) async {
    await db.save('status_requests', {
      'scholar_id': scholarId,
      'from_id': me!.id,
      'from_role': role,
      'item': item,
      'question': question.trim(),
      'at': AppDb.now(),
      'answered': 0,
      'reply': '',
    });
    await notifyUser(scholarId, 'message', '${nameOf(me!.id)} asked for an update', item, 'home');
    say('Request sent. ${nameOf(scholarId)} gets a notification and answers from Home.');
    unawaited(syncNow(quiet: true));
  }

  Future<void> answerRequest(Rec q, String text) async {
    final reply = text.trim().isEmpty ? 'Working on it, will share soon.' : text.trim();
    await db.save('status_requests', {'id': q.id, 'answered': 1, 'reply': reply, 'replied_at': AppDb.now()});
    await notifyUser(q.s('from_id'), 'message', '${nameOf(me!.id)} answered your status request', q.s('item'), 'board');
    say('Update sent to ${nameOf(q.s('from_id'))}.');
    unawaited(syncNow(quiet: true));
  }

  // ---------- tests and laboratories ----------

  Future<void> addTest(String name) async {
    final v = name.trim();
    if (v.isEmpty) {
      say('Type the name of the test first.');
      return;
    }
    final same = catalog.where((c) => c.s('name').toLowerCase() == v.toLowerCase()).toList();
    if (same.isNotEmpty) {
      await db.save('catalog', {'id': same.first.id, 'active': 1});
      say('$v is already in the list.');
      return;
    }
    await db.save('catalog', {'name': v, 'active': 1, 'sort': catalog.length});
    say('$v added. Students can pick it now.');
  }

  Future<void> setTestActive(Rec c, bool on) async {
    await db.save('catalog', {'id': c.id, 'active': on ? 1 : 0});
    if (on) {
      say('${c.s('name')} is back on the Submit form.');
    } else {
      say('${c.s('name')} removed from the Submit form.', action: () => setTestActive(c, true));
    }
  }

  Future<void> addLab(String name, String place, String contact) async {
    if (name.trim().isEmpty) {
      say('Give the laboratory a name first.');
      return;
    }
    await db.save('labs', {
      'name': name.trim(),
      'place': place.trim().isEmpty ? 'Location not set' : place.trim(),
      'contact': contact.trim().isEmpty ? 'No contact yet' : contact.trim(),
    });
    say('${name.trim()} added. You can choose it when sending samples.');
  }

  // ---------- people (supervisor and IT) ----------

  Future<void> invite(String name, String degree, String email, String role) async {
    final e = email.trim().toLowerCase();
    if (!e.contains('@')) {
      say('Type the person’s Google email.');
      return;
    }
    final existing = userByEmail(e);
    await db.save('users', {
      if (existing != null) 'id': existing.id,
      'email': e,
      'name': name.trim(),
      'degree': degree,
      'role': role,
      'state': 'active',
      'joined_at': existing?.i('joined_at') ?? AppDb.now(),
    });
    say('${name.trim().isEmpty ? e : name.trim()} can now sign in as ${Role.label(role)}.');
    unawaited(syncNow(quiet: true));
  }

  Future<void> setRole(Rec u, String role) async {
    await db.save('users', {'id': u.id, 'role': role});
    if (role != Role.declined) {
      await notifyUser(u.id, 'users', 'You are now ${Role.label(role)}', 'ChemTrace is ready to use.', 'home');
    }
    say(role == Role.declined ? '${nameOf(u.id)} was turned away.' : '${nameOf(u.id)} is now ${Role.label(role)}.');
    unawaited(syncNow(quiet: true));
  }

  Future<void> setUser(Rec u, Map<String, Object?> patch) => db.save('users', {'id': u.id, ...patch});

  // ---------- lab settings and IT ----------

  Future<void> _setSetting(String key, String value) => db.save('lab_settings', {'id': key, 'value': value});

  Future<void> _setItCodeRaw(String code) async {
    final salt = base64Url.encode(List.generate(12, (_) => Random.secure().nextInt(256)));
    await _setSetting('it_salt', salt);
    await _setSetting('it_code', sha256.convert(utf8.encode('$salt:$code')).toString());
  }

  Future<void> changeItCode(String code) async {
    await _setItCodeRaw(code);
    await sync.log('info', 'IT code changed by ${identity?.email}');
    say('IT code changed.');
  }

  /// IT console lock-out is kept on this device.
  Future<DateTime?> itLockedUntil() async {
    final v = await db.local('it_locked_until');
    final t = v == null ? null : DateTime.tryParse(v);
    return t != null && t.isAfter(DateTime.now()) ? t : null;
  }

  /// Returns null when the code is right, or a message.
  Future<String?> checkItCode(String code) async {
    final locked = await itLockedUntil();
    if (locked != null) return 'Too many wrong tries. Locked until ${hm(locked)}.';
    if (!isItAccount) {
      return 'Sign in to ChemTrace with the lab IT Google account first.';
    }
    final salt = labSettings['it_salt'] ?? '';
    final ok = sha256.convert(utf8.encode('$salt:$code')).toString() == labSettings['it_code'];
    if (ok) {
      await db.setLocal('it_tries', '0');
      await sync.log('info', 'IT console opened by ${identity?.email}');
      return null;
    }
    final tries = int.tryParse(await db.local('it_tries') ?? '0')! + 1;
    if (tries >= 5) {
      await db.setLocal('it_tries', '0');
      await db.setLocal('it_locked_until', DateTime.now().add(const Duration(minutes: 15)).toIso8601String());
      await sync.log('warning', 'IT console locked after 5 wrong codes on this device (${identity?.email})');
      return 'Too many wrong tries. Locked for 15 minutes. This was logged.';
    }
    await db.setLocal('it_tries', '$tries');
    return 'Wrong code. ${5 - tries} tries left.';
  }

  String? get currentJoinCode => labSettings['join_code'];

  Future<void> makeJoinCode() async {
    final lab = sync.lab;
    if (lab == null) return;
    await _setSetting('join_code', JoinCode.make(lab));
    await _setSetting('join_made', '${AppDb.now()}');
    say('New join code made. It works for 7 days.');
  }

  Future<List<drive.File>> listBackups() => sync.withStore((store, api) => store.listBackups());

  Future<void> backupNow() async {
    await guard(() async {
      await sync.withStore((store, api) async => store.writeBackup(await sync.backupPayload()));
      say('Backup saved to the lab Drive.');
    });
  }

  Future<void> restoreBackup(drive.File b) async {
    await guard(() async {
      await sync.withStore((store, api) async {
        await store.writeJson(
          'before-restore-${DateTime.now().millisecondsSinceEpoch}.json',
          await sync.backupPayload(),
          parent: await store.folder('Backups'),
        );
        final data = jsonDecode(utf8.decode(await store.download(b.id!))) as Map<String, dynamic>;
        await db.restore((data['tables'] as Map).cast<String, dynamic>());
      });
      await sync.log('warning', 'Backup ${b.name} restored by ${identity?.email}');
      await syncNow(quiet: true);
      say('Restored. Every device gets this data at its next sync.');
    });
  }

  /// Moves the lab's data to a new folder in the same Drive.
  Future<bool> moveToNewFolder(String name, void Function(double, String) progress) async {
    return guard(() async {
      final old = sync.lab!;
      progress(0, 'Taking a backup first…');
      await sync.withStore((store, api) async => store.writeBackup(await sync.backupPayload()));
      final newId = await sync.withStore((store, api) => DriveStore.createRoot(api, name));
      progress(.1, 'Copying files…');
      final n = await sync.withStore((store, api) => store.copyFilesTo(DriveStore(api, newId), (f) => progress(.1 + f * .8, 'Copying files…')));
      progress(.92, 'Copying data…');
      await sync.withStore((store, api) async {
        final target = DriveStore(api, newId);
        await target.writeBackup(await sync.backupPayload());
        await target.writeJson('lab.json', {'app': 'ChemTrace', 'lab': labName, 'it_set': true, 'created': DateTime.now().toUtc().toIso8601String()});
        // Tell every other device where the lab went.
        final meta = await store.readJson('lab.json') ?? {};
        await store.writeJson('lab.json', {...meta, 'moved_to': newId, 'moved_to_name': name, 'moved_at': DateTime.now().toUtc().toIso8601String()});
      });
      await sync.setLab(old.copyWith(folderId: newId, folderName: name));
      await db.setLocal('last_pull', null);
      await db.setLocal('previous_folder', jsonEncode({'id': old.folderId, 'name': old.folderName}));
      await sync.log('warning', 'Lab storage moved to "$name" by ${identity?.email} ($n files copied)');
      await makeJoinCode();
      progress(1, 'Done');
      await syncNow(quiet: true);
    });
  }

  // ---------- permanent delete (IT Support) ----------

  List<String> _keysIn(Rec r, List<String> cols) {
    final keys = <String>[];
    void add(Object? f) {
      if (f is Map && f['k'] is String) keys.add(f['k'] as String);
    }

    for (final c in cols) {
      final v = r[c];
      if (v is String && v.startsWith('[')) {
        r.list(c).forEach(add);
      } else {
        add(r.fileRef(c));
      }
    }
    return keys;
  }

  /// What would go with a row, for the confirmation message.
  String deleteSummary(String table, String id) {
    switch (table) {
      case 'samples':
        final ts = tests.where((t) => t.s('sample_id') == id).toList();
        final files = ts.fold<int>(0, (a, t) => a + _keysIn(t, ['files_json', 'replaced_json', 'attachment_json']).length);
        return '${ts.length} tests and $files files go with it.';
      case 'tests':
        final t = tests.where((t) => t.id == id).toList();
        return t.isEmpty ? '' : '${_keysIn(t.first, ['files_json', 'replaced_json', 'attachment_json']).length} files go with it.';
      case 'docs':
        final d = doc(id);
        return d == null ? '' : '${_keysIn(d, ['versions_json', 'review_file_json', 'plag_file_json']).length} files go with it. Linked samples stay.';
      case 'users':
        final ns = samples.where((x) => x.s('owner_id') == id).length;
        final nd = docs.where((x) => x.s('owner_id') == id).length;
        return 'Their $ns sample batches, $nd theses and articles, status, requests and notifications go with them.';
      default:
        return '';
    }
  }

  Future<void> _deleteBlobs(List<String> keys) async {
    if (keys.isEmpty) return;
    try {
      await _deleteBlobsNow(keys);
    } catch (e) {
      await sync.log('error', 'Could not remove ${keys.length} files from the lab Drive: $e');
    }
  }

  Future<void> _deleteBlobsNow(List<String> keys) async {
    await sync.withStore((store, api) async {
      for (final k in keys) {
        try {
          await store.deleteBlob(k);
        } catch (_) {}
        try {
          final f = File(await _cachePath(k));
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    });
  }

  Future<void> _purgeTest(Rec t, List<String> keys) async {
    keys.addAll(_keysIn(t, ['files_json', 'replaced_json', 'attachment_json']));
    for (final d in await db.all('docs')) {
      final ex = d.list('excluded_json').cast<String>().toList();
      if (ex.remove(t.id)) await db.save('docs', {'id': d.id, 'excluded_json': ex});
    }
    await db.wipe('tests', t.id);
  }

  Future<void> _purgeSample(Rec s, List<String> keys) async {
    for (final t in (await db.all('tests')).where((t) => t.s('sample_id') == s.id)) {
      await _purgeTest(t, keys);
    }
    for (final d in await db.all('docs')) {
      final ids = d.list('sample_ids_json').cast<String>().toList();
      if (ids.remove(s.id)) await db.save('docs', {'id': d.id, 'sample_ids_json': ids});
    }
    await db.wipe('samples', s.id);
  }

  Future<void> _purgeDoc(Rec d, List<String> keys) async {
    keys.addAll(_keysIn(d, ['versions_json', 'review_file_json', 'plag_file_json']));
    for (final s in (await db.all('samples')).where((s) => s.s('doc_id') == d.id)) {
      await db.save('samples', {'id': s.id, 'doc_id': ''});
    }
    for (final q in (await db.all('status_requests')).where((q) => q.s('item') == d.s('title'))) {
      await db.wipe('status_requests', q.id);
    }
    await db.wipe('docs', d.id);
  }

  Future<void> _purgeUser(Rec u, List<String> keys) async {
    for (final s in (await db.all('samples')).where((s) => s.s('owner_id') == u.id)) {
      await _purgeSample(s, keys);
    }
    for (final d in (await db.all('docs')).where((d) => d.s('owner_id') == u.id)) {
      await _purgeDoc(d, keys);
    }
    await db.wipe('statuses', u.id);
    for (final q in (await db.all('status_requests')).where((q) => q.s('scholar_id') == u.id || q.s('from_id') == u.id)) {
      await db.wipe('status_requests', q.id);
    }
    for (final n in (await db.all('notifications')).where((n) => n.s('user_id') == u.id)) {
      await db.wipe('notifications', n.id);
    }
    await db.wipe('users', u.id);
  }

  /// Deletes a record and everything that belongs to it, on every device and
  /// in the lab Drive. Cannot be undone, apart from restoring a backup.
  Future<bool> deleteForGood(String table, String id) async {
    return guard(() async {
      Rec? row;
      for (final r in await db.all(table)) {
        if (r.id == id) row = r;
      }
      if (row == null) return;
      if (table == 'users' && (row.s('role') == Role.it || row.id == me?.id)) {
        throw StateError('The IT Support account cannot be deleted here.');
      }
      final label = _labelOf(table, row);
      final keys = <String>[];
      switch (table) {
        case 'samples':
          await _purgeSample(row, keys);
        case 'tests':
          await _purgeTest(row, keys);
        case 'docs':
          await _purgeDoc(row, keys);
        case 'users':
          await _purgeUser(row, keys);
        default:
          await db.wipe(table, id);
      }
      await sync.log('warning', 'Deleted for good by ${identity?.email}: $label');
      await syncNow(quiet: true);
      await _deleteBlobs(keys);
      say('Deleted for good: $label.');
    });
  }

  String _labelOf(String table, Rec r) => switch (table) {
    'samples' => 'sample ${r.s('compound')}',
    'tests' => 'test ${r.s('tech')} of ${sample(r.s('sample_id'))?.s('compound') ?? 'a sample'}',
    'docs' => '${r.s('kind').toLowerCase()} ${r.s('title')}',
    'users' => 'person ${r.s('name')} (${r.s('email')})',
    'labs' => 'laboratory ${r.s('name')}',
    'catalog' => 'test type ${r.s('name')}',
    'statuses' => 'status of ${nameOf(r.id)}',
    'status_requests' => 'status request about ${r.s('item')}',
    _ => '$table ${r.id}',
  };

  /// Wipes all lab work: samples, results, theses and articles, statuses,
  /// requests, notifications, logs and every stored file. Keeps the IT
  /// account, lab settings, and (unless asked) people, tests and labs.
  Future<bool> resetLab({required bool people, required bool lists, required bool backups}) async {
    return guard(() async {
      final keys = <String>[];
      for (final s in await db.all('samples')) {
        await _purgeSample(s, keys);
      }
      for (final t in await db.all('tests')) {
        await _purgeTest(t, keys);
      }
      for (final d in await db.all('docs')) {
        await _purgeDoc(d, keys);
      }
      for (final table in ['statuses', 'status_requests', 'notifications', 'logs']) {
        for (final r in await db.all(table)) {
          await db.wipe(table, r.id);
        }
      }
      if (people) {
        for (final u in (await db.all('users')).where((u) => u.s('role') != Role.it && u.id != me?.id)) {
          await db.wipe('users', u.id);
        }
      }
      if (lists) {
        for (final table in ['catalog', 'labs']) {
          for (final r in await db.all(table)) {
            await db.wipe(table, r.id);
          }
        }
      }
      await syncNow(quiet: true);
      var driveOk = true;
      try {
        await sync.withStore((store, api) async {
          for (final k in kBlobKinds) {
            await store.emptyFolder('files/$k');
          }
          if (backups) await store.emptyFolder('Backups');
          // Today's backup now matches the empty lab.
          await store.writeBackup(await sync.backupPayload());
        });
      } catch (e) {
        driveOk = false;
        await sync.log('error', 'Reset could not clear the lab Drive: $e');
      }
      try {
        final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'files'));
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
      await sync.log('warning', 'Lab reset by ${identity?.email} (people: $people, tests and labs: $lists, backups: $backups)');
      await syncNow(quiet: true);
      say(
        driveOk
            ? 'The lab was reset. Every computer gets the empty lab at its next sync.'
            : 'The lab data was reset, but the files in the lab Drive could not be removed. Check the internet and reset again.',
      );
    });
  }

  Future<void> fixRecord(String table, String id, Map<String, Object?> patch, String reason) async {
    await db.save(table, {'id': id, ...patch});
    await sync.log('info', 'Record fixed by ${identity?.email}: $table $id · $reason');
    say('Fixed. The change is logged.');
  }
}

// ---------- formatting ----------

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String day(int ms) {
  if (ms == 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  if (d.year == now.year && d.month == now.month && d.day == now.day) return 'Today';
  return '${d.day} ${_months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';
}

String hm(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String ago(int ms) {
  if (ms == 0) return '';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays == 1) return 'yesterday';
  return '${d.inDays} days ago';
}

int daysSince(int ms) => ms == 0 ? 0 : DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms)).inDays;

String sizeText(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
