import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/models.dart';
import '../scope.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'docs.dart';

/// Supervisor: theses and articles waiting for a review.
class ReviewsScreen extends StatefulWidget {
  const ReviewsScreen({super.key});
  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  final Map<String, TextEditingController> _comments = {};
  final Map<String, PickedFile> _marked = {};

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.docs.where((d) => d.i('rev') == 1 || d.i('rev') == 2).toList()..sort((a, b) => a.i('asked_at').compareTo(b.i('asked_at')));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenTitle('Review requests'),
        gap(16),
        if (list.isEmpty) const Panel(child: Empty('No reviews waiting.')),
        for (final d in list) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    FileBadge(versionsOf(d).isEmpty ? 'file.docx' : '${versionsOf(d).last['n']}', big: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.s('title'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          Text('${app.nameOf(d.s('owner_id'))} · ${d.s('kind')} · requested ${day(d.i('asked_at'))}', style: small),
                        ],
                      ),
                    ),
                    Pill(kReview[d.i('rev')], d.i('rev') == 1 ? Tone.orange : Tone.blue),
                  ],
                ),
                gap(12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(onPressed: () => app.go('doc', d.id), child: const Text('Open thesis or article')),
                    if (versionsOf(d).isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => app.openFile(versionsOf(d).last),
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: const Text('Download latest file'),
                      ),
                    if (d.i('rev') == 1 && app.isSupervisor) FilledButton(onPressed: () => app.startReview(d), child: const Text('Start review')),
                  ],
                ),
                if (d.i('rev') == 2 && app.isSupervisor) ...[
                  gap(12),
                  FadeUp(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Field(
                          'Comments for ${app.nameOf(d.s('owner_id')).split(' ').first}',
                          child: FormatField(controller: _comments.putIfAbsent(d.id, TextEditingController.new), rich: true, maxLines: 4),
                        ),
                        gap(10),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            if (_marked[d.id] == null)
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final f = await app.pickFiles(many: false);
                                  if (f.isNotEmpty) setState(() => _marked[d.id] = f.first);
                                },
                                icon: const Icon(Icons.attach_file, size: 18),
                                label: const Text('Attach marked file'),
                              )
                            else
                              SizedBox(
                                width: 300,
                                child: FileRow(
                                  name: _marked[d.id]!.name,
                                  trailing: [IconButton(onPressed: () => setState(() => _marked.remove(d.id)), icon: const Icon(Icons.close, size: 16))],
                                ),
                              ),
                            FilledButton.icon(
                              onPressed: () => app.sendReview(d, _comments[d.id]?.text ?? '', _marked[d.id]),
                              icon: const Icon(Icons.send_outlined, size: 18),
                              label: Text('Send review to ${app.nameOf(d.s('owner_id')).split(' ').first}'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          gap(12),
        ],
      ],
    );
  }
}

/// Mentor and supervisor: attach plagiarism reports.
class PlagScreen extends StatelessWidget {
  const PlagScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.docs.where((d) => d.i('plag') > 0).toList()..sort((a, b) => a.i('plag').compareTo(b.i('plag')));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenTitle(
          'Plagiarism reports',
          sub: 'Run the check outside ChemTrace, then attach the report here. Either the mentor or the supervisor can do it.',
        ),
        gap(16),
        if (list.isEmpty)
          const Panel(child: Empty('No reports requested.'))
        else
          DataBox(
            headers: const ['Document', 'Scholar', 'Requested', 'Report'],
            flex: const [5, 2, 2, 3],
            rows: [
              for (final d in list)
                [
                  InkWell(
                    onTap: () => app.go('doc', d.id),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.s('title'),
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: C.tealText),
                        ),
                        if (versionsOf(d).isNotEmpty) Text('${versionsOf(d).last['n']}', style: tiny),
                      ],
                    ),
                  ),
                  Text(app.nameOf(d.s('owner_id')), style: const TextStyle(fontSize: 13)),
                  Text(day(d.i('asked_at')), style: const TextStyle(fontSize: 13)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: d.i('plag') == 2
                        ? const Pill('Report sent', Tone.green)
                        : FilledButton.icon(
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                            onPressed: () async {
                              final f = await app.pickFiles(many: false);
                              if (f.isNotEmpty) await app.attachPlag(d, f.first);
                            },
                            icon: const Icon(Icons.attach_file, size: 16),
                            label: const Text('Attach report'),
                          ),
                  ),
                ],
            ],
          ),
      ],
    );
  }
}

/// Mentor and supervisor: each scholar's latest status.
class BoardScreen extends StatefulWidget {
  const BoardScreen({super.key});
  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> {
  String? _askFor;
  String? _pick;
  final _q = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final canAsk = app.isMentor || app.isSupervisor || app.isIt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenTitle(
          'Status board',
          sub: 'What each scholar last said they are working on. Need news on one article, thesis or sample? Press Ask for a status update on their card.',
        ),
        gap(16),
        if (app.boardPeople.isEmpty)
          const Panel(child: Empty('No scholars yet. Invite them from Users and roles, or IT Support gives them a role after they sign in.')),
        AutoGrid(
          minWidth: 360,
          gap: 16,
          children: [
            for (final u in app.boardPeople)
              () {
                final st = app.statusOf(u.id);
                final age = st == null ? 999 : daysSince(st.i('at'));
                final opts = app.askOptions(u.id);
                final reqs = app.requests.where((q) => q.s('scholar_id') == u.id).toList()..sort((a, b) => b.i('at').compareTo(a.i('at')));
                return Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Avatar(app.nameOf(u.id), size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(app.nameOf(u.id), style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text('${u.s('degree').isEmpty ? '' : '${u.s('degree')} '}scholar', style: tiny),
                              ],
                            ),
                          ),
                          Flexible(child: Pill(st == null ? 'No status yet' : 'Updated ${ago(st.i('at'))}', age > 14 ? Tone.grey : Tone.teal)),
                        ],
                      ),
                      gap(10),
                      FText(st == null ? 'Has not shared a status yet.' : '“${st.s('text')}”', style: const TextStyle(fontSize: 14, height: 1.5)),
                      gap(6),
                      Text(
                        '${app.samples.where((s) => s.s('owner_id') == u.id).length} sample batches · ${app.docs.where((d) => d.s('owner_id') == u.id).length} documents',
                        style: tiny,
                      ),
                      for (final q in reqs.take(2))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Pill(q.b('answered') ? 'Answered' : 'Waiting', q.b('answered') ? Tone.green : Tone.orange, small: true),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FText(
                                  '${q.s('item')}: ${q.b('answered') ? '“${q.s('reply')}”' : 'asked ${day(q.i('at'))}'}',
                                  style: tiny,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      gap(10),
                      if (canAsk && _askFor != u.id)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: () => setState(() {
                              _askFor = u.id;
                              _pick = opts.first;
                              _q.clear();
                            }),
                            icon: const Icon(Icons.chat_bubble_outline, size: 18),
                            label: const Text('Ask for a status update'),
                          ),
                        ),
                      if (_askFor == u.id)
                        FadeUp(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Field(
                                'About which work?',
                                child: Select<String>(value: _pick, items: [for (final o in opts) (o, o)], onChanged: (v) => setState(() => _pick = v)),
                              ),
                              gap(8),
                              Field(
                                'Your question',
                                hint: 'Optional',
                                child: TextField(controller: _q, maxLines: 2),
                              ),
                              gap(8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton(onPressed: () => setState(() => _askFor = null), child: const Text('Cancel')),
                                  const SizedBox(width: 8),
                                  FilledButton(
                                    onPressed: () async {
                                      await app.askUpdate(u.id, _pick ?? opts.first, _q.text);
                                      setState(() => _askFor = null);
                                    },
                                    child: const Text('Send request'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              }(),
          ],
        ),
      ],
    );
  }
}

/// Supervisor (and IT): invite people and set roles.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});
  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  String _degree = 'PhD';
  String _role = Role.student;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    // IT Support is hidden from every list.
    final people = app.users.where((u) => u.s('role') != Role.it && u.s('role') != Role.declined).toList()
      ..sort((a, b) {
        final r = Role.assignable.indexOf(b.s('role')).compareTo(Role.assignable.indexOf(a.s('role')));
        return r != 0 ? r : app.nameOf(a.id).compareTo(app.nameOf(b.id));
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenTitle('Users and roles'),
        gap(16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Invite a person', style: h2),
              gap(4),
              const Text('They install ChemTrace and sign in with this Google account. They get this role straight away.', style: small),
              gap(12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 220,
                    child: Field('Name', child: TextField(controller: _name)),
                  ),
                  SizedBox(
                    width: 120,
                    child: Field(
                      'Degree',
                      child: Select<String>(
                        value: _degree,
                        items: [for (final d in kDegrees) (d, d)],
                        onChanged: (v) => setState(() => _degree = v ?? _degree),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 260,
                    child: Field(
                      'Google account',
                      child: TextField(
                        controller: _email,
                        decoration: const InputDecoration(hintText: 'name@gmail.com'),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: Field(
                      'Role',
                      child: Select<String>(
                        value: _role,
                        items: [for (final r in Role.assignable) (r, Role.label(r))],
                        onChanged: (v) => setState(() => _role = v ?? _role),
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () async {
                      await app.invite(_name.text, _degree, _email.text, _role);
                      if (_email.text.contains('@')) {
                        _name.clear();
                        _email.clear();
                      }
                    },
                    child: const Text('Invite'),
                  ),
                ],
              ),
            ],
          ),
        ),
        gap(16),
        DataBox(
          headers: const ['Name', 'Degree', 'Google account', 'Role'],
          flex: const [3, 1, 3, 3],
          rows: [
            for (final u in people)
              [
                Row(
                  children: [
                    Avatar(app.nameOf(u.id), size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(app.nameOf(u.id), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    ),
                  ],
                ),
                Text(u.s('degree'), style: const TextStyle(fontSize: 13)),
                Text(u.s('email'), style: const TextStyle(fontSize: 13)),
                u.s('role') == Role.pending
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Pill('Waiting for a role', Tone.orange, small: true),
                          const SizedBox(height: 4),
                          Select<String>(
                            value: null,
                            items: [for (final r in Role.assignable) (r, Role.label(r))],
                            onChanged: (v) => v == null ? null : app.setRole(u, v),
                          ),
                        ],
                      )
                    : Select<String>(
                        value: u.s('role'),
                        items: [for (final r in Role.assignable) (r, Role.label(r))],
                        onChanged: (v) => v == null || v == u.s('role') ? null : app.setRole(u, v),
                      ),
              ],
          ],
        ),
        gap(10),
        const Text('Locked accounts and changing someone’s Google email are handled by IT Support.', style: tiny),
      ],
    );
  }
}
