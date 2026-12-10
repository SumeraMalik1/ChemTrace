import 'dart:io';

import 'package:chemtrace/core/db.dart';
import 'package:chemtrace/core/models.dart';
import 'package:chemtrace/core/secrets.dart';
import 'package:chemtrace/sync/routing.dart';
import 'package:chemtrace/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'seed.dart';

void main() {
  group('local data is encrypted', () {
    test('the database file can only be read with the device key', () async {
      final path = tempDbPath();
      final db = await AppDb.open(path: path, key: 'aaaa1111');
      await db.save('samples', {'compound': 'SECRET-COMPOUND-42'});
      await db.db.close();
      final bytes = await File(path).readAsBytes();
      expect(String.fromCharCodes(bytes.take(15)), isNot('SQLite format 3'));
      expect(String.fromCharCodes(bytes).contains('SECRET-COMPOUND-42'), isFalse);

      final again = await AppDb.open(path: path, key: 'aaaa1111');
      expect((await again.all('samples')).single.s('compound'), 'SECRET-COMPOUND-42');
      await again.db.close();

      // Without the key the data can't be read; ChemTrace starts empty and
      // gets everything back from the lab Drive.
      final other = await AppDb.open(path: path, key: 'bbbb2222');
      expect(await other.all('samples'), isEmpty);
      await other.db.close();
    });

    test('an unencrypted database from an older version is encrypted in place', () async {
      final path = tempDbPath();
      sqfliteFfiInit();
      final plain = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          singleInstance: false,
          onCreate: (d, v) => d.execute('CREATE TABLE local(key TEXT PRIMARY KEY, value TEXT)'),
        ),
      );
      await plain.insert('local', {'key': 'identity', 'value': 'old-plain-value'});
      await plain.close();
      expect(String.fromCharCodes((await File(path).readAsBytes()).take(15)), 'SQLite format 3');

      final db = await AppDb.open(path: path, key: 'cccc3333');
      expect(await db.local('identity'), 'old-plain-value');
      await db.db.close();
      expect(String.fromCharCodes((await File(path).readAsBytes()).take(15)), isNot('SQLite format 3'));
    });

    test('cached files are sealed with the device key', () async {
      final v = FileVault('k1');
      final sealed = await v.seal('results'.codeUnits);
      expect(String.fromCharCodes(sealed).contains('results'), isFalse);
      expect(String.fromCharCodes((await v.open(sealed))!), 'results');
      expect(await FileVault('k2').open(sealed), isNull);
      expect(await v.open('plain file'.codeUnits), isNull);
    });
  });

  group('students only receive their own rows', () {
    late AppDb db;
    late String shanza, ayesha, sup;
    setUp(() async {
      db = await AppDb.open(path: tempDbPath());
      shanza = await db.save('users', {'email': 's@x.com', 'name': 'Shanza', 'role': Role.student});
      ayesha = await db.save('users', {'email': 'a@x.com', 'name': 'Ayesha', 'role': Role.student});
      sup = await db.save('users', {'email': 'sup@x.com', 'name': 'Dr Sup', 'role': Role.supervisor});
    });

    test('rows are split by student', () async {
      final s1 = await db.save('samples', {'owner_id': shanza, 'compound': 'A'});
      final s2 = await db.save('samples', {'owner_id': ayesha, 'compound': 'B'});
      await db.save('tests', {'sample_id': s1, 'tech': 'XRD'});
      await db.save('tests', {'sample_id': s2, 'tech': 'SEM'});
      await db.save('docs', {'owner_id': ayesha, 'title': 'Thesis'});
      await db.save('catalog', {'name': 'XRD'});
      await db.save('lab_settings', {'id': 'it_code', 'value': 'hash'});
      await db.save('notifications', {'user_id': shanza, 'title': 'Results'});
      await db.save('notifications', {'user_id': sup, 'title': 'New sample'});
      await db.save('statuses', {'id': ayesha, 'text': 'Writing'});

      final routes = await Routes.load(db, {shanza, ayesha});
      final out = routes.split(await db.snapshot());
      List<String> titles(String who, String t) => [for (final r in out[who]?[t] ?? const <Rec>[]) r.s('compound') + r.s('tech') + r.s('title') + r.s('name')];

      expect(titles(shanza, 'samples'), ['A']);
      expect(titles(shanza, 'tests'), ['XRD']);
      expect(titles(shanza, 'docs'), isEmpty);
      expect(titles(shanza, 'notifications'), ['Results']);
      expect(titles(shanza, 'users'), ['Shanza']);
      expect(titles(ayesha, 'samples'), ['B']);
      expect(titles(ayesha, 'docs'), ['Thesis']);
      expect(out[ayesha]!['statuses']!.single.id, ayesha);
      expect(titles(kPublic, 'catalog'), ['XRD']);
      expect(titles(kPublic, 'users'), ['Dr Sup']);
      // Lab settings and staff notifications never leave the staff folder.
      for (final bucket in out.values) {
        expect(bucket['lab_settings'], isNull);
        expect((bucket['notifications'] ?? const <Rec>[]).where((n) => n.s('user_id') == sup), isEmpty);
      }
    });

    test('a deleted row still reaches its student, with nothing else in it', () async {
      final s1 = await db.save('samples', {'owner_id': shanza, 'compound': 'Secret'});
      await db.wipe('samples', s1);
      final routes = await Routes.load(db, {shanza});
      final out = routes.split(await db.dirtyRows());
      final row = out[shanza]!['samples']!.single;
      expect(row['deleted'], 1);
      expect(row['compound'], isNull);
      expect(row['owner_id'], shanza);
    });

    test('what a student writes can only change their own work', () async {
      final theirs = await db.save('samples', {'owner_id': ayesha, 'compound': 'B'});
      Future<Rec?> local(String t, String id) => db.byId(t, id);
      final now = AppDb.now() + 1000;
      final incoming = {
        'users': [
          {'id': shanza, 'email': 's@x.com', 'name': 'Shanza K', 'role': Role.supervisor, 'updated_at': now, 'deleted': 0},
          {'id': ayesha, 'email': 'a@x.com', 'role': Role.declined, 'updated_at': now, 'deleted': 0},
        ],
        'samples': [
          {'id': 'new1', 'owner_id': shanza, 'compound': 'Mine', 'updated_at': now, 'deleted': 0},
          {'id': theirs, 'owner_id': shanza, 'compound': 'Stolen', 'updated_at': now, 'deleted': 0},
        ],
        'tests': [
          {'id': 't1', 'sample_id': 'new1', 'tech': 'XRD', 'updated_at': now, 'deleted': 0},
          {'id': 't2', 'sample_id': theirs, 'tech': 'Fake', 'updated_at': now, 'deleted': 0},
        ],
        'lab_settings': [
          {'id': 'it_code', 'value': 'x', 'updated_at': now, 'deleted': 0},
        ],
        'catalog': [
          {'id': 'c', 'name': 'Bogus', 'updated_at': now, 'deleted': 0},
        ],
        'notifications': [
          {'id': 'n1', 'user_id': sup, 'title': 'Sample submitted', 'updated_at': now, 'deleted': 0},
        ],
      };
      final ok = await rowsFromStudent(shanza, incoming, local);
      await db.merge(ok);

      final me = (await db.byId('users', shanza))!;
      expect(me.s('name'), 'Shanza K');
      expect(me.s('role'), Role.student, reason: 'a student cannot change their role');
      expect((await db.byId('users', ayesha))!.s('role'), Role.student);
      expect((await db.byId('samples', 'new1'))!.s('compound'), 'Mine');
      expect((await db.byId('samples', theirs))!.s('compound'), 'B');
      expect(await db.byId('tests', 't1'), isNotNull);
      expect(await db.byId('tests', 't2'), isNull);
      expect(await db.byId('lab_settings', 'it_code'), isNull);
      expect(await db.byId('catalog', 'c'), isNull);
      expect(await db.byId('notifications', 'n1'), isNotNull);
    });
  });

  test('file keys are found in any column', () {
    final keys = blobKeysIn({
      'tests': [
        {'files_json': '[{"k":"results/1_a.pdf","n":"a.pdf"},{"k":"results/2_b.zip"}]', 'attachment_json': '{"k":"attachments/3_c.pdf"}'},
      ],
      'docs': [
        {'title': 'no files here'},
      ],
    });
    expect(keys, {'results/1_a.pdf', 'results/2_b.zip', 'attachments/3_c.pdf'});
  });
}
