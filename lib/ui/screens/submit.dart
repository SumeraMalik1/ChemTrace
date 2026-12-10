import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home.dart' show short;

class SubmitScreen extends StatefulWidget {
  const SubmitScreen({super.key});
  @override
  State<SubmitScreen> createState() => _SubmitScreenState();
}

class _CodeRow {
  final code = TextEditingController();
  final desc = TextEditingController();
}

class _SubmitScreenState extends State<SubmitScreen> {
  final _compound = TextEditingController();
  final _newTitle = TextEditingController();
  final _notes = TextEditingController();
  final List<_CodeRow> _rows = [_CodeRow()];
  String? _doc;
  final Set<String> _techs = {};
  final Map<String, Set<String>?> _pick = {}; // null = all samples
  final Map<String, PickedFile> _att = {};
  String _open = '';
  bool _busy = false;

  List<String> get _codeNames {
    final out = <String>[];
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      if (r.code.text.trim().isEmpty && r.desc.text.trim().isEmpty) continue;
      out.add(r.code.text.trim().isEmpty ? 'Sample ${i + 1}' : r.code.text.trim());
    }
    return out;
  }

  List<String> _picked(String t) {
    final all = _codeNames;
    final p = _pick[t];
    return p == null ? all : all.where(p.contains).toList();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final myDocs = app.docs.where((d) => d.s('owner_id') == app.me?.id).toList();
    _doc ??= myDocs.isEmpty ? 'new' : myDocs.first.id;
    final codeNames = _codeNames;
    final tests = app.activeTests;

    Widget step(String text, Tone t, {bool strong = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(20)),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, color: t.fg, fontWeight: strong ? FontWeight.w600 : FontWeight.w400),
      ),
    );

    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Submit a sample', style: h1),
            gap(16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                step('1 · You submit', Tone.orange, strong: true),
                step('2 · Mentor sends to a laboratory', const Tone(Color(0xFFECEFEA), C.muted)),
                step('3 · Results arrive here and you are notified', const Tone(Color(0xFFECEFEA), C.muted)),
              ],
            ),
            gap(16),
            Panel(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Field(
                    'Sample name or formula',
                    child: TextField(
                      controller: _compound,
                      decoration: const InputDecoration(hintText: 'e.g. 5% Na doped Co3O4'),
                    ),
                  ),
                  gap(18),
                  Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      SizedBox(
                        width: 360,
                        child: Field(
                          'For which thesis or article?',
                          child: Select<String>(
                            value: _doc,
                            items: [
                              for (final d in myDocs) (d.id, '${d.s('kind')}: ${short(d.s('title'))}'),
                              ('new', '+ Start a new thesis or article'),
                              ('', 'Not for a thesis or article yet'),
                            ],
                            onChanged: (v) => setState(() => _doc = v),
                          ),
                        ),
                      ),
                      if (_doc == 'new')
                        SizedBox(
                          width: 360,
                          child: FadeUp(
                            child: Field(
                              'Title of the new one',
                              child: TextField(
                                controller: _newTitle,
                                decoration: const InputDecoration(hintText: 'e.g. Na-doped Co3O4 for supercapacitors'),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  gap(18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: 'Your samples  ',
                            style: label,
                            children: [
                              TextSpan(
                                text: 'A short code and a description for each, so you can recognise it later',
                                style: TextStyle(fontWeight: FontWeight.w400, color: C.muted, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Text(
                        '${codeNames.length} ${codeNames.length == 1 ? 'sample' : 'samples'}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.tealDark),
                      ),
                    ],
                  ),
                  gap(8),
                  const Row(
                    children: [
                      SizedBox(width: 36),
                      SizedBox(
                        width: 178,
                        child: Text(
                          'Code',
                          style: TextStyle(fontSize: 12, color: C.muted, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Description',
                          style: TextStyle(fontSize: 12, color: C.muted, fontWeight: FontWeight.w600),
                        ),
                      ),
                      SizedBox(width: 44),
                    ],
                  ),
                  for (var i = 0; i < _rows.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: Tone.orange.bg, shape: BoxShape.circle),
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(color: Tone.orange.fg, fontSize: 12, fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 170,
                            child: TextField(
                              controller: _rows[i].code,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(hintText: 'e.g. SH-CO-0${i + 1}'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _rows[i].desc,
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(hintText: 'e.g. 5% Na-doped, annealed 500 °C'),
                            ),
                          ),
                          SizedBox(
                            width: 44,
                            child: _rows.length > 1
                                ? IconButton(
                                    tooltip: 'Remove sample',
                                    onPressed: () => setState(() => _rows.removeAt(i)),
                                    icon: const Icon(Icons.close, size: 18),
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  gap(8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: C.tealText),
                      onPressed: () => setState(() => _rows.add(_CodeRow())),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add another sample'),
                    ),
                  ),
                  gap(14),
                  const Field('Which tests do you need?', hint: 'Tap to select', child: SizedBox.shrink()),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in tests)
                        ToggleChip(text: t, on: _techs.contains(t), onTap: () => setState(() => _techs.contains(t) ? _techs.remove(t) : _techs.add(t))),
                    ],
                  ),
                  if (tests.isEmpty) const Empty('No tests are set up yet. Ask your mentor to add them.'),
                  if (_techs.isNotEmpty) ...[
                    gap(18),
                    const Text('Which samples go to each test?', style: label),
                    gap(4),
                    const Text('All are ticked to start with. Attach a file if a test needs a form or instructions.', style: small),
                    gap(8),
                    for (final t in tests.where(_techs.contains)) _perTest(app, t, codeNames),
                    gap(6),
                    const Text('The mentor may send some tests first and others later. You will see each test’s progress on its own.', style: tiny),
                  ],
                  gap(18),
                  Field(
                    'Notes for the mentor',
                    hint: 'Optional',
                    child: TextField(controller: _notes, maxLines: 2),
                  ),
                  gap(18),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      TextButton(onPressed: () => app.go('home'), child: const Text('Cancel')),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _submit(app),
                        icon: _busy
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.send_outlined, size: 18),
                        label: const Text('Submit to mentor'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _perTest(AppState app, String t, List<String> codeNames) {
    final got = _picked(t);
    final all = got.length == codeNames.length;
    final open = _open == t;
    final att = _att[t];
    final summary = codeNames.isEmpty
        ? 'Add sample codes above first'
        : all
        ? 'All ${codeNames.length} samples'
        : got.isEmpty
        ? 'No samples picked'
        : '${got.join(', ')} (${got.length} of ${codeNames.length})';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        border: Border.all(color: C.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _open = open ? '' : t),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 150,
                    child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  Expanded(
                    child: Text(summary, style: TextStyle(fontSize: 13, color: !all && got.isEmpty ? C.red : C.muted)),
                  ),
                  if (att != null) ...[
                    FileBadge(att.name),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(att.name, overflow: TextOverflow.ellipsis, style: tiny),
                    ),
                    IconButton(tooltip: 'Remove file', onPressed: () => setState(() => _att.remove(t)), icon: const Icon(Icons.close, size: 16)),
                  ] else
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: C.tealText, minimumSize: const Size(0, 36)),
                      onPressed: () async {
                        final f = await app.pickFiles(many: false);
                        if (f.isNotEmpty) {
                          setState(() => _att[t] = f.first);
                          app.say('File attached to $t.');
                        }
                      },
                      icon: const Icon(Icons.attach_file, size: 16),
                      label: const Text('Attach file', style: TextStyle(fontSize: 13)),
                    ),
                  Icon(open ? Icons.expand_less : Icons.expand_more, color: C.muted),
                ],
              ),
            ),
          ),
          if (open)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: () => setState(() => _pick[t] = all ? <String>{} : null),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Tick(all),
                          const SizedBox(width: 10),
                          const Text('All samples', style: TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  for (var i = 0; i < codeNames.length; i++)
                    InkWell(
                      onTap: () => setState(() {
                        final p = got.toSet();
                        final c = codeNames[i];
                        if (!p.remove(c)) p.add(c);
                        _pick[t] = p.length == codeNames.length ? null : p;
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Tick(got.contains(codeNames[i])),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 120,
                              child: Text(codeNames[i], style: const TextStyle(fontWeight: FontWeight.w600)),
                            ),
                            Expanded(
                              child: Text(_descFor(i), style: small, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _descFor(int index) {
    var k = -1;
    for (final r in _rows) {
      if (r.code.text.trim().isEmpty && r.desc.text.trim().isEmpty) continue;
      k++;
      if (k == index) return r.desc.text.trim();
    }
    return '';
  }

  Future<void> _submit(AppState app) async {
    final codes = <(String, String)>[];
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      if (r.code.text.trim().isEmpty && r.desc.text.trim().isEmpty) continue;
      codes.add((
        r.code.text.trim().isEmpty ? 'S-${(i + 1).toString().padLeft(2, '0')}' : r.code.text.trim(),
        r.desc.text.trim().isEmpty ? 'No description' : r.desc.text.trim(),
      ));
    }
    final names = _codeNames;
    final testCodes = <String, List<String>>{};
    for (final t in app.activeTests.where(_techs.contains)) {
      final got = _picked(t);
      // Map display names back to the saved codes.
      final idx = got.map(names.indexOf).where((i) => i >= 0);
      final list = idx.map((i) => codes[i].$1).toList();
      testCodes[t] = list.isEmpty ? codes.map((c) => c.$1).toList() : list;
    }
    setState(() => _busy = true);
    await app.submitSample(
      compound: _compound.text,
      docChoice: _doc ?? '',
      newDocTitle: _newTitle.text,
      codes: codes,
      testCodes: testCodes,
      attachments: Map.of(_att)..removeWhere((k, _) => !_techs.contains(k)),
      notes: _notes.text,
    );
    if (mounted) setState(() => _busy = false);
  }
}
