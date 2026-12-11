import 'package:chemtrace/core/db.dart';
import 'package:chemtrace/core/models.dart';
import 'package:chemtrace/main.dart';
import 'package:chemtrace/ui/mobile/mobile_it.dart';
import 'package:chemtrace/ui/mobile/mobile_shell.dart';
import 'package:chemtrace/ui/mobile/onboarding.dart';
import 'package:chemtrace/ui/shell.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'seed.dart';

/// Phones: every screen must fit at common phone widths.
void main() {
  for (final role in [Role.student, Role.mentor, Role.supervisor, Role.it]) {
    for (final size in [const Size(360, 740), const Size(412, 915)]) {
      testWidgets('every $role screen fits a ${size.width.toInt()}px phone', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final errors = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) {
          final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(d.toString())?.group(0) ?? '';
          errors.add('${d.exceptionAsString().split('\n').first} $where');
        };
        addTearDown(() => FlutterError.onError = old);
        final app = (await tester.runAsync(() => seededApp(role)))!;
        await tester.pumpWidget(ChemTraceApp(app: app));
        await tester.pumpAndSettle();
        expect(find.byType(MobileShell), findsOneWidget);
        final s1 = app.samples.first.id;
        final d1 = app.docs.firstWhere((d) => d['title'].toString().startsWith('Photo')).id;
        final found = <String>[];
        for (final (s, id) in [...navFor(app).map((n) => (n.$1, null)), ('sample', s1), ('doc', d1)]) {
          app.go(s, id);
          await tester.pumpAndSettle();
          if (errors.isNotEmpty) found.add('$s: ${errors.toSet().join(' | ')}');
          errors.clear();
        }
        FlutterError.onError = old;
        expect(found, isEmpty, reason: found.join('\n'));
      });
    }
  }

  testWidgets('the phone IT console fits', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = (await tester.runAsync(() => seededApp(Role.it)))!;
    await tester.pumpWidget(ChemTraceApp(app: app));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => const MobileItConsole()));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for a role'), findsWidgets);
    expect(tester.takeException(), isNull);
    nav.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('intro screens show once and can be skipped', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = (await tester.runAsync(() => seededApp(Role.student)))!;
    app.introSeen = false;
    await tester.pumpWidget(ChemTraceApp(app: app));
    await tester.pumpAndSettle();
    expect(find.byType(Onboarding), findsOneWidget);
    expect(find.text('Submit and track every sample'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('intro-next')));
    await tester.pumpAndSettle();
    expect(find.text('Your thesis and articles, step by step'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('intro-next')));
    await tester.pumpAndSettle();
    expect(find.text('Get started'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('intro-next')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.byType(Onboarding), findsNothing);
    expect(app.introSeen, isTrue);
    debugPrint('intro done');
  });
}
