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
import 'secrets.dart';
import 'text.dart';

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

  /// The picture guide to Google's sign-in was shown on this computer.
  bool guideSeen = false;

  /// The last sign-in came back without Google Drive ticked.
  bool driveNotTicked = false;

  // Sync state.
  bool syncing = false;
  String? syncError;
  DateTime? lastSync;
  Timer? _timer;
  bool _reloadQueued = false;

  // ---------- start up ----------

  /// Encrypts this device's cached copies of lab files.
  FileVault? _vault;

  Future<void> boot() async {
    db.onChange = _queueReload;
    await sync.init();
    _vault = FileVault(await DeviceSecrets.dbKey());
    await _dropOldCache();
    await wipeOpenCopies();
    final idRaw = await db.local('identity');
    if (idRaw != null) identity = GoogleIdentity.fromJson(jsonDecode(idRaw) as Map<String, dynamic>);
    introSeen = !Platform.isAndroid || await db.local('intro_seen') == '1';
    guideSeen = await db.local('guide_seen') == '1';
    final jr = await db.local('join_requested');
    if (jr != null) joinRequestedAt = DateTime.tryParse(jr);
    final ls = await db.local('last_sync');
    if (ls != null) lastSync = DateTime.tryParse(ls);
    for (final t in (await db.local('hidden_tips') ?? '').split(',')) {
      if (t.isNotEmpty) hiddenTips.add(t);
    }
    await reload();
    await _decide();
    if (sync.connected && identity != null) unawaited(syncNow(quiet: true));
    _timer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (identity == null || !sync.hasPersonal) return;
      if (phase == Phase.needLab) {
        checkForRole();
        return;
      }
      if (!sync.connected) return;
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
    unawaited(wipeOpenCopies());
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
    // Each person sees what was sent to them in the role they have now. A
    // person whose role changed doesn't keep the old role's alerts.
    final myRole = me?.s('role') ?? '';
    notifications = (await db.all('notifications')).where((n) => n.s('user_id') == myId && (n.s('role').isEmpty || n.s('role') == myRole)).toList()
      ..sort((a, b) => b.i('at').compareTo(a.i('at')));
    if (phase == Phase.waiting || phase == Phase.ready) await _decide(notify: false);
    notifyListeners();
  }

  Future<void> _decide({bool notify = true}) async {
    Phase next;
    if (identity == null || !sync.hasPersonal) {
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

  /// Students and mentors submit their own samples and write their own
  /// articles.
  bool get ownsWork => isStudent || isMentor;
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

  /// Everyone on the status board: students, and mentors who have their own
  /// articles or samples.
  List<Rec> get boardPeople => [
    ...scholars,
    ...users.where((u) => u.s('role') == Role.mentor && (docs.any((d) => d.s('owner_id') == u.id) || samples.any((s) => s.s('owner_id') == u.id))),
  ];

  String get supervisorName {
    final s = users.where((u) => u.s('role') == Role.supervisor).toList();
    return s.isEmpty ? 'the supervisor' : nameOf(s.first.id);
  }

  String get labName => labSettings['lab_name']?.isNotEmpty == true ? labSettings['lab_name']! : BuildConfig.labName;

  // ---------- sign-in, lab connection, sign-out ----------

  ClientId? get clientId => GoogleAuth.clientId(lab: sync.lab);

  Future<void> markGuideSeen() async {
    guideSeen = true;
    await db.setLocal('guide_seen', '1');
  }

  Future<void> signIn() async {
    if (Platform.isAndroid) {
      await guard(() async {
        GoogleIdentity who;
        try {
          who = await AndroidGoogleSignIn.signIn();
          await sync.setPersonal({'kind': 'android'});
        } on AndroidSignInNotRegistered {
          // The phone's account picker needs the Android client in Google
          // Cloud. Without it, sign in through the browser instead, with the
          // same Google client the Windows app uses.
          final id = clientId;
          if (id == null) {
            throw StateError('Google does not recognise this copy of ChemTrace yet. Ask IT Support to add the Android app in Google Cloud.');
          }
          say('Finish signing in in the browser, then come back to ChemTrace.');
          final (w, creds) = await GoogleAuth.signIn(id);
          _needDrive(creds.scopes);
          who = w;
          await sync.setPersonal({'kind': 'oauth', 'credentials': credentialsJson(creds)});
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
    driveNotTicked = false;
    notifyListeners();
    await guard(() async {
      final (who, creds) = await GoogleAuth.signIn(id);
      _needDrive(creds.scopes);
      await sync.setPersonal({'kind': 'oauth', 'credentials': credentialsJson(creds)});
      await _setIdentity(who);
    });
  }

  Future<void> _setIdentity(GoogleIdentity who) async {
    identity = who;
    await db.setLocal('identity', jsonEncode(who.toJson()));
    await db.setLocal('user_email', who.email);
    await _findAccess();
    if (sync.connected) {
      await syncNow(quiet: true);
      await _ensureUser();
    }
    await reload();
    await _decide();
  }

  /// Google lets people untick Drive on the consent screen.
  void _needDrive(List<String> scopes) {
    if (!scopes.contains(drive.DriveApi.driveScope)) {
      driveNotTicked = true;
      throw StateError('ChemTrace needs your Google Drive to reach your lab folder. Sign in again and tick Google Drive on Google’s screen.');
    }
  }

  /// Finds how this computer reaches the lab with the person's own Google
  /// account. Staff find the lab key that IT shared with them; a student
  /// finds their own folder. Nobody else's data is shared with a student.
  Future<void> _findAccess() async {
    final who = identity;
    if (who == null || !sync.hasPersonal) return;
    if (sync.lab != null) {
      await _upgradeLabKey();
      return;
    }
    final (key, space) = await sync.withPersonal((api) async {
      for (final f in await DriveStore.findTagged(api, {DriveStore.kTag: 'labkey'})) {
        try {
          final j = jsonDecode(utf8.decode(await DriveStore(api, 'root').download(f.id!))) as Map<String, dynamic>;
          return (LabConnection.fromJson(j), null);
        } catch (_) {}
      }
      return (null, await _spaceIn(api, who.email));
    });
    if (key != null) {
      // Staff: this computer gets the whole lab.
      if (sync.space != null) await _forgetLabData();
      await sync.setLab(key);
      await sync.setSpace(null);
    } else if (space != null) {
      if (sync.space?.folderId != space.folderId) await _forgetLabData();
      await sync.setSpace(space);
    }
  }

  /// Staff computers: takes the lab key IT shared in Drive if it's newer than
  /// the one this computer has. Returns true if it changed.
  Future<bool> _refreshLabKey() async {
    final lab = sync.lab;
    if (lab == null || !sync.hasPersonal) return false;
    final last = int.tryParse(await db.local('key_checked') ?? '') ?? 0;
    if (AppDb.now() - last < const Duration(minutes: 30).inMilliseconds) return false;
    await db.setLocal('key_checked', '${AppDb.now()}');
    try {
      final key = await sync.withPersonal((api) async {
        for (final f in await DriveStore.findTagged(api, {DriveStore.kTag: 'labkey', 'lab': lab.folderId})) {
          return LabConnection.fromJson(jsonDecode(utf8.decode(await DriveStore(api, 'root').download(f.id!))) as Map<String, dynamic>);
        }
        return null;
      });
      if (key == null || key.credentials['refreshToken'] == lab.credentials['refreshToken']) return false;
      await sync.setLab(key);
      return true;
    } catch (_) {
      return false;
    }
  }

  int _spaceMisses = 0;

  Future<StudentSpace?> _lookForSpace() async {
    final who = identity;
    if (who == null) return null;
    return sync.withPersonal((api) => _spaceIn(api, who.email));
  }

  /// The student's own folder, as shared with their Google account. If
  /// there are several (older versions could make two), the oldest wins on
  /// every computer.
  Future<StudentSpace?> _spaceIn(drive.DriveApi api, String email) async {
    for (final f in await DriveStore.findTagged(api, {DriveStore.kTag: 'space', 'email': email.toLowerCase()})) {
      final props = f.appProperties ?? const {};
      final root = props['lab'] ?? '';
      final pub = await DriveStore.findTagged(api, {DriveStore.kTag: 'public', 'lab': root});
      if (pub.isEmpty) continue;
      return StudentSpace(folderId: f.id!, publicId: pub.first.id!, rootId: root, userId: props['uid'] ?? '');
    }
    return null;
  }

  /// Clears every lab row on this device, so it only holds what the person
  /// signing in may see.
  Future<void> _forgetLabData() async {
    await db.clearLabData();
    for (final k in ['last_pull', 'last_pull_students', 'backup_checked', 'sharing_checked']) {
      await db.setLocal(k, null);
    }
    await _clearCache();
  }

  /// A student signed in on a staff computer, or a staff member became a
  /// student: the lab key leaves this computer with everyone else's data.
  Future<bool> _dropLabKeyIfStudent() async {
    if (sync.lab == null || me == null || me!.s('role') != Role.student) return false;
    await sync.setLab(null);
    await _forgetLabData();
    me = null;
    await _findAccess();
    if (sync.connected) await syncNow(quiet: true);
    return true;
  }

  /// Older versions signed the lab storage account in with access to only
  /// the files ChemTrace made. When that account signs in again (with full
  /// Drive access), its new sign-in becomes the lab key and the old one is
  /// switched off, since join codes may have copied it to other computers.
  Future<void> _upgradeLabKey() async {
    final lab = sync.lab, p = sync.personal, who = identity;
    if (lab == null || p == null || who == null || !sync.labKeyNeedsUpgrade || p['kind'] != 'oauth') return;
    if (who.email.toLowerCase() != lab.accountEmail.toLowerCase()) return;
    await _adoptLabKey(Map<String, dynamic>.from(p['credentials'] as Map), personalToo: true);
  }

  Future<void> _adoptLabKey(Map<String, dynamic> creds, {required bool personalToo}) async {
    final lab = sync.lab!;
    if (!GoogleAuth.hasDriveScope(creds)) return;
    if (await db.local('old_key_revoked') != '1') {
      await GoogleAuth.revoke(lab.credentials);
      await db.setLocal('old_key_revoked', '1');
      // Switching off the old key can end the new sign-in too. Check it.
      final test = lab.copyWith(credentials: creds);
      try {
        await sync.withStore((store, api) => api.about.get($fields: 'user'), using: test);
      } catch (_) {
        if (personalToo) await sync.setPersonal(null);
        throw StateError('The old lab key is now switched off. Sign in once more with ${lab.accountEmail} to finish the privacy update.');
      }
    }
    await sync.setLab(lab.copyWith(credentials: creds));
    await sync.sharingChanged();
    await sync.log('warning', 'Lab key renewed with full Drive access by ${identity?.email}. The old key was switched off.');
  }

  /// IT console: sign the lab storage account in again to renew the lab key.
  Future<bool> renewLabKey() async {
    final lab = sync.lab, id = clientId;
    if (lab == null || id == null) return false;
    return guard(() async {
      // 1. Switch the current key off at Google. Every copy of it stops
      // working, including one kept by someone who was removed.
      bool off;
      try {
        off = await GoogleAuth.revokeNow(lab.credentials);
      } catch (_) {
        off = false;
      }
      if (!off) throw StateError('Google could not be reached to switch the old key off. Check the internet and try again.');
      // 2. A fresh key from a new sign-in. Only staff who are still in the
      // lab get it, through the shared staff folder.
      final (who, creds) = await GoogleAuth.connectStorage(id);
      if (who.email.toLowerCase() != lab.accountEmail.toLowerCase()) {
        throw StateError('That was ${who.email}. Sign in with the lab storage account, ${lab.accountEmail}, to finish renewing the key.');
      }
      final fresh = credentialsJson(creds);
      await sync.setLab(lab.copyWith(credentials: fresh));
      await db.setLocal('old_key_revoked', '1');
      // Switching the key off also signs out this computer if IT uses the
      // storage account here: carry on with the new sign-in.
      if (identity?.email.toLowerCase() == lab.accountEmail.toLowerCase()) {
        await sync.setPersonal({'kind': 'oauth', 'credentials': fresh});
      }
      await sync.sharingChanged();
      await sync.log('warning', 'Lab key renewed by ${identity?.email}. The old key was switched off on every computer.');
      await syncNow(quiet: true);
      say('Lab key renewed. The old key no longer works anywhere. Staff computers pick up the new one by themselves.');
    });
  }

  Future<void> _ensureUser() async {
    final who = identity;
    // Only staff computers can add people. A student's own row comes from
    // their folder.
    if (who == null || !sync.isStaffDevice) return;
    final existing = userByEmail(who.email);
    if (existing == null) {
      await db.save('users', {
        'id': userIdFor(who.email),
        'email': who.email,
        'name': who.name,
        'role': Role.pending,
        'state': 'active',
        'device': deviceName,
        'joined_at': AppDb.now(),
      });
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
    if (!sync.connected) await guard(_findAccess);
    await syncNow(quiet: true);
    await _ensureUser();
    await reload();
    await _decide();
  }

  Future<void> signOut() async {
    if (Platform.isAndroid) await AndroidGoogleSignIn.signOut();
    // A student's computer forgets their data, so the next person to sign in
    // on it can't see it. Staff computers keep the lab.
    if (!sync.isStaffDevice) {
      await sync.setSpace(null);
      await _forgetLabData();
    }
    await sync.setPersonal(null);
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
      if (sync.connected) throw StateError('This computer is already connected to a lab, so ChemTrace won’t set up another one.');
      String folderId;
      var folderName = existingFolderName ?? BuildConfig.defaultFolderName;
      if (existingFolderId == null) {
        final tmp = _tmpConnection(who, creds, 'root');
        folderId = await sync.withStore((s, api) => DriveStore.createRoot(api, folderName), using: tmp);
      } else {
        folderId = existingFolderId;
      }
      await sync.setLab(_tmpConnection(who, creds, folderId, folderName));
      await sync.setPersonal({'kind': 'oauth', 'credentials': creds});
      await sync.setSpace(null);
      await db.setLocal('old_key_revoked', '1');
      await db.setLocal('last_pull', null);
      identity = who;
      await db.setLocal('identity', jsonEncode(who.toJson()));
      await db.setLocal('user_email', who.email);
      await syncNow(quiet: true);
      await reload();

      final existing = userByEmail(who.email);
      await db.save('users', {
        'id': existing?.id ?? userIdFor(who.email),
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
      if (labSettings['lab_code'] == null) await _setSetting('lab_code', LabCode.make());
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
    if (await _dropLabKeyIfStudent()) return;
    syncing = true;
    notifyListeners();
    var again = false;
    try {
      await sync.sync();
      syncError = null;
      lastSync = DateTime.now();
      again = await mergeDuplicateUsers() > 0;
      if (sync.isStaffDevice && isItAccount && labCode == null) {
        await makeLabCode(quiet: true);
        again = true;
      }
      if (!quiet) say('Synced with the lab Google Drive.');
    } on SpaceGone {
      // Google answered "not found" for the student's folder. Right after a
      // folder is shared Google can say that for a while, so only give up on
      // it when it can't be found any more, several times in a row.
      syncing = false;
      final old = sync.space;
      StudentSpace? now;
      try {
        now = await _lookForSpace();
      } catch (_) {
        now = old; // offline or similar: keep what we have
      }
      if (now != null && now.folderId == old?.folderId) {
        syncError = 'Your lab folder isn’t ready yet. ChemTrace tries again in a moment.';
        notifyListeners();
        return;
      }
      _spaceMisses = now == null ? _spaceMisses + 1 : 0;
      if (now == null && _spaceMisses < 3) {
        syncError = 'Can’t reach your lab folder right now. ChemTrace tries again in a moment.';
        notifyListeners();
        return;
      }
      // Moved to a new folder, or access was really taken away.
      _spaceMisses = 0;
      await _forgetLabData();
      await sync.setSpace(now);
      await reload();
      await _decide();
      if (sync.connected) unawaited(syncNow(quiet: true));
      return;
    } catch (e) {
      syncError = e is StateError ? e.message : 'Could not reach the lab Google Drive. Your changes are saved on this computer and will sync later.';
      // The lab key may have been renewed by IT: fetch the new one.
      if (sync.isStaffDevice && await _refreshLabKey()) {
        syncing = false;
        notifyListeners();
        return syncNow(quiet: quiet);
      }
      if (!quiet) say(syncError!);
    } finally {
      syncing = false;
      await reload();
    }
    if (again) unawaited(syncNow(quiet: true));
    if (sync.labKeyNeedsUpgrade) unawaited(_refreshLabKey());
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

  Future<void> notifyUser(String userId, String icon, String title, String body, String go, {String ref = ''}) async {
    // Nobody needs telling about what they did themselves.
    if (userId == me?.id) return;
    final role = users.where((u) => u.id == userId).firstOrNull?.s('role') ?? '';
    await db.save('notifications', {'user_id': userId, 'role': role, 'icon': icon, 'title': plain(title), 'body': plain(body), 'go': go, 'ref': ref, 'at': AppDb.now(), 'read': 0});
  }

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

  /// Removes every notification this person can see, on all their computers.
  Future<void> clearNotifications() async {
    for (final n in notifications) {
      await db.wipe('notifications', n.id);
    }
    await reload();
    say('Notifications cleared.');
  }

  /// IT console: every notification in the lab, newest first.
  Future<List<Rec>> allNotifications() async => (await db.all('notifications'))..sort((a, b) => b.i('at').compareTo(a.i('at')));

  /// IT console: removes the given notifications for everyone.
  Future<void> wipeNotifications(Iterable<Rec> list) async {
    for (final n in list) {
      await db.wipe('notifications', n.id);
    }
    await reload();
    say('Notifications removed.');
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

  /// Uploads a file to the lab Drive and returns its reference. [owner] is
  /// the student the file belongs to: it also goes in their own folder.
  Future<Map<String, dynamic>> storeFile(String kind, PickedFile f, {String? owner}) async {
    final key = await sync.putBlob(kind, f.name, f.bytes, owner: owner);
    // Keep an encrypted copy here so this computer can open it straight away.
    await _cachePut(key, f.bytes);
    return {'k': key, 'n': f.name, 's': f.size, 'at': AppDb.now(), 'by': me?.id ?? ''};
  }

  Future<Directory> _cacheDir() async => Directory(p.join((await getApplicationSupportDirectory()).path, 'cache'));

  Future<String> _cachePath(String key) async => p.join((await _cacheDir()).path, '${key.replaceAll('/', Platform.pathSeparator)}.ct');

  Future<void> _cachePut(String key, List<int> bytes) async {
    final vault = _vault;
    if (vault == null) return;
    final f = File(await _cachePath(key));
    await f.create(recursive: true);
    await f.writeAsBytes(await vault.seal(bytes));
  }

  /// A stored file's bytes, from the encrypted cache or the lab Drive.
  Future<List<int>> _blob(String key, String name) async {
    final f = File(await _cachePath(key));
    if (await f.exists() && _vault != null) {
      final plain = await _vault!.open(await f.readAsBytes());
      if (plain != null) return plain;
    }
    say('Downloading $name…');
    final bytes = await sync.getBlob(key);
    await _cachePut(key, bytes);
    return bytes;
  }

  Future<void> _clearCache() async {
    try {
      final dir = await _cacheDir();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// Versions before 1.1 cached files unencrypted in "files".
  Future<void> _dropOldCache() async {
    try {
      final old = Directory(p.join((await getApplicationSupportDirectory()).path, 'files'));
      if (await old.exists()) await old.delete(recursive: true);
    } catch (_) {}
  }

  /// Downloads (if needed) and opens a stored file.
  Future<void> openFile(Map<String, dynamic> ref) async {
    await guard(() async {
      final key = ref['k'] as String;
      final bytes = await _blob(key, ref['n'] as String);
      // Word or a PDF reader needs a readable file: a hidden temporary copy
      // that ChemTrace wipes when it closes (and at the next start).
      final out = await _openCopyPath(ref['n'] as String);
      await File(out).writeAsBytes(bytes);
      await _open(out);
    });
  }

  Future<Directory> _openDir() async => Directory(p.join((await getTemporaryDirectory()).path, 'ChemTrace-open'));

  Future<String> _openCopyPath(String name) async {
    final dir = Directory(p.join((await _openDir()).path, '${AppDb.now()}'));
    await dir.create(recursive: true);
    return p.join(dir.path, name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_'));
  }

  /// Deletes the temporary copies of opened files. A file still open in
  /// another app can't be deleted yet; it goes next time.
  Future<void> wipeOpenCopies() async {
    try {
      final dir = await _openDir();
      if (!await dir.exists()) return;
      await for (final e in dir.list(recursive: true)) {
        if (e is File) {
          try {
            final bytes = await e.length();
            // Overwrite before deleting, so the plain copy doesn't linger.
            await e.writeAsBytes(List.filled(bytes, 0), flush: true);
            await e.delete();
          } catch (_) {}
        }
      }
      await for (final e in dir.list()) {
        try {
          await e.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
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
        final bytes = await _blob(ref['k'] as String, ref['n'] as String);
        await File(p.join(base, ref['n'] as String)).writeAsBytes(bytes);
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
        att[e.key] = await storeFile('attachments', e.value, owner: me?.id);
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
    say(s.s('owner_id') == me?.id ? 'Sent.' : 'Sent. ${nameOf(s.s('owner_id'))} has been notified.');
    unawaited(syncNow(quiet: true));
  }

  Future<bool> uploadResults(Rec t, List<PickedFile> files) async {
    final s = sample(t.s('sample_id'));
    return guard(() async {
      final refs = <Map<String, dynamic>>[];
      for (final f in files) {
        refs.add(await storeFile('results', f, owner: s?.s('owner_id')));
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
      final ref = await storeFile('results', f, owner: s?.s('owner_id'))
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
      final ref = file == null ? null : await storeFile('docs', file, owner: me?.id);
      id = await _createDoc(title.trim().isEmpty ? 'New research article' : title.trim(), kind, journal.trim(), ref);
    });
    if (ok) {
      say('Started. Now attach the samples it uses.');
      go('doc', id);
    }
  }

  Future<void> uploadVersion(Rec d, PickedFile f) async {
    await guard(() async {
      final ref = await storeFile('docs', f, owner: d.s('owner_id'));
      final versions = d.list('versions_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList()..add({...ref, 'note': 'Newer version'});
      await db.save('docs', {'id': d.id, 'versions_json': versions});
      await notifyRole(Role.supervisor, 'upload', '${nameOf(d.s('owner_id'))} uploaded version ${versions.length}', d.s('title'), 'doc', ref: d.id);
      say('Version ${versions.length} uploaded. Older versions stay in the list.');
    });
  }

  /// Supervisor / IT: deletes an older version of a thesis or article file
  /// for good (the newest one always stays).
  Future<bool> deleteOldVersion(Rec d, int index) async {
    if (!isAdmin) return false;
    return guard(() async {
      final versions = d.list('versions_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      if (index < 0 || index >= versions.length - 1) throw StateError('The newest version can’t be deleted.');
      final v = versions.removeAt(index);
      await db.save('docs', {'id': d.id, 'versions_json': versions});
      await sync.log('warning', 'Old version ${v['n']} of "${d.s('title')}" deleted by ${identity?.email}');
      await syncNow(quiet: true);
      final key = v['k'];
      if (key is String) await _deleteBlobs([key]);
      say('Deleted ${v['n']}.');
    });
  }

  /// The student (or a supervisor) changes a thesis or article title, as
  /// often as needed. Status requests about it follow the new title.
  Future<bool> renameDoc(Rec d, String title) async {
    final t = title.trim();
    if (t.isEmpty) {
      say('Type a title.');
      return false;
    }
    if (!(isAdmin || d.s('owner_id') == me?.id)) return false;
    final old = d.s('title');
    if (t == old) return true;
    return guard(() async {
      await db.save('docs', {'id': d.id, 'title': t});
      for (final q in requests.where((q) => q.s('scholar_id') == d.s('owner_id') && q.s('item') == old)) {
        await db.save('status_requests', {'id': q.id, 'item': t});
      }
      if (!isAdmin) {
        await notifyRole(Role.supervisor, 'board', '${nameOf(d.s('owner_id'))} renamed "$old"', t, 'doc', ref: d.id);
      }
      say('Title changed.');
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
      final ref = marked == null ? null : await storeFile('reviews', marked, owner: d.s('owner_id'));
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
      final ref = await storeFile('plagiarism', f, owner: d.s('owner_id'));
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
      'id': existing?.id ?? userIdFor(e),
      'email': e,
      'name': name.trim(),
      'degree': degree,
      'role': role,
      'state': 'active',
      'joined_at': existing?.i('joined_at') ?? AppDb.now(),
    });
    say('${name.trim().isEmpty ? e : name.trim()} can now sign in as ${Role.label(role)}.');
    await sync.sharingChanged();
    unawaited(syncNow(quiet: true));
  }

  Future<void> setRole(Rec u, String role) async {
    await db.save('users', {'id': u.id, 'role': role});
    if (role != Role.declined) {
      await notifyUser(u.id, 'users', 'You are now ${Role.label(role)}', 'ChemTrace is ready to use.', 'home');
    }
    say(role == Role.declined ? '${nameOf(u.id)} was turned away.' : '${nameOf(u.id)} is now ${Role.label(role)}.');
    await sync.sharingChanged();
    unawaited(syncNow(quiet: true));
  }

  Future<void> setUser(Rec u, Map<String, Object?> patch) async {
    await db.save('users', {'id': u.id, ...patch});
    if (patch.containsKey('email') || patch.containsKey('state') || patch.containsKey('role')) await sync.sharingChanged();
  }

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

  /// The short lab code people type to ask to join. It works until IT
  /// changes it.
  String? get labCode => labSettings['lab_code']?.isNotEmpty == true ? labSettings['lab_code'] : null;

  Future<void> makeLabCode({bool quiet = false}) async {
    await _setSetting('lab_code', LabCode.make());
    await sync.log('warning', 'Lab code ${quiet ? 'made' : 'changed'} by ${identity?.email}');
    if (!quiet) say('New lab code made. The old one no longer works.');
    unawaited(syncNow(quiet: true));
  }

  /// When this computer sent a join request (null if never).
  DateTime? joinRequestedAt;

  /// Someone not in ChemTrace yet types the lab code to ask to join.
  Future<bool> requestToJoin(String code) async {
    final c = code.trim();
    if (c.startsWith('CT1-')) return useJoinCode(c);
    if (!LabCode.looksLike(c)) {
      say('A lab code has 8 letters and numbers, like 5Ar8-34A8.');
      return false;
    }
    final who = identity;
    if (who == null) return false;
    return guard(() async {
      await sync.requestToJoin(who.email, who.name, c);
      joinRequestedAt = DateTime.now();
      await db.setLocal('join_requested', joinRequestedAt!.toIso8601String());
      notifyListeners();
      say('Request sent. IT Support will give you a role, and this screen opens ChemTrace by itself.');
    });
  }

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
      // Students' folders stay with the old folder: take them back. New
      // ones are made in the new folder at the next sync.
      await sync.withStore((store, api) => sync.unshareAll(store));
      await sync.setLab(old.copyWith(folderId: newId, folderName: name));
      sync.spaces = {};
      await sync.sharingChanged();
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
    for (final k in keys) {
      try {
        await sync.deleteBlobEverywhere(k);
      } catch (_) {}
      try {
        final f = File(await _cachePath(k));
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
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
    // The record keeps no email once deleted, so remember it on this
    // computer until their Drive access is taken away.
    await sync.revokeLater(u.s('email'));
    final keysOfRefs = <String>{};
    for (final s in (await db.all('samples')).where((s) => s.s('owner_id') == u.id)) {
      keysOfRefs.add(s.id);
      await _purgeSample(s, keys);
    }
    for (final d in (await db.all('docs')).where((d) => d.s('owner_id') == u.id)) {
      keysOfRefs.add(d.id);
      await _purgeDoc(d, keys);
    }
    await db.wipe('statuses', u.id);
    for (final q in (await db.all('status_requests')).where((q) => q.s('scholar_id') == u.id || q.s('from_id') == u.id)) {
      await db.wipe('status_requests', q.id);
    }
    // Their notifications, and everyone else's notifications about them
    // ("waiting for a role", "new sample from …").
    final email = u.s('email').toLowerCase();
    final name = u.s('name').trim();
    final gone = {...keysOfRefs, u.id};
    bool about(Rec n) {
      final t = '${n.s('title')} ${n.s('body')}';
      return gone.contains(n.s('ref')) || (email.isNotEmpty && t.toLowerCase().contains(email)) || (name.length >= 3 && t.contains(name));
    }
    for (final n in (await db.all('notifications')).where((n) => n.s('user_id') == u.id || about(n))) {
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
          await sync.sharingChanged();
        default:
          await db.wipe(table, id);
      }
      await sync.log('warning', 'Deleted for good by ${identity?.email}: $label');
      await syncNow(quiet: true);
      await _deleteBlobs(keys);
      final staff = table == 'users' && (row.s('role') == Role.supervisor || row.s('role') == Role.mentor);
      say(staff ? 'Deleted for good: $label. They were staff: renew the lab key (IT console › Lab code and key) to cut off their computer.' : 'Deleted for good: $label.');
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
          // Copies in students' own folders (files a student uploaded
          // themselves can only be taken out of the folder).
          for (final e in sync.spaces.entries) {
            if (e.key == 'key' || e.key == 'public') continue;
            final space = DriveStore(api, e.value['folder']!);
            for (final k in kBlobKinds) {
              try {
                await space.emptyFolder('files/$k');
              } catch (_) {}
            }
          }
          if (backups) await store.emptyFolder('Backups');
          // Today's backup now matches the empty lab.
          await store.writeBackup(await sync.backupPayload());
        });
      } catch (e) {
        driveOk = false;
        await sync.log('error', 'Reset could not clear the lab Drive: $e');
      }
      await _clearCache();
      await sync.sharingChanged();
      await sync.log('warning', 'Lab reset by ${identity?.email} (people: $people, tests and labs: $lists, backups: $backups)');
      await syncNow(quiet: true);
      say(
        driveOk
            ? 'The lab was reset. Every computer gets the empty lab at its next sync.'
            : 'The lab data was reset, but the files in the lab Drive could not be removed. Check the internet and reset again.',
      );
    });
  }

  // ---------- one record per Google email ----------

  /// Merges records that share a Google email (made by two computers
  /// before they synced, by older versions, or by changing an email to one
  /// that was already in use). The record with the most work keeps its id;
  /// samples, documents, status, requests and notifications of the others
  /// move to it, and the others are deleted. Staff computers only.
  Future<int> mergeDuplicateUsers() async {
    if (!sync.isStaffDevice) return 0;
    final all = await db.all('users');
    final byEmail = <String, List<Rec>>{};
    for (final u in all) {
      final e = u.s('email').trim().toLowerCase();
      if (e.isNotEmpty) (byEmail[e] ??= []).add(u);
    }
    var merged = 0;
    for (final group in byEmail.values.where((g) => g.length > 1)) {
      final samplesAll = await db.all('samples');
      final docsAll = await db.all('docs');
      final reqAll = await db.all('status_requests');
      final notesAll = await db.all('notifications');
      int work(Rec u) =>
          samplesAll.where((x) => x.s('owner_id') == u.id).length +
          docsAll.where((x) => x.s('owner_id') == u.id).length +
          reqAll.where((x) => x.s('scholar_id') == u.id).length;
      group.sort((a, b) {
        final w = work(b).compareTo(work(a));
        return w != 0 ? w : a.i('joined_at').compareTo(b.i('joined_at'));
      });
      final keep = group.first;
      final others = group.skip(1).toList();
      // The role someone was given wins over IT (kept separately, by the
      // IT email) and over waiting / turned away; the latest one counts.
      int rank(String r) => Role.assignable.contains(r) ? 3 : (r == Role.it ? 2 : 1);
      final byRole = [...group]..sort((a, b) {
        final r = rank(b.s('role')).compareTo(rank(a.s('role')));
        return r != 0 ? r : b.i('updated_at').compareTo(a.i('updated_at'));
      });
      String pick(String col) => [keep, ...others].map((u) => u.s(col)).firstWhere((v) => v.isNotEmpty && v != 'Anonymous', orElse: () => keep.s(col));
      await db.save('users', {
        'id': keep.id,
        'role': byRole.first.s('role'),
        'name': pick('name'),
        'degree': pick('degree'),
        'state': group.any((u) => u.s('state') != 'disabled') ? 'active' : 'disabled',
        'joined_at': group.map((u) => u.i('joined_at')).where((t) => t > 0).fold<int>(keep.i('joined_at'), (a, b) => a == 0 || b < a ? b : a),
      });
      for (final o in others) {
        for (final x in samplesAll.where((x) => x.s('owner_id') == o.id)) {
          await db.save('samples', {'id': x.id, 'owner_id': keep.id});
        }
        for (final x in docsAll.where((x) => x.s('owner_id') == o.id)) {
          await db.save('docs', {'id': x.id, 'owner_id': keep.id});
        }
        for (final x in reqAll) {
          if (x.s('scholar_id') == o.id) await db.save('status_requests', {'id': x.id, 'scholar_id': keep.id});
          if (x.s('from_id') == o.id) await db.save('status_requests', {'id': x.id, 'from_id': keep.id});
        }
        for (final x in notesAll.where((x) => x.s('user_id') == o.id)) {
          await db.save('notifications', {'id': x.id, 'user_id': keep.id});
        }
        final st = await db.byId('statuses', o.id);
        if (st != null && st['deleted'] == 0) {
          if (await db.byId('statuses', keep.id) == null) await db.save('statuses', {'id': keep.id, 'text': st['text'], 'at': st['at']});
          await db.wipe('statuses', o.id);
        }
        await db.wipe('users', o.id);
        merged++;
      }
      await sync.log('warning', 'Merged ${others.length + 1} records for ${keep.s('email')} into one');
    }
    if (merged > 0) await sync.sharingChanged();
    return merged;
  }

  Future<void> fixRecord(String table, String id, Map<String, Object?> patch, String reason) async {
    await db.save(table, {'id': id, ...patch});
    if (table == 'users') await sync.sharingChanged();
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
