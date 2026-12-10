import 'package:chemtrace/core/db.dart';
import 'package:chemtrace/core/app_state.dart';
import 'package:chemtrace/core/models.dart';
import 'package:chemtrace/main.dart';
import 'package:chemtrace/ui/shell.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:ui' show Size;

import 'seed.dart';

void main() {
  for (final role in [Role.student, Role.mentor, Role.supervisor, Role.it]) {
    for (final size in [const Size(1440, 1000), const Size(1024, 720)]) {
      testWidgets('every $role screen renders at ${size.width.toInt()}px', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final app = (await tester.runAsync(() => seededApp(role)))!;
        await tester.pumpWidget(ChemTraceApp(app: app));
        await tester.pumpAndSettle();
        expect(find.byType(Shell), findsOneWidget);
        final screens = navFor(app).map((n) => n.$1).toList();
        final s1 = app.samples.first.id;
        final d1 = app.docs.firstWhere((d) => d['title'].toString().startsWith('Photo')).id;
        for (final (s, id) in [...screens.map((s) => (s, null)), ('sample', s1), ('doc', d1)]) {
          app.go(s, id);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$role / $s');
        }
      });
    }
  }

  for (final phase in [Phase.signIn, Phase.needLab]) {
    for (final size in [const Size(1440, 1000), const Size(1024, 720)]) {
      testWidgets('the ${phase.name} screen renders at ${size.width.toInt()}px', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final app = (await tester.runAsync(() => seededApp(Role.student)))!;
        app.phase = phase;
        await tester.pumpWidget(ChemTraceApp(app: app));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining(phase == Phase.signIn ? 'Go to ChemTrace' : 'can’t find your lab folder'), findsOneWidget);
        if (phase == Phase.needLab) expect(find.text('Have a lab code?'), findsOneWidget);
      });
    }
  }
}
