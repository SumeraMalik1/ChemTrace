import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/models.dart';
import '../scope.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home.dart' show samplesIn;

String countText(Rec s) {
  final n = s.list('codes_json').length;
  return '$n ${n == 1 ? 'sample' : 'samples'}';
}

class SamplesScreen extends StatelessWidget {
  const SamplesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.visibleSamples;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenTitle(
          app.isStudent ? 'My samples and results' : 'All samples',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _export(app, list),
              icon: const Icon(Icons.table_view_outlined, size: 18),
              label: const Text('Export to Excel'),
            ),
          ],
        ),
        gap(16),
        if (list.isEmpty)
          Panel(child: Empty(app.isStudent ? 'No samples yet. Use Submit a sample to send your first one.' : 'No samples yet.'))
        else
          DataBox(
            headers: const ['Sample', 'Scholar', 'Progress', 'Results'],
            flex: const [4, 2, 4, 2],
            rows: [
              for (final s in list)
                () {
                  final its = app.testsOf(s.id);
                  final d = its.where((t) => t.i('stage') == 2).length;
                  final l = its.where((t) => t.i('stage') == 1).length;
                  final total = its.isEmpty ? 1 : its.length;
                  final files = its.fold<int>(0, (a, t) => a + t.list('files_json').length);
                  return [
                    InkWell(
                      onTap: () => app.go('sample', s.id),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.s('compound'),
                            style: const TextStyle(fontWeight: FontWeight.w600, color: C.tealText),
                          ),
                          Text(countText(s), style: tiny),
                        ],
                      ),
                    ),
                    Text(app.nameOf(s.s('owner_id')), style: const TextStyle(fontSize: 13)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: SizedBox(
                            height: 8,
                            child: Row(
                              children: [
                                if (d > 0)
                                  Expanded(
                                    flex: d,
                                    child: Container(color: Tone.green.strong),
                                  ),
                                if (l > 0)
                                  Expanded(
                                    flex: l,
                                    child: Container(color: Tone.blue.strong),
                                  ),
                                if (total - d - l > 0)
                                  Expanded(
                                    flex: total - d - l,
                                    child: Container(color: C.line),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        gap(4),
                        Text('$d ready · $l at labs · ${its.length - d - l} with mentor', style: tiny),
                      ],
                    ),
                    Text(
                      files > 0 ? '$files files ready' : 'None yet',
                      style: TextStyle(fontSize: 13, color: files > 0 ? Tone.green.fg : C.muted, fontWeight: files > 0 ? FontWeight.w600 : FontWeight.w400),
                    ),
                  ];
                }(),
            ],
          ),
      ],
    );
  }

  void _export(AppState app, List<Rec> list) {
    String q(String v) => '"${v.replaceAll('"', '""')}"';
    final b = StringBuffer('Sample,Scholar,Submitted,Codes,Test,Stage,Laboratory,Sent,Results,Files\r\n');
    for (final s in list) {
      for (final t in app.testsOf(s.id)) {
        b.write(
          [
            q(s.s('compound')),
            q(app.nameOf(s.s('owner_id'))),
            q(day(s.i('created_at'))),
            q(t.list('codes_json').join(' ')),
            q(t.s('tech')),
            q(kStages[t.i('stage')]),
            q(t.s('lab')),
            q(day(t.i('sent_at'))),
            q(day(t.i('results_at'))),
            q(t.list('files_json').map((f) => (f as Map)['n']).join('; ')),
          ].join(','),
        );
        b.write('\r\n');
      }
    }
    app.saveText('ChemTrace samples ${DateTime.now().toIso8601String().substring(0, 10)}.csv', '﻿$b');
  }
}

class SampleDetail extends StatelessWidget {
  const SampleDetail({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.sample(app.current);
    if (s == null) return const Empty('This sample is no longer here.');
    final its = app.testsOf(s.id);
    final doc =
        app.doc(s.s('doc_id')) ?? app.docs.where((d) => d.list('sample_ids_json').contains(s.id)).cast<Rec?>().firstWhere((_) => true, orElse: () => null);
    final codes = s.list('codes_json').cast<Map>();
    final allFiles = [for (final t in its) ...t.list('files_json').cast<Map>().map((m) => Map<String, dynamic>.from(m))];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: C.tealText, padding: EdgeInsets.zero),
            onPressed: () => app.go('samples'),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: const Text('Back to samples'),
          ),
        ),
        gap(6),
        ScreenTitle(
          s.s('compound'),
          sub: '${app.nameOf(s.s('owner_id'))} · ${countText(s)} · submitted ${day(s.i('created_at'))}',
          actions: [
            FilledButton.icon(
              onPressed: allFiles.isEmpty ? null : () => app.downloadAll(s.s('compound'), allFiles),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Download all results'),
            ),
          ],
        ),
        if (doc != null) ...[
          gap(8),
          InkWell(
            onTap: () => app.go('doc', doc.id),
            child: Text.rich(
              TextSpan(
                text: 'For: ',
                style: small,
                children: [
                  TextSpan(
                    text: doc.s('title'),
                    style: const TextStyle(color: C.tealText, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (s.s('notes').isNotEmpty) ...[gap(6), FText('Notes: ${s.s('notes')}', style: small)],
        gap(16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Sample codes', style: h2),
              gap(8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in codes)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: C.bgTable,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: C.line2),
                      ),
                      child: Text.rich(
                        TextSpan(
                          text: '${c['code']}  ',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          children: [
                            TextSpan(
                              text: '${c['desc']}',
                              style: const TextStyle(fontWeight: FontWeight.w400, color: C.muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        gap(16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Each test moves on its own:', style: small),
            for (var i = 0; i < 3; i++)
              Pill('${its.where((t) => t.i('stage') == i).length} ${['with mentor', 'at a laboratory', 'results ready'][i]}', Tone.stages[i]),
          ],
        ),
        gap(12),
        DataBox(
          headers: const ['Test', 'Samples', 'With mentor → At laboratory → Results', 'Laboratory', 'Result files'],
          flex: const [2, 2, 3, 2, 4],
          rows: [
            for (final t in its)
              [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.s('tech'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    if (t.fileRef('attachment_json') != null)
                      InkWell(
                        onTap: () => app.openFile(t.fileRef('attachment_json')!),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.attach_file, size: 14, color: C.tealText),
                            Flexible(
                              child: Text(
                                '${t.fileRef('attachment_json')!['n']}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: C.tealText),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                Text(t.list('codes_json').join(', '), style: const TextStyle(fontSize: 12)),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StageTrack(t.i('stage')),
                    gap(4),
                    Text(
                      kStages[t.i('stage')],
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Tone.stages[t.i('stage')].fg),
                    ),
                    Text(
                      t.i('stage') == 0
                          ? 'Waiting to be sent'
                          : t.i('stage') == 1
                          ? 'Sent ${day(t.i('sent_at'))} · ${daysSince(t.i('sent_at'))} days ago'
                          : 'Sent ${day(t.i('sent_at'))} · results ${day(t.i('results_at'))}',
                      style: tiny,
                    ),
                  ],
                ),
                Text(t.s('lab').isEmpty ? 'Not sent yet' : t.s('lab'), style: const TextStyle(fontSize: 13)),
                _ResultFiles(t: t),
              ],
          ],
        ),
        if (app.isMentor) ...[
          gap(10),
          const Text('Replacing a file tells the student “Result updated”. The old file is kept in a history only Admin and IT can see.', style: tiny),
        ],
      ],
    );
  }
}

class _ResultFiles extends StatelessWidget {
  const _ResultFiles({required this.t});
  final Rec t;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final files = t.list('files_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    if (files.isEmpty) return const Text('Not back yet', style: TextStyle(fontSize: 12, color: C.faint));
    return Column(
      children: [
        for (var i = 0; i < files.length; i++)
          FileRow(
            name: '${files[i]['n']}',
            highlight: files[i]['updated'] == true,
            onOpen: () => app.openFile(files[i]),
            trailing: [
              if (app.isMentor)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 30), foregroundColor: C.tealText, padding: const EdgeInsets.symmetric(horizontal: 8)),
                  onPressed: () async {
                    final f = await app.pickFiles(many: false);
                    if (f.isNotEmpty) await app.replaceResult(t, i, f.first);
                  },
                  child: const Text('Replace', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
      ],
    );
  }
}

/// Used by the mentor's upload screen.
int testSamples(Rec t) => samplesIn(t);
