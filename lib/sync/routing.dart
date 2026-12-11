import '../core/db.dart';
import '../core/models.dart';

/// Where a row goes, besides the staff-only lab folder.
const kPublic = 'public';

const kStaffRoles = {Role.supervisor, Role.mentor, Role.it};

/// Decides which student folders (and the shared public folder) a row is
/// copied to when a staff computer pushes it. Students only ever receive
/// their own rows; tests, labs and staff names go to everyone.
class Routes {
  Routes({required this.spaces, required this.sampleOwner});

  /// Students who have their own folder.
  final Set<String> spaces;

  /// Sample id → the student who owns it (deleted samples included).
  final Map<String, String> sampleOwner;

  static Future<Routes> load(AppDb db, Set<String> spaces) async {
    final owners = <String, String>{};
    for (final r in await db.db.query('samples', columns: ['id', 'owner_id'])) {
      owners[r['id'] as String] = (r['owner_id'] as String?) ?? '';
    }
    return Routes(spaces: spaces, sampleOwner: owners);
  }

  Set<String> targets(String table, Rec r) {
    String? owner;
    switch (table) {
      case 'users':
        final out = <String>{};
        if (kStaffRoles.contains(r.s('role'))) out.add(kPublic);
        if (spaces.contains(r.id)) out.add(r.id);
        return out;
      case 'catalog':
      case 'labs':
        return {kPublic};
      case 'samples':
      case 'docs':
        owner = r.s('owner_id');
      case 'tests':
        owner = sampleOwner[r.s('sample_id')];
      case 'statuses':
        owner = r.id;
      case 'status_requests':
        owner = r.s('scholar_id');
      case 'notifications':
        owner = r.s('user_id');
      default:
        return const {};
    }
    return owner != null && spaces.contains(owner) ? {owner} : const {};
  }

  /// Splits pushed rows by destination folder.
  Map<String, Map<String, List<Rec>>> split(Map<String, List<Rec>> rows) {
    final out = <String, Map<String, List<Rec>>>{};
    // Samples first, so tests of a new sample find their owner.
    for (final s in rows['samples'] ?? const <Rec>[]) {
      sampleOwner[s.id] = s.s('owner_id');
    }
    for (final e in rows.entries) {
      for (final r in e.value) {
        for (final t in targets(e.key, r)) {
          ((out[t] ??= {})[e.key] ??= []).add(r);
        }
      }
    }
    return out;
  }
}

/// Rows that arrived from a student's own folder. A student's computer may
/// only change that student's own work, so anything else is dropped: a
/// student cannot give themselves a role, change lab settings, or touch
/// another student's data.
///
/// [local] returns the row as this computer has it (or null).
Future<Map<String, List<Rec>>> rowsFromStudent(String uid, Map<String, dynamic> tables, Future<Rec?> Function(String table, String id) local) async {
  final out = <String, List<Rec>>{};
  final mySamples = <String>{};
  Future<bool> ownSample(String id) async {
    if (mySamples.contains(id)) return true;
    final s = await local('samples', id);
    return s != null && s.s('owner_id') == uid;
  }

  for (final table in kSyncedTables) {
    for (final raw in (tables[table] as List?) ?? const []) {
      final r = Map<String, Object?>.from(raw as Map);
      final id = r['id'] as String?;
      if (id == null) continue;
      final mine = await local(table, id);
      bool ok;
      switch (table) {
        case 'users':
          ok = id == uid && mine != null;
          if (ok) {
            // Role and access stay as staff set them.
            r['role'] = mine['role'];
            r['state'] = mine['state'];
            r['email'] = mine['email'];
          }
        case 'samples':
        case 'docs':
          ok = r.s('owner_id') == uid && (mine == null || mine.s('owner_id') == uid);
          if (ok && table == 'samples') mySamples.add(id);
        case 'tests':
          ok = await ownSample(r.s('sample_id')) && (mine == null || await ownSample(mine.s('sample_id')));
        case 'statuses':
          ok = id == uid;
        case 'status_requests':
          ok = r.s('scholar_id') == uid && (mine == null || mine.s('scholar_id') == uid);
        case 'notifications':
          // New notifications for staff ("sample submitted"), or the
          // student's own ones (marked as read). Never to other students.
          if (mine == null) {
            final to = await local('users', r.s('user_id'));
            ok = r.s('user_id') == uid || (to != null && kStaffRoles.contains(to.s('role')));
          } else {
            ok = mine.s('user_id') == uid && r.s('user_id') == uid;
          }
        case 'devices':
        case 'logs':
          ok = mine == null;
        default:
          ok = false;
      }
      if (ok) (out[table] ??= []).add(r);
    }
  }
  return out;
}
