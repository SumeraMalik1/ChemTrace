import 'package:chemtrace/core/app_state.dart';
import 'package:chemtrace/core/config.dart';
import 'package:chemtrace/core/db.dart';
import 'package:chemtrace/core/google.dart';
import 'package:chemtrace/core/models.dart';
import 'package:chemtrace/core/secrets.dart';
import 'package:chemtrace/sync/sync_service.dart';

import 'dart:io';

String tempDbPath() {
  // Tests use a fixed key instead of the system's protected store.
  DeviceSecrets.testKey = 'test-key-0123456789abcdef0123456789abcdef';
  return '${Directory.systemTemp.createTempSync('ct').path}/t.db';
}

/// A small lab with data in every state, for tests.
Future<AppState> seededApp(String role) async {
  final db = await AppDb.open(path: tempDbPath());
  final now = AppDb.now();
  const day = 86400000;
  Future<String> u(String email, String name, String r, String degree) =>
      db.save('users', {'email': email, 'name': name, 'role': r, 'state': 'active', 'degree': degree, 'joined_at': now - 40 * day});
  final shanza = await u('shanza@example.com', 'Shanza', Role.student, 'MS');
  final ayesha = await u('ayesha@example.com', 'Ayesha Tabassum', Role.student, 'PhD');
  await u('mentor@example.com', 'Lab mentor', Role.mentor, 'Staff');
  await u('sup@example.com', 'Dr Farooq Warsi', Role.supervisor, 'Staff');
  await u('it@example.com', 'IT Support', Role.it, 'Staff');
  await u('new@example.com', 'Hira', Role.pending, '');
  for (var i = 0; i < kDefaultTests.length; i++) {
    await db.save('catalog', {'name': kDefaultTests[i], 'active': i == 14 ? 0 : 1, 'sort': i});
  }
  await db.save('labs', {'name': 'GSCWU (in-house)', 'place': 'Bahawalpur', 'contact': 'Lab mentor'});
  await db.save('labs', {'name': 'Korea (Dr G Dastgeer)', 'place': 'Seoul', 'contact': 'Email'});
  final s1 = await db.save('samples', {
    'owner_id': shanza,
    'compound': 'Ni0.8Co0.1Mn0.1DyxFe2-xO4',
    'codes_json': [
      for (var i = 1; i <= 4; i++) {'code': 'SH-DY-0$i', 'desc': 'x = 0.0$i, annealed 700 °C'},
    ],
    'created_at': now - 100 * day,
  });
  final s2 = await db.save('samples', {
    'owner_id': ayesha,
    'compound': 'Zr-doped SrMoO4/GO-MXene',
    'codes_json': [
      for (var i = 1; i <= 3; i++) {'code': 'AT-ZR-0$i', 'desc': 'Sample $i'},
    ],
    'created_at': now - 50 * day,
    'notes': 'Please send XPS first.',
  });
  final f = {'k': 'results/1_XRD_raw.zip', 'n': 'XRD_raw_data.zip', 's': 1200, 'at': now};
  final t1 = await db.save('tests', {
    'sample_id': s1,
    'tech': 'XRD',
    'codes_json': ['SH-DY-01', 'SH-DY-02'],
    'stage': 2,
    'lab': 'GSCWU (in-house)',
    'sent_at': now - 90 * day,
    'results_at': now - 70 * day,
    'files_json': [
      f,
      {...f, 'n': 'XRD_report.pdf', 'updated': true},
    ],
    'replaced_json': [
      {...f, 'n': 'old_XRD.pdf', 'replaced_at': now, 'replaced_by': shanza},
    ],
  });
  await db.save('tests', {
    'sample_id': s1,
    'tech': 'XPS',
    'codes_json': ['SH-DY-01'],
    'stage': 1,
    'lab': 'Korea (Dr G Dastgeer)',
    'sent_at': now - 58 * day,
    'files_json': [],
    'attachment_json': {'k': 'attachments/1_x.pdf', 'n': 'XPS_instructions.pdf', 's': 10},
  });
  await db.save('tests', {'sample_id': s2, 'tech': 'FTIR', 'codes_json': [], 'stage': 0, 'files_json': []});
  await db.save('tests', {
    'sample_id': s2,
    'tech': 'SEM / EDS',
    'codes_json': ['AT-ZR-01'],
    'stage': 0,
    'files_json': [],
  });
  await db.save('docs', {
    'owner_id': shanza,
    'title': 'Photocatalytic dye degradation by Dy-doped spinel ferrites',
    'kind': 'Research article',
    'journal': 'Journal of Environmental Chemical Engineering',
    'status': 'Writing',
    'rev': 1,
    'plag': 1,
    'asked_at': now - 3 * day,
    'versions_json': [
      {'k': 'docs/1_a.docx', 'n': 'Article_v1.docx', 'at': now - 20 * day},
      {'k': 'docs/2_a.pdf', 'n': 'Article_v2.pdf', 'at': now - 4 * day},
    ],
    'sample_ids_json': [s1],
    'excluded_json': [t1],
    'history_json': [
      {'text': 'Waiting for results', 'note': 'Waiting for XPS from Korea', 'at': now - 50 * day},
      {'text': 'Writing', 'note': 'Figures done', 'at': now - 4 * day},
    ],
    'created_at': now - 60 * day,
  });
  await db.save('docs', {
    'owner_id': ayesha,
    'title': 'Interface engineering of spinel oxides (review)',
    'kind': 'Review article',
    'journal': 'Journal of Energy Storage',
    'sub_journal': 'Journal of Energy Storage',
    'status': 'Submitted',
    'rev': 2,
    'plag': 2,
    'versions_json': [],
    'sample_ids_json': [s2],
    'excluded_json': [],
    'history_json': [
      {'text': 'Submitted', 'note': 'Journal of Energy Storage', 'at': now - 8 * day},
    ],
    'created_at': now - 90 * day,
  });
  await db.save('docs', {
    'id': 'x',
    'owner_id': shanza,
    'title': 'MS thesis',
    'kind': 'Thesis',
    'status': 'Planning',
    'versions_json': [],
    'history_json': [],
    'created_at': now,
  });
  await db.save('statuses', {'id': shanza, 'text': 'Writing the discussion section', 'at': now - day});
  await db.save('statuses', {'id': ayesha, 'text': 'Answering reviewer comments', 'at': now - 20 * day});
  final sup = (await db.all('users')).firstWhere((r) => r['role'] == Role.supervisor)['id'] as String;
  await db.save('status_requests', {
    'scholar_id': shanza,
    'from_id': sup,
    'from_role': Role.supervisor,
    'item': 'Photocatalytic dye degradation by Dy-doped spinel ferrites',
    'question': 'Where are the XPS results?',
    'at': now - day,
    'answered': 0,
  });
  await db.save('status_requests', {
    'scholar_id': ayesha,
    'from_id': sup,
    'from_role': Role.supervisor,
    'item': 'Thesis or overall work',
    'at': now - 9 * day,
    'answered': 1,
    'reply': 'Revision nearly done',
    'replied_at': now - 8 * day,
  });
  final users = await db.all('users');
  for (final usr in users) {
    await db.save('notifications', {
      'user_id': usr['id'],
      'icon': 'flask',
      'title': 'New results: XRD',
      'body': 'Ni0.8Co0.1Mn0.1DyxFe2-xO4 · 2 files',
      'go': 'sample',
      'ref': s1,
      'at': now - 3600000,
      'read': 0,
    });
  }
  await db.save('devices', {'id': 'dev1', 'name': 'LAB-PC', 'platform': 'windows', 'user_email': 'it@example.com', 'last_sync': now, 'app_version': '1.0.0'});
  await db.save('logs', {'at': now, 'level': 'error', 'device': 'dev1', 'message': 'Sync failed: offline'});
  await db.save('lab_settings', {'id': 'it_email', 'value': 'it@example.com'});

  final app = AppState(db);
  final email = {Role.student: 'shanza@example.com', Role.mentor: 'mentor@example.com', Role.supervisor: 'sup@example.com', Role.it: 'it@example.com'}[role]!;
  app.identity = GoogleIdentity(email, 'Test');
  app.sync.personal = {'kind': 'oauth', 'credentials': {}};
  if (role == Role.student) {
    // A student's computer has no lab key, only their own folder.
    app.sync.space = StudentSpace(folderId: 's', publicId: 'p', rootId: 'f', userId: app.userByEmail(email)?.id ?? '');
  } else {
    app.sync.lab = LabConnection(folderId: 'f', folderName: 'ChemTrace Lab Data', credentials: {}, accountEmail: 'it@example.com');
  }
  app.phase = Phase.ready;
  await app.reload();
  return app;
}
