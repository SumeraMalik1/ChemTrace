import 'package:chemtrace/core/db.dart';
import 'package:chemtrace/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('deleting a person removes everything they made, everywhere', () async {
    final app = await seededApp(Role.it);
    final shanza = app.users.firstWhere((u) => u.s('email') == 'shanza@example.com');
    expect(app.samples.where((s) => s.s('owner_id') == shanza.id), isNotEmpty);
    expect(await app.deleteForGood('users', shanza.id), isTrue);
    await app.reload();
    expect(app.users.any((u) => u.id == shanza.id), isFalse);
    expect(app.samples.any((s) => s.s('owner_id') == shanza.id), isFalse);
    expect(app.docs.any((d) => d.s('owner_id') == shanza.id), isFalse);
    expect(app.statusOf(shanza.id), isNull);
    // Only a cleared marker is left, and it will be sent to other devices.
    final row = (await app.db.byId('users', shanza.id))!;
    expect(row['deleted'], 1);
    expect(row['email'], isNull);
    final dirty = await app.db.dirtyRows();
    expect(dirty['users']!.any((r) => r['id'] == shanza.id), isTrue);

    // Another device that had the old row clears it too.
    final other = await AppDb.open(path: tempDbPath());
    await other.merge({
      'users': [
        {'id': shanza.id, 'email': 'shanza@example.com', 'name': 'Shanza', 'updated_at': 1, 'deleted': 0},
      ],
    });
    await other.merge(dirty);
    final there = (await other.byId('users', shanza.id))!;
    expect(there['deleted'], 1);
    expect(there['email'], isNull);
  });

  test('the IT account cannot be deleted', () async {
    final app = await seededApp(Role.it);
    final it = app.users.firstWhere((u) => u.s('role') == Role.it);
    expect(await app.deleteForGood('users', it.id), isFalse);
    await app.reload();
    expect(app.users.any((u) => u.id == it.id), isTrue);
  });

  test('deleting a sample unlinks it from theses and articles', () async {
    final app = await seededApp(Role.it);
    final s = app.samples.first;
    await app.deleteForGood('samples', s.id);
    await app.reload();
    expect(app.sample(s.id), isNull);
    expect(app.tests.any((t) => t.s('sample_id') == s.id), isFalse);
    expect(app.docs.any((d) => d.list('sample_ids_json').contains(s.id)), isFalse);
  });

  test('resetting the lab clears the work and keeps IT, people and lists as asked', () async {
    final app = await seededApp(Role.it);
    final nUsers = app.users.length;
    await app.resetLab(people: false, lists: false, backups: false);
    await app.reload();
    expect(app.samples, isEmpty);
    expect(app.tests, isEmpty);
    expect(app.docs, isEmpty);
    expect(app.statuses, isEmpty);
    expect(app.requests, isEmpty);
    expect(app.users.length, nUsers);
    expect(app.catalog, isNotEmpty);

    await app.resetLab(people: true, lists: true, backups: false);
    await app.reload();
    expect(app.users.map((u) => u.s('role')), [Role.it]);
    expect(app.catalog, isEmpty);
    expect(app.labs, isEmpty);
  });
}
