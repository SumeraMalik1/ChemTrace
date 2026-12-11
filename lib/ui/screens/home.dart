import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../scope.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

String short(String c, [int n = 34]) => c.length > n ? '${c.substring(0, n - 2)}…' : c;

int samplesIn(Rec t) {
  final n = t.list('codes_json').length;
  return n == 0 ? 1 : n;
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final h = DateTime.now().hour;
    final first = app.me == null ? '' : app.nameOf(app.me!.id).split(' ').first;
    final title = app.isStudent
        ? '${h < 12
              ? 'Good morning'
              : h < 17
              ? 'Good afternoon'
              : 'Good evening'}, $first'
        : app.isMentor
        ? 'Mentor home'
        : 'Lab overview';

    final visIds = app.visibleSamples.map((s) => s.id).toSet();
    final req = app.tests.where((t) => visIds.contains(t.s('sample_id'))).toList();
    int n(int stage) => req.where((t) => t.i('stage') == stage).length;
    int ns(int stage) => req.where((t) => t.i('stage') == stage).fold(0, (a, t) => a + samplesIn(t));

    final labSide = <(String, String, String)>[];
    for (final lab in app.labNames) {
      final at = req.where((t) => t.i('stage') == 1 && t.s('lab') == lab).toList();
      if (at.isEmpty) continue;
      final oldest = at.map((t) => daysSince(t.i('sent_at'))).fold(0, (a, b) => a > b ? a : b);
      labSide.add((lab, oldest > 0 ? 'Oldest sent $oldest days ago' : 'Sent today', '${at.fold(0, (a, t) => a + samplesIn(t))} samples'));
    }

    List<StatTile> tiles;
    List<(String, String, String, bool)> quick;
    String feedTitle, feedSub, sideTitle;
    List<Widget> feed;
    final inboxN = app.samples.where((s) => app.testsOf(s.id).any((t) => t.i('stage') == 0)).length;
    final plagN = app.docs.where((d) => d.i('plag') == 1).length;
    final revN = app.docs.where((d) => d.i('rev') == 1 || d.i('rev') == 2).length;

    Widget feedRow(String a, String b, String c, Widget chip, {VoidCallback? onTap}) => InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: C.line2)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 110,
              child: Text(
                a,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: b,
                  children: [
                    TextSpan(
                      text: c.isEmpty ? '' : ' · $c',
                      style: const TextStyle(color: C.muted),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(child: chip),
          ],
        ),
      ),
    );

    if (app.isStudent) {
      tiles = [
        StatTile(icon: 'inbox', tone: Tone.orange, n: n(0), label: 'With mentor', sub: 'waiting to be sent', onTap: () => app.go('samples')),
        StatTile(icon: 'lab', tone: Tone.blue, n: n(1), label: 'At laboratories', sub: 'results not back yet', onTap: () => app.go('samples')),
        StatTile(icon: 'check', tone: Tone.green, n: n(2), label: 'Results ready', sub: 'open to download', onTap: () => app.go('samples')),
        StatTile(icon: 'file', tone: Tone.docBlue, n: app.visibleDocs.length, label: 'Thesis and articles', sub: 'uploaded', onTap: () => app.go('docs')),
      ];
      quick = [('plus', 'Submit a sample', 'submit', true), ('file', 'My thesis and articles', 'docs', false), ('review', 'Request a review', 'docs', false)];
      feedTitle = 'New results';
      feedSub = 'Files the mentor attached for you';
      final ready = req.where((t) => t.i('stage') == 2).toList()..sort((a, b) => b.i('results_at').compareTo(a.i('results_at')));
      feed = [
        for (final t in ready.take(5))
          () {
            final s = app.sample(t.s('sample_id'));
            final files = t.list('files_json');
            final upd = files.any((f) => (f as Map)['updated'] == true);
            return feedRow(
              t.s('tech'),
              short(s?.s('compound') ?? ''),
              '${files.length} files',
              Pill(upd ? 'Result updated' : 'Results ready', upd ? Tone.orange : Tone.green),
              onTap: () => app.go('sample', s?.id),
            );
          }(),
      ];
      sideTitle = 'Where my samples are';
    } else if (app.isMentor) {
      tiles = [
        StatTile(
          icon: 'inbox',
          tone: Tone.orange,
          n: ns(0),
          label: 'Samples to send',
          sub: 'for ${n(0)} tests in $inboxN batches',
          onTap: () => app.go('inbox'),
        ),
        StatTile(
          icon: 'lab',
          tone: Tone.blue,
          n: ns(1),
          label: 'Samples at laboratories',
          sub: 'for ${n(1)} tests, waiting for results',
          onTap: () => app.go('labs'),
        ),
        StatTile(icon: 'check', tone: Tone.green, n: n(2), label: 'Results delivered', sub: 'to scholars', onTap: () => app.go('samples')),
        StatTile(icon: 'search', tone: Tone.purple, n: plagN, label: 'Plagiarism requests', sub: 'need a report', onTap: () => app.go('plag')),
      ];
      quick = [
        ('send', 'Send samples to labs', 'inbox', true),
        ('upload', 'Upload lab results', 'labs', false),
        ('plus', 'Submit my own sample', 'submit', false),
        ('file', 'Start my own article', 'docs', false),
      ];
      feedTitle = 'Needs attention';
      feedSub = 'Waiting to be sent, or still at a laboratory';
      final open = req.where((t) => t.i('stage') < 2).toList()..sort((a, b) => a.i('stage').compareTo(b.i('stage')));
      feed = [
        for (final t in open.take(7))
          () {
            final s = app.sample(t.s('sample_id'));
            return feedRow(
              t.s('tech'),
              short(s?.s('compound') ?? ''),
              app.nameOf(s?.s('owner_id') ?? ''),
              Pill(t.i('stage') == 1 ? t.s('lab') : '${samplesIn(t)} samples to send', Tone.stages[t.i('stage')]),
              onTap: () => app.go(t.i('stage') == 0 ? 'inbox' : 'labs'),
            );
          }(),
      ];
      sideTitle = 'Samples at each laboratory';
    } else {
      tiles = [
        StatTile(icon: 'review', tone: Tone.docBlue, n: revN, label: 'Reviews to do', sub: 'thesis and articles', onTap: () => app.go('reviews')),
        StatTile(icon: 'search', tone: Tone.purple, n: plagN, label: 'Plagiarism requests', sub: 'shared with mentor', onTap: () => app.go('plag')),
        StatTile(
          icon: 'lab',
          tone: Tone.blue,
          n: ns(1),
          label: 'Samples at laboratories',
          sub: 'for ${n(1)} tests at ${labSide.length} laboratories',
          onTap: () => app.go('samples'),
        ),
        StatTile(icon: 'users', tone: Tone.teal, n: app.scholars.length, label: 'Active scholars', sub: 'PhD and MS', onTap: () => app.go('board')),
      ];
      quick = [
        ('review', 'Open review requests', 'reviews', true),
        ('message', 'Ask a scholar for an update', 'board', false),
        ('flask', 'All samples', 'samples', false),
      ];
      feedTitle = 'Latest scholar status';
      feedSub = 'Newest first. Open the status board for everyone.';
      final st = app.statuses.toList()..sort((a, b) => b.i('at').compareTo(a.i('at')));
      feed = [
        for (final s in st.take(7))
          feedRow(app.nameOf(s.id).split(' ').first, short(plain(s.s('text')), 60), ago(s.i('at')), const Pill('Status', Tone.grey), onTap: () => app.go('board')),
      ];
      sideTitle = 'Samples at each laboratory';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenTitle(title, sub: DateFormat('EEEE, d MMMM y').format(DateTime.now())),
        gap(20),
        if (app.isStudent) ...[
          for (final q in app.requests.where((q) => q.s('scholar_id') == app.me!.id && !q.b('answered'))) ...[_RequestCard(q: q), gap(20)],
          const _MyStatus(),
          gap(20),
        ],
        AutoGrid(children: tiles),
        gap(20),
        const Text('Quick actions', style: h2),
        gap(10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (icon, text, to, primary) in quick)
              primary
                  ? FilledButton.icon(onPressed: () => app.go(to), icon: Icon(glyph(icon), size: 20), label: Text(text))
                  : OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: C.ink,
                        side: const BorderSide(color: C.field),
                      ),
                      onPressed: () => app.go(to),
                      icon: Icon(glyph(icon), size: 20),
                      label: Text(text),
                    ),
          ],
        ),
        gap(20),
        LayoutBuilder(
          builder: (context, c) {
            final feedBox = Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(feedTitle, style: h2),
                  gap(4),
                  Text(feedSub, style: small),
                  gap(10),
                  if (feed.isEmpty) const Empty('Nothing waiting. Nice work.'),
                  ...feed,
                ],
              ),
            );
            final side = Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(sideTitle, style: h2),
                  gap(12),
                  if (labSide.isEmpty) const Empty('Nothing is at a laboratory right now.'),
                  for (final (a, b, cnt) in labSide)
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
                                Text(a, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                Text(b, style: tiny),
                              ],
                            ),
                          ),
                          Text(
                            cnt,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.muted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
            if (c.maxWidth < 760) return Column(children: [feedBox, gap(18), side]);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: feedBox),
                gap(18),
                Expanded(flex: 2, child: side),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RequestCard extends StatefulWidget {
  const _RequestCard({required this.q});
  final Rec q;
  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  final _text = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final q = widget.q;
    final from = app.nameOf(q.s('from_id'));
    final item = q.s('item');
    return Panel(
      color: C.warnBg,
      border: Border.all(color: C.warnLine, width: 2),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(glyph('message'), color: Tone.orange.fg, size: 22),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text('$from asks for an update', style: h2.copyWith(color: Tone.orange.fg)),
                  ),
                ],
              ),
              Pill('Waiting for you · asked ${day(q.i('at'))}', Tone.orange),
            ],
          ),
          gap(10),
          Row(
            children: [
              Icon(glyph(item.startsWith('Sample') ? 'flask' : 'file'), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(item, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          gap(6),
          Text('“${q.s('question').isEmpty ? 'Please share where this work stands.' : q.s('question')}”', style: const TextStyle(color: C.muted)),
          gap(10),
          FormatField(controller: _text, rich: true, maxLines: 2, hintText: 'Where is this work now? e.g. Figures done, writing discussion'),
          gap(10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => app.answerRequest(q, _text.text),
              icon: const Icon(Icons.send_outlined, size: 18),
              label: Text('Send update to ${from.split(' ').first}'),
            ),
          ),
        ],
      ),
    );
  }
}

class _MyStatus extends StatefulWidget {
  const _MyStatus();
  @override
  State<_MyStatus> createState() => _MyStatusState();
}

class _MyStatusState extends State<_MyStatus> {
  bool editing = false;
  final _text = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final st = app.statusOf(app.me!.id);
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.chat_bubble_outline, color: C.teal, size: 22),
                  SizedBox(width: 10),
                  Flexible(child: Text('My current work status', style: h2)),
                ],
              ),
              Text('Seen by your mentor and supervisor${st == null ? '' : ' · updated ${ago(st.i('at'))}'}', style: tiny),
            ],
          ),
          gap(10),
          if (!editing)
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 300, maxWidth: 800),
                  child: FText(st == null ? 'You have not shared a status yet.' : '“${st.s('text')}”', style: const TextStyle(fontSize: 15, height: 1.5)),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() {
                    editing = true;
                    _text.text = '';
                  }),
                  icon: const Icon(Icons.rate_review_outlined, size: 18),
                  label: const Text('Update my status'),
                ),
              ],
            )
          else
            FadeUp(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Field(
                    'What are you working on now?',
                    child: FormatField(controller: _text, rich: true, maxLines: 2, autofocus: true, hintText: 'e.g. Writing results chapter, waiting for XPS from Korea'),
                  ),
                  gap(10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => setState(() => editing = false), child: const Text('Cancel')),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: () async {
                          await app.postStatus(_text.text);
                          setState(() => editing = false);
                        },
                        icon: const Icon(Icons.send_outlined, size: 18),
                        label: const Text('Share status'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenTitle(
          'Notifications',
          actions: [
            if (app.unread > 0) OutlinedButton(onPressed: app.markAllRead, child: const Text('Mark all as read')),
            if (app.notifications.isNotEmpty)
              OutlinedButton.icon(
                key: const ValueKey('clear-notifs'),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Clear all notifications?'),
                      content: const Text('They go from this list on all your computers. Your samples and work are not touched.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Clear')),
                      ],
                    ),
                  );
                  if (ok == true) await app.clearNotifications();
                },
                icon: const Icon(Icons.clear_all, size: 18),
                label: const Text('Clear'),
              ),
          ],
        ),
        gap(16),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: C.line),
          ),
          child: Column(
            children: [
              if (app.notifications.isEmpty) const Padding(padding: EdgeInsets.all(18), child: Empty('No notifications yet.')),
              for (final n in app.notifications.take(200))
                Material(
                  color: n.b('read') ? Colors.white : const Color(0xFFF2FAF8),
                  child: InkWell(
                    onTap: () => app.openNotification(n),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                      decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: C.line2)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(color: C.tealSoft, borderRadius: BorderRadius.circular(10)),
                            child: Icon(glyph(n.s('icon')), color: C.tealDark, size: 20),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(n.s('title'), style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text(n.s('body'), style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
                              ],
                            ),
                          ),
                          Text(ago(n.i('at')), style: tiny),
                          const SizedBox(width: 12),
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: n.b('read') ? Colors.transparent : C.amber),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        gap(12),
        const Text('Phone and desktop alerts are coming in a later version. For now, new alerts show here and on the bell at the top.', style: tiny),
      ],
    );
  }
}
