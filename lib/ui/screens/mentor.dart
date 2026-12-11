import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../scope.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home.dart' show short, samplesIn;
import 'samples.dart' show countText;

String _codesText(Rec t, Rec s) {
  final all = s.list('codes_json').length;
  final c = t.list('codes_json');
  if (c.isEmpty || c.length == all) return 'All $all samples';
  return '${c.join(', ')} (${c.length} of $all)';
}

/// Mentor: batches waiting to be sent, one test at a time or all at once.
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});
  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  final Map<String, String> _lab = {};

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final labs = app.labNames;
    final batches = app.samples.where((s) => app.testsOf(s.id).any((t) => t.i('stage') == 0)).toList()
      ..sort((a, b) => a.i('created_at').compareTo(b.i('created_at')));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenTitle('Submitted samples'),
        gap(16),
        if (batches.isEmpty) const Panel(child: Empty('All caught up. New samples from scholars will appear here.')),
        if (labs.isEmpty && batches.isNotEmpty)
          Panel(
            color: C.warnBg,
            child: Row(
              children: [
                const Expanded(child: Text('Add a laboratory first, then you can send samples.')),
                FilledButton(onPressed: () => app.go('catalog'), child: const Text('Tests and laboratories')),
              ],
            ),
          ),
        for (final s in batches) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 10,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => app.go('sample', s.id),
                          child: Text(s.s('compound'), style: h2.copyWith(color: C.tealText)),
                        ),
                        Text('${app.nameOf(s.s('owner_id'))} · ${countText(s)} · submitted ${day(s.i('created_at'))}', style: small),
                      ],
                    ),
                    FilledButton.icon(
                      onPressed: labs.isEmpty ? null : () => app.sendAll(s, {for (final t in app.testsOf(s.id)) t.id: _lab[t.id] ?? labs.first}),
                      icon: const Icon(Icons.send_outlined, size: 18),
                      label: Text('Send all ${app.testsOf(s.id).where((t) => t.i('stage') == 0).length} tests'),
                    ),
                  ],
                ),
                if (s.s('notes').isNotEmpty) ...[gap(8), FText('Notes: ${s.s('notes')}', style: small)],
                () {
                  final gone = app.testsOf(s.id).where((t) => t.i('stage') > 0).toList();
                  if (gone.isEmpty) return const SizedBox.shrink();
                  final atLab = gone.where((t) => t.i('stage') == 1).map((t) => '${t.s('tech')} (${t.s('lab')}, sent ${day(t.i('sent_at'))})').join(', ');
                  final ready = gone.where((t) => t.i('stage') == 2).length;
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Already moved on from this batch: ${[if (atLab.isNotEmpty) atLab, if (ready > 0) '$ready tests with results ready'].join(' · ')}',
                      style: tiny,
                    ),
                  );
                }(),
                gap(12),
                for (final t in app.testsOf(s.id).where((t) => t.i('stage') == 0))
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: C.line2)),
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final title = SizedBox(
                          width: 150,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.s('tech'), style: const TextStyle(fontWeight: FontWeight.w700)),
                              if (t.fileRef('attachment_json') != null)
                                InkWell(
                                  onTap: () => app.openFile(t.fileRef('attachment_json')!),
                                  child: Row(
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
                        );
                        final labPick = labs.isEmpty
                            ? null
                            : Select<String>(
                                width: box.maxWidth < 560 ? null : 240,
                                value: _lab[t.id] ?? labs.first,
                                items: [for (final l in labs) (l, l)],
                                onChanged: (v) => setState(() => _lab[t.id] = v ?? labs.first),
                              );
                        final send = OutlinedButton(onPressed: () => app.sendTest(t, _lab[t.id] ?? labs.first), child: const Text('Send now'));
                        if (box.maxWidth < 560) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              title,
                              Text(_codesText(t, s), style: small),
                              if (labPick != null) ...[
                                gap(8),
                                Row(
                                  children: [
                                    Expanded(child: labPick),
                                    const SizedBox(width: 10),
                                    send,
                                  ],
                                ),
                              ],
                            ],
                          );
                        }
                        return Row(
                          children: [
                            title,
                            Expanded(child: Text(_codesText(t, s), style: small)),
                            if (labPick != null) ...[labPick, const SizedBox(width: 10), send],
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          gap(16),
        ],
      ],
    );
  }
}

/// Mentor: what is at each laboratory, and uploading results.
class AtLabsScreen extends StatefulWidget {
  const AtLabsScreen({super.key});
  @override
  State<AtLabsScreen> createState() => _AtLabsScreenState();
}

class _AtLabsScreenState extends State<AtLabsScreen> {
  String? _upFor;
  List<PickedFile> _files = [];
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final atLab = app.tests.where((t) => t.i('stage') == 1).toList()..sort((a, b) => a.i('sent_at').compareTo(b.i('sent_at')));
    final groups = <String, List<Rec>>{};
    for (final t in atLab) {
      groups.putIfAbsent(t.s('lab'), () => []).add(t);
    }
    final up = _upFor == null ? null : app.tests.where((t) => t.id == _upFor).cast<Rec?>().firstWhere((_) => true, orElse: () => null);
    final upSample = up == null ? null : app.sample(up.s('sample_id'));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenTitle('At laboratories'),
        gap(16),
        if (up != null && upSample != null) ...[
          FadeUp(
            child: Panel(
              border: Border.all(color: C.teal, width: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Upload results · ${up.s('tech')} · ${short(upSample.s('compound'))}', style: h2),
                  Text('for ${app.nameOf(upSample.s('owner_id'))}', style: small),
                  gap(12),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      final f = await app.pickFiles();
                      if (f.isNotEmpty) setState(() => _files = [..._files, ...f]);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 26),
                      decoration: BoxDecoration(
                        color: C.bgTable,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: C.field, width: 1.5),
                      ),
                      child: const Column(
                        children: [
                          Icon(Icons.upload_file_outlined, size: 30, color: C.teal),
                          SizedBox(height: 6),
                          Text('Click to choose the files the lab emailed', style: TextStyle(fontWeight: FontWeight.w600)),
                          Text('ZIP, JPG, PNG, PDF, Word, Excel, CSV, TXT · several files at once', style: tiny),
                        ],
                      ),
                    ),
                  ),
                  gap(10),
                  for (final f in _files)
                    FileRow(
                      name: f.name,
                      sub: sizeText(f.size),
                      trailing: [
                        const Pill('Ready', Tone.green, small: true),
                        IconButton(tooltip: 'Remove', onPressed: () => setState(() => _files.remove(f)), icon: const Icon(Icons.close, size: 16)),
                      ],
                    ),
                  gap(10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => setState(() => _upFor = null), child: const Text('Cancel')),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: _files.isEmpty || _busy
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                final ok = await app.uploadResults(up, _files);
                                if (!mounted) return;
                                setState(() {
                                  _busy = false;
                                  if (ok) {
                                    _upFor = null;
                                    _files = [];
                                  }
                                });
                              },
                        child: Text(_busy ? 'Uploading…' : 'Attach ${_files.length} files and notify ${app.nameOf(upSample.s('owner_id')).split(' ').first}'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          gap(16),
        ],
        if (groups.isEmpty) const Panel(child: Empty('Nothing is at a laboratory right now.')),
        for (final e in groups.entries) ...[
          Text.rich(
            TextSpan(
              text: e.key,
              style: h2,
              children: [TextSpan(text: '  · ${e.value.length} waiting', style: small)],
            ),
          ),
          gap(8),
          DataBox(
            headers: const ['Test', 'Sample', 'Scholar', 'Sent', 'Results'],
            flex: const [2, 4, 2, 2, 2],
            rows: [
              for (final t in e.value)
                () {
                  final s = app.sample(t.s('sample_id'));
                  return [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.s('tech'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        Text('${samplesIn(t)} samples', style: tiny),
                      ],
                    ),
                    InkWell(
                      onTap: () => app.go('sample', s?.id),
                      child: Text(short(s?.s('compound') ?? ''), style: const TextStyle(fontSize: 13, color: C.tealText)),
                    ),
                    Text(app.nameOf(s?.s('owner_id') ?? ''), style: const TextStyle(fontSize: 13)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(day(t.i('sent_at')), style: const TextStyle(fontSize: 13)),
                        Text('${daysSince(t.i('sent_at'))} days', style: tiny),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
                        onPressed: () => setState(() {
                          _upFor = t.id;
                          _files = [];
                        }),
                        child: const Text('Upload results'),
                      ),
                    ),
                  ];
                }(),
            ],
          ),
          gap(18),
        ],
      ],
    );
  }
}

/// Mentor: the list of tests on the Submit form, and the laboratories.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});
  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _test = TextEditingController();
  final _name = TextEditingController();
  final _place = TextEditingController();
  final _contact = TextEditingController();
  bool _adding = false;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final canEdit = app.isMentor || app.isIt;
    final on = app.catalog.where((c) => c.b('active')).toList();
    final off = app.catalog.where((c) => !c.b('active')).toList();
    final testsPanel = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Tests and analyses', style: h2)),
              Text(
                '${on.length} tests',
                style: const TextStyle(fontWeight: FontWeight.w700, color: C.tealDark, fontSize: 13),
              ),
            ],
          ),
          gap(10),
          if (canEdit)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _test,
                    decoration: const InputDecoration(hintText: 'e.g. TGA / DSC'),
                    onSubmitted: (_) => _addTest(app),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => _addTest(app), child: const Text('Add test')),
              ],
            ),
          gap(8),
          for (final c in on)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: C.line2)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(c.s('name'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  () {
                    final n = app.tests.where((t) => t.s('tech') == c.s('name') && t.i('stage') < 2).length;
                    return Text(n > 0 ? '$n in progress' : '', style: tiny);
                  }(),
                  if (canEdit)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: C.red, minimumSize: const Size(0, 34)),
                      onPressed: () => app.setTestActive(c, false),
                      child: const Text('Remove'),
                    ),
                ],
              ),
            ),
          if (off.isNotEmpty) ...[
            gap(14),
            const Text('Removed tests', style: label),
            const Text('Hidden from new submissions. Samples already sent keep their results.', style: tiny),
            gap(6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in off)
                  Container(
                    padding: const EdgeInsets.only(left: 12),
                    decoration: BoxDecoration(
                      color: C.bgTable,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: C.line),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: Text(c.s('name'), style: const TextStyle(fontSize: 13))),
                        if (canEdit)
                          TextButton(
                            style: TextButton.styleFrom(foregroundColor: C.tealText, minimumSize: const Size(0, 32)),
                            onPressed: () => app.setTestActive(c, true),
                            child: const Text('Restore', style: TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
    final labsPanel = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Laboratories', style: h2)),
              Text(
                '${app.labs.length} laboratories',
                style: const TextStyle(fontWeight: FontWeight.w700, color: C.tealDark, fontSize: 13),
              ),
            ],
          ),
          gap(10),
          for (final l in app.labs.toList()..sort((a, b) => a.s('name').compareTo(b.s('name'))))
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: C.line2)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.s('name'), style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('${l.s('place')} · ${l.s('contact')}', style: tiny),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      () {
                        final k = app.tests.where((t) => t.i('stage') == 1 && t.s('lab') == l.s('name')).length;
                        return Text(k > 0 ? '$k tests there now' : 'Nothing there now', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600));
                      }(),
                      Text('${app.tests.where((t) => t.i('stage') == 2 && t.s('lab') == l.s('name')).length} results returned', style: tiny),
                    ],
                  ),
                ],
              ),
            ),
          gap(10),
          if (canEdit && !_adding)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _adding = true),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add a laboratory'),
              ),
            ),
          if (_adding)
            FadeUp(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Field(
                    'Name shown in ChemTrace',
                    child: TextField(
                      controller: _name,
                      decoration: const InputDecoration(hintText: 'e.g. Korea (Dr G Dastgeer)'),
                    ),
                  ),
                  gap(10),
                  Field('Institute or city', child: TextField(controller: _place)),
                  gap(10),
                  Field(
                    'Contact',
                    hint: 'Optional',
                    child: TextField(controller: _contact),
                  ),
                  gap(10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => setState(() => _adding = false), child: const Text('Cancel')),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          if (_name.text.trim().isEmpty) {
                            app.say('Give the laboratory a name first.');
                            return;
                          }
                          await app.addLab(_name.text, _place.text, _contact.text);
                          _name.clear();
                          _place.clear();
                          _contact.clear();
                          setState(() => _adding = false);
                        },
                        child: const Text('Add laboratory'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenTitle('Tests and laboratories'),
        gap(16),
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth < 860) return Column(children: [testsPanel, gap(16), labsPanel]);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: testsPanel),
                gap(16),
                Expanded(child: labsPanel),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _addTest(AppState app) async {
    await app.addTest(_test.text);
    _test.clear();
  }
}
