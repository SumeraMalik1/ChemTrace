import 'package:chemtrace/core/config.dart';
import 'package:chemtrace/core/db.dart';
import 'package:chemtrace/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('lab codes are short and forgiving to type', () {
    final code = LabCode.make();
    expect(code, matches(RegExp(r'^[A-Za-z2-9]{4}-[A-Za-z2-9]{4}$')));
    expect(code, isNot(contains(RegExp(r'[01OIl]'))));
    expect(LabCode.same('5Ar8-34A8', '5ar834a8'), isTrue);
    expect(LabCode.same(' 5AR8 34A8 ', '5Ar8-34A8'), isTrue);
    expect(LabCode.same('5Ar8-34A9', '5Ar8-34A8'), isFalse);
    expect(LabCode.same('', ''), isFalse);
    expect(LabCode.looksLike('5Ar8-34A8'), isTrue);
    expect(LabCode.looksLike('CT1-abc'), isFalse);
  });

  test('the same email always gets the same record id', () {
    expect(userIdFor('Tahir@Gmail.com '), userIdFor('tahir@gmail.com'));
    expect(userIdFor('a@x.com'), isNot(userIdFor('b@x.com')));
  });

  test('two records for one Google email become one', () async {
    final app = await seededApp(Role.it);
    final db = app.db;
    // A student added twice, each with some work.
    final a = await db.save('users', {'email': 'tahir@x.com', 'name': 'Anonymous', 'role': Role.student, 'state': 'active', 'joined_at': 100});
    final b = await db.save('users', {'email': 'Tahir@x.com', 'name': 'Tahir Zia', 'role': Role.student, 'state': 'active', 'joined_at': 200});
    final s1 = await db.save('samples', {'owner_id': a, 'compound': 'One'});
    final s2 = await db.save('samples', {'owner_id': b, 'compound': 'Two'});
    final s3 = await db.save('samples', {'owner_id': b, 'compound': 'Three'});
    await db.save('statuses', {'id': a, 'text': 'Working'});
    // IT also given a role on a second record.
    final it = app.userByEmail('it@example.com')!;
    await db.save('users', {'email': 'it@example.com', 'name': 'Lab IT', 'role': Role.supervisor, 'state': 'active', 'joined_at': it.i('joined_at') + 5});
    await app.reload();

    final merged = await app.mergeDuplicateUsers();
    await app.reload();
    expect(merged, 2);

    final tahir = app.users.where((u) => u.s('email').toLowerCase() == 'tahir@x.com').toList();
    expect(tahir, hasLength(1));
    expect(tahir.single.id, b, reason: 'the record with the most work keeps its id');
    expect(tahir.single.s('name'), 'Tahir Zia');
    expect(tahir.single.s('role'), Role.student);
    for (final s in [s1, s2, s3]) {
      expect(app.sample(s)!.s('owner_id'), b);
    }
    expect((await db.byId('statuses', b))!['text'], 'Working');

    final its = app.users.where((u) => u.s('email') == 'it@example.com').toList();
    expect(its, hasLength(1));
    expect(its.single.s('role'), Role.supervisor, reason: 'the role given wins; IT access stays with the IT email');
    expect(app.labSettings['it_email'], 'it@example.com');

    // Nothing left to merge.
    expect(await app.mergeDuplicateUsers(), 0);
  });

  test('a student computer never merges records', () async {
    final app = await seededApp(Role.student);
    await app.db.save('users', {'email': 'shanza@example.com', 'name': 'Copy', 'role': Role.student});
    await app.reload();
    expect(await app.mergeDuplicateUsers(), 0);
  });
}
