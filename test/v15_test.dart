
import 'package:chemtrace/core/app_state.dart';
import 'package:chemtrace/core/db.dart';
import 'package:chemtrace/core/models.dart';
import 'package:chemtrace/main.dart';
import 'package:chemtrace/ui/edition.dart';
import 'package:chemtrace/ui/format.dart';
import 'package:chemtrace/ui/it/setup_wizard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'seed.dart';

class _FakeIt implements ItTools {
  @override
  Widget setupWizard() => const SetupWizard();
  @override
  Future<void> openConsole(BuildContext context) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(clearItTools);

  group('superscript, subscript and marks', () {
    test('turn into real small characters and back', () {
      expect(toScript('CO2', Script.sub), 'CO₂');
      expect('Co${toScript('3', Script.sub)}O${toScript('4', Script.sub)}', 'Co₃O₄');
      expect('x${toScript('2+', Script.sup)}', 'x²⁺');
      expect(fromScript('Co₃O₄ x²⁺'), 'Co3O4 x2+');
      expect(toScript('Q', Script.sub), 'Q', reason: 'no small form: left as it is');
    });

    test('marks are drawn and can be taken out', () {
      expect(plain('**Done** with *XRD* and __XPS__'), 'Done with XRD and XPS');
      expect(plain('5*3 = 15'), '5*3 = 15');
      final spans = FText.spans('a **b** *c* __d__');
      final styled = spans.whereType<TextSpan>().where((s) => s.text != null && s.text!.trim().isNotEmpty).toList();
      expect(styled.firstWhere((s) => s.text == 'b').style!.fontWeight, FontWeight.w700);
      expect(styled.firstWhere((s) => s.text == 'c').style!.fontStyle, FontStyle.italic);
      expect(styled.firstWhere((s) => s.text == 'd').style!.decoration, TextDecoration.underline);
    });

    testWidgets('the x₂ button converts what is selected', (tester) async {
      final c = TextEditingController(text: 'CO2');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: FormatField(controller: c, rich: true))));
      c.selection = const TextSelection(baseOffset: 2, extentOffset: 3);
      await tester.tap(find.byKey(const ValueKey('fmt-sub')));
      await tester.pump();
      expect(c.text, 'CO₂');
      // Bold around the whole word.
      c.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
      await tester.tap(find.byKey(const ValueKey('fmt-b')));
      await tester.pump();
      expect(c.text, '**CO₂**');
    });

    testWidgets('pressing x² then typing types superscript', (tester) async {
      final c = TextEditingController(text: 'x');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: FormatField(controller: c))));
      await tester.tap(find.byType(TextField));
      await tester.pump();
      c.selection = const TextSelection.collapsed(offset: 1);
      await tester.tap(find.byKey(const ValueKey('fmt-sup')));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'x2');
      await tester.pump();
      expect(c.text, 'x²');
    });
  });

  group('notifications', () {
    test('people see only what was sent to their current role', () async {
      final app = await seededApp(Role.mentor);
      final me = app.me!;
      await app.db.save('notifications', {'user_id': me.id, 'role': Role.student, 'title': 'Old student alert', 'at': 1, 'read': 0});
      await app.db.save('notifications', {'user_id': me.id, 'role': Role.mentor, 'title': 'Mentor alert', 'at': 2, 'read': 0});
      await app.reload();
      final titles = app.notifications.map((n) => n.s('title')).toList();
      expect(titles, contains('Mentor alert'));
      expect(titles, isNot(contains('Old student alert')));
      await app.clearNotifications();
      expect(app.notifications, isEmpty);
      // IT still sees the rest in the console.
      expect((await app.allNotifications()).any((n) => n.s('title') == 'Old student alert'), isTrue);
    });

    test('a new notification remembers the role it was sent to', () async {
      final app = await seededApp(Role.student);
      await app.notifyRole(Role.mentor, 'inbox', 'Hello **there**', 'body', 'inbox');
      final all = await app.allNotifications();
      final n = all.firstWhere((n) => n.s('title') == 'Hello there');
      expect(n.s('role'), Role.mentor);
    });

    test('deleting a person removes notifications about them', () async {
      final app = await seededApp(Role.it);
      final hira = app.userByEmail('new@example.com')!;
      await app.notifyRole(Role.it, 'users', 'New sign-in waiting for a role', 'Hira · new@example.com. Open the IT console.', 'home');
      await app.notifyRole(Role.supervisor, 'users', 'Something else', 'Not about her', 'home');
      expect(await app.deleteForGood('users', hira.id), isTrue);
      final all = await app.allNotifications();
      expect(all.any((n) => n.s('body').contains('new@example.com')), isFalse);
      expect(all.any((n) => n.s('title') == 'Something else'), isTrue);
    });
  });

  test('mentors submit their own samples and start their own articles', () async {
    final app = await seededApp(Role.mentor);
    expect(app.ownsWork, isTrue);
    final ok = await app.submitSample(
      compound: 'Co₃O₄',
      docChoice: 'new',
      newDocTitle: 'Mentor’s own article',
      codes: [('M-01', 'first')],
      testCodes: {
        'XRD': ['M-01'],
      },
      attachments: {},
      notes: '',
    );
    expect(ok, isTrue);
    await app.reload();
    final s = app.samples.firstWhere((s) => s.s('compound') == 'Co₃O₄');
    expect(s.s('owner_id'), app.me!.id);
    final d = app.docs.firstWhere((d) => d.s('title') == 'Mentor’s own article');
    expect(d.s('owner_id'), app.me!.id);
    // Any mentor can send it on; nobody is told about their own action.
    final mineBefore = (await app.allNotifications()).where((n) => n.s('user_id') == app.me!.id).length;
    await app.sendAll(s, {});
    await app.reload();
    expect(app.testsOf(s.id).every((t) => t.i('stage') == 1), isTrue);
    final all = await app.allNotifications();
    expect(all.where((n) => n.s('user_id') == app.me!.id).length, mineBefore);
    expect(app.boardPeople.any((u) => u.id == app.me!.id), isTrue);
  });

  group('two apps', () {
    testWidgets('the everyday app offers no lab setup', (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final app = (await tester.runAsync(() => seededApp(Role.student)))!;
      app.phase = Phase.signIn;
      app.sync.space = null;
      await tester.pumpWidget(ChemTraceApp(app: app));
      await tester.pumpAndSettle();
      expect(isItApp, isFalse);
      expect(find.byKey(const ValueKey('new-lab')), findsNothing);
      expect(find.textContaining('set up'), findsNothing);
    });

    testWidgets('the IT app offers it, and refuses on a connected computer', (tester) async {
      useItTools(_FakeIt());
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final app = (await tester.runAsync(() => seededApp(Role.it)))!;
      final lab = app.sync.lab;
      app.sync.lab = null;
      app.phase = Phase.signIn;
      await tester.pumpWidget(ChemTraceApp(app: app));
      await tester.pumpAndSettle();
      expect(find.text('ChemTrace IT'), findsWidgets);
      expect(find.byKey(const ValueKey('new-lab')), findsOneWidget);
      await tester.tap(find.text('Set up a new lab'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('new-lab-warning')), findsOneWidget);
      // Now pretend this computer is in a lab.
      app.sync.lab = lab;
      app.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setup-refused')), findsOneWidget);
    });

    testWidgets('the sign-in guide walks through Google’s screens', (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final app = (await tester.runAsync(() => seededApp(Role.student)))!;
      app.phase = Phase.signIn;
      await tester.pumpWidget(ChemTraceApp(app: app));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('show-guide')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('guide-next')));
        await tester.pumpAndSettle();
      }
      expect(find.text('Open Google sign-in'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Drive not ticked: a friendly retry with the picture.
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      app.driveNotTicked = true;
      app.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('drive-not-ticked')), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  test('a database from 1.4 gets the new notification column', () async {
    final path = tempDbPath();
    final db = await AppDb.open(path: path);
    await db.db.execute('PRAGMA user_version = 1');
    await db.db.execute('ALTER TABLE notifications DROP COLUMN role');
    await db.db.close();
    final again = await AppDb.open(path: path);
    final cols = (await again.db.rawQuery('PRAGMA table_info(notifications)')).map((r) => r['name']);
    expect(cols, contains('role'));
  });
}
