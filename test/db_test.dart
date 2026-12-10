import 'dart:convert';

import 'package:chemtrace/core/config.dart';
import 'package:chemtrace/core/google.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:chemtrace/core/db.dart';
import 'package:flutter_test/flutter_test.dart';

import 'seed.dart' show tempDbPath;

void main() {
  test('local edits are pushed once, and the newest edit wins on merge', () async {
    final a = await AppDb.open(path: tempDbPath());
    final b = await AppDb.open(path: tempDbPath());
    final id = await a.save('samples', {
      'compound': 'Co3O4',
      'codes_json': [
        {'code': 'A', 'desc': 'x'},
      ],
    });
    var dirty = await a.dirtyRows();
    expect(dirty['samples']!.length, 1);
    await a.markPushed(dirty);
    expect(await a.dirtyRows(), isEmpty);

    // b receives it, edits it later; a merges b's newer edit.
    expect(await b.merge(dirty), 1);
    expect(await b.dirtyRows(), isEmpty, reason: 'merged rows are not pushed again');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.save('samples', {'id': id, 'compound': 'Co3O4 (fixed)'});
    final fromB = await b.dirtyRows();
    expect(await a.merge(fromB), 1);
    expect((await a.byId('samples', id))!['compound'], 'Co3O4 (fixed)');
    // Old data does not overwrite newer data.
    expect(await a.merge(dirty), 0);
    // JSON columns survive the round trip.
    expect((await a.byId('samples', id))!.list('codes_json').length, 1);
  });

  test('deletes travel as soft deletes', () async {
    final a = await AppDb.open(path: tempDbPath());
    final b = await AppDb.open(path: tempDbPath());
    final id = await a.save('labs', {'name': 'Korea'});
    await b.merge(await a.dirtyRows());
    await a.markPushed(await a.dirtyRows());
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await a.remove('labs', id);
    await b.merge(await a.dirtyRows());
    expect(await b.all('labs'), isEmpty);
  });

  test('restoring a backup brings rows back and removes newer ones', () async {
    final a = await AppDb.open(path: tempDbPath());
    final keep = await a.save('labs', {'name': 'Keep'});
    final snap = await a.snapshot();
    await a.save('labs', {'name': 'Added later'});
    await a.save('labs', {'id': keep, 'name': 'Renamed'});
    await a.restore(snap);
    final labs = await a.all('labs');
    expect(labs.map((l) => l['name']), ['Keep']);
  });

  test('join codes round trip and expire', () {
    final c = LabConnection(
      folderId: 'folder123',
      folderName: 'ChemTrace Lab Data',
      credentials: {
        'accessToken': {'type': 'Bearer', 'data': 'abc', 'expiry': DateTime.utc(2030).toIso8601String()},
        'refreshToken': 'refresh',
        'scopes': ['https://www.googleapis.com/auth/drive.file'],
      },
      accountEmail: 'lab@example.com',
      clientId: 'id',
      clientSecret: 'secret',
    );
    final code = JoinCode.make(c);
    expect(code.startsWith('CT1-'), isTrue);
    final back = JoinCode.read(' $code\n');
    expect(back.folderId, 'folder123');
    expect(back.credentials['refreshToken'], 'refresh');
    expect(back.credentials['accessToken'], isNotNull);
    expect(() => JoinCode.read('hello'), throwsFormatException);
    expect(JoinCode.expiry(code)!.isAfter(DateTime.now().add(const Duration(days: 6))), isTrue);
  });
  test('Google sign-in credentials survive saving, join codes and reading back', () {
    final creds = AccessCredentials(AccessToken('Bearer', 'token', DateTime.now().toUtc().add(const Duration(hours: 1))), 'refresh', [
      'https://www.googleapis.com/auth/drive.file',
    ]);
    final json = credentialsJson(creds);
    expect(json['accessToken'], isA<Map<String, dynamic>>());
    final lab = LabConnection(folderId: 'f', folderName: 'n', credentials: json, accountEmail: 'a@b.c', clientId: 'id', clientSecret: 's');
    // Saved on the device, then read back.
    final saved = LabConnection.fromJson(jsonDecode(jsonEncode(lab.toJson())) as Map<String, dynamic>);
    expect(AccessCredentials.fromJson(saved.credentials).refreshToken, 'refresh');
    // Through a join code.
    final joined = JoinCode.read(JoinCode.make(lab));
    expect(AccessCredentials.fromJson(joined.credentials).refreshToken, 'refresh');
    // The storage client accepts it.
    GoogleAuth.storageClient(joined, (_) {}).close();
  });
}
