import 'package:chemtrace/core/db.dart';
import 'package:chemtrace/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Rec article(app) => (app.docs as List<Rec>).firstWhere((d) => d.s('title').startsWith('Photo'));

  test('a supervisor can delete an older version, never the newest', () async {
    final app = await seededApp(Role.supervisor);
    final d = article(app);
    expect(d.list('versions_json'), hasLength(2));
    expect(await app.deleteOldVersion(d, 1), isFalse, reason: 'the newest stays');
    expect(await app.deleteOldVersion(d, 0), isTrue);
    await app.reload();
    final left = article(app).list('versions_json');
    expect(left, hasLength(1));
    expect(left.single['n'], 'Article_v2.pdf');
  });

  test('a student cannot delete versions', () async {
    final app = await seededApp(Role.student);
    expect(await app.deleteOldVersion(article(app), 0), isFalse);
    await app.reload();
    expect(article(app).list('versions_json'), hasLength(2));
  });

  test('a student can rename their article as often as needed', () async {
    final app = await seededApp(Role.student);
    final d = article(app);
    final oldTitle = d.s('title');
    await app.db.save('status_requests', {'scholar_id': d.s('owner_id'), 'item': d.s('title'), 'question': 'How is it going?'});
    await app.reload();
    expect(await app.renameDoc(d, 'First new title'), isTrue);
    await app.reload();
    expect(await app.renameDoc(app.doc(d.id)!, '  Second new title  '), isTrue);
    await app.reload();
    expect(app.doc(d.id)!.s('title'), 'Second new title');
    expect(app.requests.where((q) => q.s('item') == 'Second new title'), isNotEmpty);
    expect(app.requests.where((q) => q.s('item') == oldTitle), isEmpty);
    expect(await app.renameDoc(app.doc(d.id)!, '   '), isFalse);
  });

  test('a student cannot rename someone else’s thesis', () async {
    final app = await seededApp(Role.student);
    final other = app.docs.firstWhere((d) => d.s('owner_id') != app.me!.id);
    expect(await app.renameDoc(other, 'Hijacked'), isFalse);
  });
}
