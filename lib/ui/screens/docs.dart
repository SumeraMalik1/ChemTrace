import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/models.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets.dart';

const _docTone = {
  'Planning': Tone.grey,
  'Waiting for results': Tone.orange,
  'Analysing results': Tone.orange,
  'Writing': Tone.blue,
  'With supervisor': Tone.purple,
  'Revising': Tone.orange,
  'Submitted': Tone.teal,
  'Rejected': Tone.red,
  'Accepted / Published': Tone.green,
};
const _revTone = [Tone.grey, Tone.orange, Tone.blue, Tone.green];
const _plagTone = [Tone.grey, Tone.orange, Tone.green];

Tone docTone(String s) => _docTone[s] ?? Tone.grey;

String statusLabel(Rec d) {
  final s = d.s('status');
  return (s == 'Submitted' || s == 'Rejected') && d.s('sub_journal').isNotEmpty ? '$s · ${d.s('sub_journal')}' : s;
}

List<Map<String, dynamic>> versionsOf(Rec d) => d.list('versions_json').cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();

class DocsScreen extends StatefulWidget {
  const DocsScreen({super.key});
  @override
  State<DocsScreen> createState() => _DocsScreenState();
}

class _DocsScreenState extends State<DocsScreen> {
  bool _starting = false;
  final _title = TextEditingController();
  final _journal = TextEditingController();
  String _kind = kDocKinds.first;
  PickedFile? _file;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.visibleDocs;
    final title = app.isStudent ? 'Thesis and articles' : 'Theses and articles';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenTitle(
          title,
          actions: [
            if (app.isStudent && !_starting)
              FilledButton.icon(
                onPressed: () => setState(() => _starting = true),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Start a new thesis or article'),
              ),
          ],
        ),
        gap(16),
        if (_starting) ...[
          FadeUp(
            child: Panel(
              border: Border.all(color: C.teal, width: 2),
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Start a new thesis or article', style: h2),
                  gap(14),
                  Field('Working title', child: TextField(controller: _title, autofocus: true)),
                  gap(14),
                  Wrap(
                    spacing: 16,
                    runSpacing: 14,
                    children: [
                      SizedBox(
                        width: 260,
                        child: Field(
                          'Type',
                          child: Select<String>(value: _kind, items: [for (final k in kDocKinds) (k, k)], onChanged: (v) => setState(() => _kind = v ?? _kind)),
                        ),
                      ),
                      if (_kind != 'Thesis')
                        SizedBox(
                          width: 380,
                          child: Field(
                            'Target journal',
                            hint: 'Optional. You can change it later.',
                            child: TextField(controller: _journal),
                          ),
                        ),
                    ],
                  ),
                  gap(14),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      final f = await app.pickFiles(many: false, extensions: ['doc', 'docx', 'pdf']);
                      if (f.isNotEmpty) setState(() => _file = f.first);
                    },
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: C.bgTable,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: C.field, width: 1.5),
                      ),
                      child: _file == null
                          ? const Column(
                              children: [
                                Text('Click to choose the first Word or PDF file', style: TextStyle(fontWeight: FontWeight.w600)),
                                Text('Optional now. You can add it and any newer versions later.', style: tiny),
                              ],
                            )
                          : FileRow(
                              name: _file!.name,
                              sub: sizeText(_file!.size),
                              trailing: [IconButton(onPressed: () => setState(() => _file = null), icon: const Icon(Icons.close, size: 16))],
                            ),
                    ),
                  ),
                  gap(14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => setState(() => _starting = false), child: const Text('Cancel')),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                await app.startDoc(_title.text, _kind, _journal.text, _file);
                                if (mounted) setState(() => _busy = false);
                              },
                        child: Text(_busy ? 'Creating…' : 'Create and open'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          gap(16),
        ],
        if (list.isEmpty && !_starting) Panel(child: Empty(app.isStudent ? 'Nothing yet. Start your thesis or first article.' : 'No theses or articles yet.')),
        for (final d in list) ...[
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: C.line),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => app.go('doc', d.id),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    FileBadge(versionsOf(d).isEmpty ? 'file.docx' : '${versionsOf(d).last['n']}', big: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.s('title'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          gap(2),
                          Text('${app.nameOf(d.s('owner_id'))} · ${d.s('kind')} · updated ${day(_lastAt(d))}', style: small),
                          if (d.s('journal').isNotEmpty) Text('Target: ${d.s('journal')}', style: tiny),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(child: Pill(statusLabel(d), docTone(d.s('status')))),
                  ],
                ),
              ),
            ),
          ),
          gap(10),
        ],
      ],
    );
  }

  int _lastAt(Rec d) {
    final h = d.list('history_json');
    return h.isEmpty ? d.i('created_at') : ((h.last as Map)['at'] as num?)?.toInt() ?? 0;
  }
}

class DocDetail extends StatefulWidget {
  const DocDetail({super.key});
  @override
  State<DocDetail> createState() => _DocDetailState();
}

class _DocDetailState extends State<DocDetail> {
  bool _showOld = false;
  bool _asking = false;
  final _askQ = TextEditingController();
  final _reply = TextEditingController();
  final _note = TextEditingController();
  final _journal = TextEditingController();
  String? _pendingStatus; // Submitted or Rejected waits for the journal
  String? _attachPick;
  final _target = TextEditingController();
  String? _targetFor;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final d = app.doc(app.current);
    if (d == null) return const Empty('This thesis or article is no longer here.');
    final mine = app.isStudent && d.s('owner_id') == app.me?.id;
    final versions = versionsOf(d);
    final sampleIds = d.list('sample_ids_json').cast<String>();
    final excluded = d.list('excluded_json').cast<String>().toSet();
    final linkedTests = app.tests.where((t) => sampleIds.contains(t.s('sample_id')) && t.i('stage') == 2).toList();
    final inc = linkedTests.where((t) => !excluded.contains(t.id)).length;
    final out = linkedTests.length - inc;
    final attachOpts = app.samples.where((s) => s.s('owner_id') == d.s('owner_id') && !sampleIds.contains(s.id)).toList();
    final reqs = app.requests.where((q) => q.s('item') == d.s('title')).toList()..sort((a, b) => a.i('at').compareTo(b.i('at')));
    final waiting = reqs.where((q) => !q.b('answered')).toList();
    final history = d.list('history_json').cast<Map>().toList().reversed.toList();
    final owner = app.nameOf(d.s('owner_id'));
    if (_targetFor != d.id) {
      _targetFor = d.id;
      _target.text = d.s('journal');
    }

    Widget stepHead(String n, String title, [Widget? trailing]) => Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: C.teal, shape: BoxShape.circle),
          child: Text(
            n,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(title, style: h2)),
        if (trailing != null) Flexible(child: trailing),
      ],
    );

    final v = versions.isEmpty ? null : versions.last;
    final fileStep = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          stepHead('1', 'File'),
          gap(12),
          if (v == null)
            const Empty('No file yet.')
          else
            Row(
              children: [
                FileBadge('${v['n']}', big: true),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${v['n']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('Version ${versions.length} · uploaded ${day((v['at'] as num?)?.toInt() ?? 0)}', style: tiny),
                    ],
                  ),
                ),
                OutlinedButton.icon(onPressed: () => app.openFile(v), icon: const Icon(Icons.download_outlined, size: 18), label: const Text('Download')),
              ],
            ),
          gap(10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              if (mine)
                FilledButton.icon(
                  onPressed: () async {
                    final f = await app.pickFiles(many: false, extensions: ['doc', 'docx', 'pdf']);
                    if (f.isNotEmpty) await app.uploadVersion(d, f.first);
                  },
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Upload a newer version'),
                ),
              if (versions.length > 1)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: C.tealText),
                  onPressed: () => setState(() => _showOld = !_showOld),
                  child: Text('${_showOld ? 'Hide' : 'Show'} ${versions.length - 1} older version${versions.length > 2 ? 's' : ''}'),
                ),
            ],
          ),
          if (_showOld)
            for (var i = versions.length - 2; i >= 0; i--)
              FileRow(
                name: '${versions[i]['n']}',
                sub: 'v${i + 1} · ${day((versions[i]['at'] as num?)?.toInt() ?? 0)}',
                onOpen: () => app.openFile(versions[i]),
                trailing: [
                  if (app.isAdmin)
                    IconButton(
                      tooltip: 'Delete this older version',
                      icon: const Icon(Icons.delete_outline, size: 20, color: C.red),
                      onPressed: () async {
                        final ok = await _confirm(
                          context,
                          'Delete ${versions[i]['n']}?',
                          'Version ${i + 1} is removed for good, from every computer and from the lab Drive. The newer versions stay.',
                          'Delete',
                        );
                        if (ok) await app.deleteOldVersion(d, i);
                      },
                    ),
                ],
              ),
        ],
      ),
    );

    final samplesStep = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          stepHead(
            '2',
            'Samples and results',
            Text(
              '$inc results used${out > 0 ? ' · $out left out' : ''}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.tealDark),
            ),
          ),
          gap(6),
          if (mine) const Text('Tap a result to use it or leave it out. Green results go into this work.', style: small),
          gap(8),
          if (sampleIds.isEmpty) Empty(mine ? 'No samples yet. Pick one below.' : 'No samples linked yet.'),
          for (final sid in sampleIds)
            if (app.sample(sid) case final sm?)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: C.line),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => app.go('sample', sm.id),
                            child: Text(
                              sm.s('compound'),
                              style: const TextStyle(fontWeight: FontWeight.w700, color: C.tealText),
                            ),
                          ),
                        ),
                        if (mine)
                          TextButton(
                            style: TextButton.styleFrom(foregroundColor: C.red, minimumSize: const Size(0, 32)),
                            onPressed: () => app.unlinkSample(d, sm.id),
                            child: const Text('Remove'),
                          ),
                      ],
                    ),
                    Text(sm.list('codes_json').map((c) => (c as Map)['code']).join(', '), style: tiny),
                    gap(8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final t in app.testsOf(sm.id))
                          () {
                            final ready = t.i('stage') == 2;
                            final on = ready && !excluded.contains(t.id);
                            return Tooltip(
                              message: ready ? (on ? 'Included' : 'Left out') : kStages[t.i('stage')],
                              child: Material(
                                color: !ready ? Colors.white : (on ? Tone.green.bg : Colors.white),
                                shape: StadiumBorder(side: BorderSide(color: on ? Tone.green.strong! : C.field, width: 1.5)),
                                child: InkWell(
                                  customBorder: const StadiumBorder(),
                                  onTap: mine && ready ? () => app.toggleResult(d, t.id) : null,
                                  child: Container(
                                    height: 36,
                                    padding: const EdgeInsets.symmetric(horizontal: 14),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            ready ? '${on ? '✓ ' : ''}${t.s('tech')}' : '${t.s('tech')} · not back yet',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: !ready
                                                  ? C.faint
                                                  : on
                                                  ? Tone.green.fg
                                                  : C.ink2,
                                              fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }(),
                      ],
                    ),
                  ],
                ),
              ),
          if (mine && attachOpts.isNotEmpty) ...[
            gap(12),
            Row(
              children: [
                Expanded(
                  child: Select<String>(
                    value: _attachPick ?? attachOpts.first.id,
                    items: [for (final s in attachOpts) (s.id, '${s.s('compound')} (${s.list('codes_json').length} samples)')],
                    onChanged: (v) => setState(() => _attachPick = v),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(onPressed: () => app.linkSample(d, _attachPick ?? attachOpts.first.id), child: const Text('Add sample')),
              ],
            ),
          ],
        ],
      ),
    );

    final statusStep = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          stepHead('3', 'Status', Pill(statusLabel(d), docTone(d.s('status')))),
          gap(12),
          if (waiting.isNotEmpty && mine) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: C.warnBg,
                border: Border.all(color: C.warnLine),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${app.nameOf(waiting.first.s('from_id'))} asked ${day(waiting.first.i('at'))}${waiting.first.s('question').isEmpty ? '' : ': “${waiting.first.s('question')}”'}',
                    style: TextStyle(color: Tone.orange.fg, fontWeight: FontWeight.w600),
                  ),
                  gap(8),
                  TextField(
                    controller: _reply,
                    maxLines: 2,
                    decoration: const InputDecoration(hintText: 'Your update'),
                  ),
                  gap(8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: () async {
                        await app.answerRequest(waiting.first, _reply.text);
                        _reply.clear();
                      },
                      child: const Text('Submit update'),
                    ),
                  ),
                ],
              ),
            ),
            gap(12),
          ],
          if (mine) ...[
            Field(
              'Stage',
              child: Select<String>(
                value: _pendingStatus ?? d.s('status'),
                items: [for (final s in kDocStatuses) (s, s)],
                onChanged: (v) {
                  if (v == null || v == d.s('status')) return;
                  if (v == 'Submitted' || v == 'Rejected') {
                    setState(() {
                      _pendingStatus = v;
                      _journal.text = v == 'Submitted' ? d.s('journal') : (d.s('sub_journal').isNotEmpty ? d.s('sub_journal') : d.s('journal'));
                    });
                  } else {
                    setState(() => _pendingStatus = null);
                    app.setDocStatus(d, v, note: _note.text);
                    _note.clear();
                  }
                },
              ),
            ),
            const Text('Change it any time. It saves straight away.', style: tiny),
            if (_pendingStatus != null) ...[
              gap(10),
              FadeUp(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Field(
                      'Which journal was it ${_pendingStatus == 'Rejected' ? 'rejected by' : 'submitted to'}?',
                      child: TextField(controller: _journal, autofocus: true),
                    ),
                    gap(8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(onPressed: () => setState(() => _pendingStatus = null), child: const Text('Cancel')),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            final j = _journal.text.trim().isEmpty ? 'Journal not named' : _journal.text.trim();
                            app.setDocStatus(d, _pendingStatus!, journal: j);
                            setState(() => _pendingStatus = null);
                          },
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (d.s('kind') != 'Thesis') ...[
              gap(12),
              Field(
                'Target journal',
                child: Focus(
                  onFocusChange: (f) {
                    if (!f && _target.text.trim() != d.s('journal')) app.setJournal(d, _target.text.trim());
                  },
                  child: TextField(
                    controller: _target,
                    onSubmitted: (v) => app.setJournal(d, v.trim()),
                    decoration: const InputDecoration(hintText: 'e.g. Journal of Energy Storage'),
                  ),
                ),
              ),
            ],
          ] else if (d.s('journal').isNotEmpty) ...[
            Text('Target journal: ${d.s('journal')}', style: small),
          ],
          gap(12),
          for (final h in history)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: h == history.first ? C.teal : C.field,
                      boxShadow: h == history.first ? const [BoxShadow(color: C.tealSoft, spreadRadius: 4)] : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Pill('${h['text']}', docTone('${h['text']}'), small: true),
                            const SizedBox(width: 8),
                            Flexible(child: Text(day((h['at'] as num?)?.toInt() ?? 0), style: tiny)),
                          ],
                        ),
                        if ('${h['note'] ?? ''}'.isNotEmpty) Text('${h['note']}', style: small),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (reqs.isNotEmpty) ...[
            const Divider(),
            const Text('Status requests', style: label),
            for (final q in reqs.reversed.take(4))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Pill(q.b('answered') ? 'Answered' : 'Waiting', q.b('answered') ? Tone.green : Tone.orange, small: true),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        q.b('answered')
                            ? '“${q.s('reply')}” · replied ${day(q.i('replied_at'))}'
                            : '${app.nameOf(q.s('from_id'))} asked ${day(q.i('at'))}${q.s('question').isEmpty ? '' : ': “${q.s('question')}”'}',
                        style: small,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );

    final rev = d.i('rev').clamp(0, 3);
    final plag = d.i('plag').clamp(0, 2);
    final feedback = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Need feedback?', style: h2),
          gap(12),
          Row(
            children: [
              const Expanded(child: Text('Supervisor review', style: label)),
              Pill(kReview[rev], _revTone[rev]),
            ],
          ),
          gap(4),
          Text(
            [
              'Ask ${app.supervisorName} to read it. They can comment or send back a marked file.',
              'Sent to ${app.supervisorName} on ${day(d.i('asked_at'))}.',
              '${app.supervisorName} is reading it now.',
              'Review returned.',
            ][rev],
            style: small,
          ),
          if (rev == 3 && d.s('review_note').isNotEmpty) ...[gap(6), Text('“${d.s('review_note')}”', style: const TextStyle(fontSize: 13))],
          if (rev == 3 && d.fileRef('review_file_json') != null)
            FileRow(name: '${d.fileRef('review_file_json')!['n']}', onOpen: () => app.openFile(d.fileRef('review_file_json')!)),
          if (mine && (rev == 0 || rev == 3)) ...[
            gap(8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(onPressed: () => app.askReview(d), child: const Text('Ask for a review')),
            ),
          ],
          gap(16),
          Row(
            children: [
              const Expanded(child: Text('Plagiarism report', style: label)),
              Pill(kPlag[plag], _plagTone[plag]),
            ],
          ),
          gap(4),
          Text(
            [
              'The mentor or supervisor will attach a report.',
              'Requested on ${day(d.i('asked_at'))}. You will be notified when the report is attached.',
              'Report attached.',
            ][plag],
            style: small,
          ),
          if (plag == 2 && d.fileRef('plag_file_json') != null)
            FileRow(name: '${d.fileRef('plag_file_json')!['n']}', onOpen: () => app.openFile(d.fileRef('plag_file_json')!)),
          if (mine && plag != 1) ...[
            gap(8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(onPressed: () => app.askPlag(d), child: const Text('Ask for a report')),
            ),
          ],
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: C.tealText, padding: EdgeInsets.zero),
            onPressed: () => app.go('docs'),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: Text('Back to ${app.isStudent ? 'Thesis and articles' : 'Theses and articles'}'),
          ),
        ),
        gap(6),
        ScreenTitle(
          d.s('title'),
          sub: '$owner · ${d.s('kind')}',
          actions: [
            if (mine || app.isAdmin)
              OutlinedButton.icon(
                onPressed: () async {
                  final t = await _askTitle(context, d.s('title'));
                  if (t != null) await app.renameDoc(d, t);
                },
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Change title'),
              ),
            if (!app.isStudent && !_asking)
              OutlinedButton.icon(
                onPressed: () => setState(() => _asking = true),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: const Text('Ask for a status update'),
              ),
          ],
        ),
        if (_asking) ...[
          gap(12),
          FadeUp(
            child: Panel(
              border: Border.all(color: C.teal, width: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Field(
                    'Your question',
                    hint: 'Optional',
                    child: TextField(controller: _askQ, maxLines: 2),
                  ),
                  gap(10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => setState(() => _asking = false), child: const Text('Cancel')),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          await app.askUpdate(d.s('owner_id'), d.s('title'), _askQ.text);
                          _askQ.clear();
                          setState(() => _asking = false);
                        },
                        child: Text('Send to ${owner.split(' ').first}'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        gap(16),
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth < 980) {
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [fileStep, gap(16), samplesStep, gap(16), statusStep, gap(16), feedback]);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: Column(children: [fileStep, gap(16), samplesStep])),
                gap(16),
                Expanded(flex: 2, child: Column(children: [statusStep, gap(16), feedback])),
              ],
            );
          },
        ),
      ],
    );
  }
}

Future<bool> _confirm(BuildContext context, String title, String body, String action) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: C.red), onPressed: () => Navigator.pop(c, true), child: Text(action)),
      ],
    ),
  );
  return ok == true;
}

Future<String?> _askTitle(BuildContext context, String current) {
  final ctl = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Change title'),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: ctl,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(hintText: 'Title of the thesis or article'),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Save')),
      ],
    ),
  );
}
