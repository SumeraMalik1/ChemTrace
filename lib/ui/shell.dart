import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/config.dart';
import '../core/app_state.dart';
import '../core/db.dart';
import '../core/models.dart';
import 'edition.dart';
import 'scope.dart';
import 'screens/admin.dart';
import 'screens/docs.dart';
import 'screens/home.dart';
import 'screens/mentor.dart';
import 'screens/samples.dart';
import 'screens/submit.dart';
import 'theme.dart';
import 'widgets.dart';

const kTips = {
  Role.student: {
    'home': 'This is your home. Answer any status request at the top, share what you are working on, and open new results.',
    'submit': 'Give each sample a short code and a description so you can recognise it later. Then pick the tests and say which samples go to each one.',
    'samples': 'Each test moves on its own, so one test can have results while another is still at a laboratory. Green means ready to download.',
    'docs': 'Start a thesis or article, then open it. Each one has three steps: its file, the samples and results it uses, and its status.',
    'notifs': 'Everything that happened to your work, newest first.',
  },
  Role.mentor: {
    'home': 'Numbers at the top are clickable. Start with Submitted samples.',
    'submit': 'Your own samples go to Submitted samples like everyone else’s. You or another mentor sends them to a laboratory.',
    'inbox': 'Each test can go on its own. Press Send now on one test and leave the others for later, or send them all at once.',
    'labs': 'When a lab emails results, press Upload results and drop all the files in at once.',
    'samples': 'Open a sample to replace a wrong result file.',
    'docs': 'Open any thesis or article to see its files, samples, chosen results and status. You can also start your own research article here.',
    'plag': 'Run the check outside ChemTrace and attach the report here.',
    'board': 'Latest status from each scholar. Press Ask for a status update to ask about one piece of work.',
    'catalog': 'Tests and laboratories you add here appear straight away on the Submit form and in the laboratory list.',
    'notifs': 'New samples and requests appear here.',
  },
  Role.supervisor: {
    'home': 'Your overview of the whole lab. Every number opens its list.',
    'board': 'Latest status from each scholar. Press Ask for a status update to ask about a specific article, thesis or sample.',
    'reviews': 'Open the document, add comments or a marked file, then send the review back.',
    'plag': 'You or the mentor can attach the report.',
    'docs': 'Open any thesis or article to see its files, samples, chosen results and status, or to ask for an update.',
    'samples': 'See every sample and its results.',
    'users': 'Invite people and choose their role. New sign-ins wait for IT Support to give them a role.',
    'notifs': 'Review and plagiarism requests appear here.',
  },
};

List<(String, String, String)> navFor(AppState app) {
  if (app.isStudent) {
    return [
      ('home', 'Home', 'home'),
      ('submit', 'Submit a sample', 'plus'),
      ('samples', 'My samples and results', 'flask'),
      ('docs', 'Thesis and articles', 'file'),
      ('notifs', 'Notifications', 'bell'),
    ];
  }
  if (app.isMentor) {
    return [
      ('home', 'Home', 'home'),
      ('inbox', 'Submitted samples', 'inbox'),
      ('submit', 'Submit a sample', 'plus'),
      ('labs', 'At laboratories', 'lab'),
      ('samples', 'All samples', 'flask'),
      ('docs', 'Theses and articles', 'file'),
      ('plag', 'Plagiarism reports', 'search'),
      ('board', 'Status board', 'board'),
      ('catalog', 'Tests and laboratories', 'tune'),
      ('notifs', 'Notifications', 'bell'),
    ];
  }
  return [
    ('home', 'Overview', 'home'),
    ('board', 'Status board', 'board'),
    ('reviews', 'Review requests', 'review'),
    ('plag', 'Plagiarism reports', 'search'),
    ('docs', 'Theses and articles', 'file'),
    ('samples', 'All samples', 'flask'),
    ('users', 'Users and roles', 'users'),
    ('notifs', 'Notifications', 'bell'),
  ];
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _taps = 0;
  DateTime _lastTap = DateTime(2000);
  final _scroll = ScrollController();

  void _logoTap() {
    final now = DateTime.now();
    _taps = now.difference(_lastTap).inMilliseconds > 2500 ? 1 : _taps + 1;
    _lastTap = now;
    if (_taps >= 7) {
      _taps = 0;
      itTools?.openConsole(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return CallbackShortcuts(
      bindings: {if (isItApp) const SingleActivator(LogicalKeyboardKey.f12, control: true, shift: true): () => itTools?.openConsole(context)},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: [
              _TopBar(onLogo: _logoTap),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final narrow = c.maxWidth < 900;
                    final content = _Content(scroll: _scroll);
                    if (narrow) {
                      return Column(
                        children: [
                          SizedBox(height: 56, child: _NavStrip(app: app)),
                          Expanded(child: content),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: 250, child: _SideNav(app: app)),
                        Expanded(child: content),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onLogo});
  final VoidCallback onLogo;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final name = app.me == null ? '' : app.nameOf(app.me!.id);
    return Container(
      color: C.header,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Row(
        children: [
          GestureDetector(
            onTap: onLogo,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: C.teal, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.science_outlined, color: Colors.white, size: 22),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  appTitle,
                  style: const TextStyle(color: C.bg, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                Text(
                  BuildConfig.tagline,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: C.headerMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (isItApp) ...[
            _HeaderButton(
              key: const ValueKey('it-console'),
              onTap: () => itTools?.openConsole(context),
              child: const Row(
                children: [
                  Icon(Icons.shield_outlined, size: 16, color: Color(0xFFDCE3E0)),
                  SizedBox(width: 8),
                  Text('IT console', style: TextStyle(color: Color(0xFFDCE3E0), fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(width: 8),
          ],
          _HeaderButton(
            onTap: app.syncing ? null : () => app.syncNow(),
            child: Row(
              children: [
                app.syncing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFDCE3E0)))
                    : Icon(app.syncError != null ? Icons.sync_problem : Icons.sync, size: 16, color: const Color(0xFFDCE3E0)),
                const SizedBox(width: 8),
                Text(app.syncLabel, style: const TextStyle(color: Color(0xFFDCE3E0), fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: 'Notifications',
            child: _HeaderButton(
              onTap: () => app.go('notifs'),
              square: true,
              child: Badge(
                isLabelVisible: app.unread > 0,
                label: Text('${app.unread}'),
                backgroundColor: C.amber,
                child: const Icon(Icons.notifications_none, color: C.bg, size: 20),
              ),
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Account menu',
            offset: const Offset(0, 50),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            color: Colors.white,
            onSelected: (v) async {
              if (v == 'out') {
                await app.signOut();
              } else if (v == 'switch') {
                await app.signOut();
                await app.signIn();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: C.ink),
                    ),
                    Text('${Role.label(app.role)} · signed in with Google', style: tiny),
                    Text(app.identity?.email ?? '', style: tiny),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'switch',
                child: Row(children: [Icon(Icons.group_outlined, size: 18), SizedBox(width: 10), Text('Switch account')]),
              ),
              const PopupMenuItem(
                value: 'out',
                child: Row(
                  children: [
                    Icon(Icons.logout, size: 18, color: C.red),
                    SizedBox(width: 10),
                    Text(
                      'Log out',
                      style: TextStyle(color: C.red, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: [
                  Avatar(name),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(name, style: const TextStyle(color: C.bg, fontSize: 13)),
                      Text(Role.label(app.role), style: const TextStyle(color: C.headerMuted, fontSize: 11)),
                    ],
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.arrow_drop_down, color: C.headerMuted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({super.key, required this.child, this.onTap, this.square = false});
  final Widget child;
  final VoidCallback? onTap;
  final bool square;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: const BorderSide(color: C.headerLine),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        height: 40,
        width: square ? 40 : null,
        alignment: Alignment.center,
        padding: square ? null : const EdgeInsets.symmetric(horizontal: 12),
        child: child,
      ),
    ),
  );
}

int navBadge(AppState app, String id) => switch (id) {
  'inbox' => app.samples.where((s) => app.testsOf(s.id).any((t) => t.i('stage') == 0)).length,
  'plag' => app.docs.where((d) => d.i('plag') == 1).length,
  'reviews' => app.docs.where((d) => d.i('rev') == 1 || d.i('rev') == 2).length,
  'notifs' => app.unread,
  _ => 0,
};

String activeNav(String screen) => screen == 'sample'
    ? 'samples'
    : screen == 'doc'
    ? 'docs'
    : screen;

class _SideNav extends StatelessWidget {
  const _SideNav({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final active = activeNav(app.screen);
    final help = app.isStudent
        ? 'Submit samples, download results, upload your thesis and articles, and share your status.'
        : app.isMentor
        ? 'You send samples to laboratories, upload their results and attach plagiarism reports.'
        : 'You see every scholar, sample, result and document, and you review theses and articles.';
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: C.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                for (final (id, text, icon) in navFor(app))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Material(
                      color: active == id ? C.tealSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        hoverColor: const Color(0xFFEEF3F1),
                        onTap: () => app.go(id),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 46),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Icon(glyph(icon), size: 20, color: active == id ? C.tealDark : C.ink2),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  text,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: active == id ? C.tealDark : C.ink2,
                                    fontWeight: active == id ? FontWeight.w700 : FontWeight.w400,
                                  ),
                                ),
                              ),
                              if (navBadge(app, id) > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                                  decoration: BoxDecoration(color: C.amber, borderRadius: BorderRadius.circular(10)),
                                  child: Text(
                                    '${navBadge(app, id)}',
                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(10)),
            child: Text(help, style: const TextStyle(fontSize: 12, color: C.muted, height: 1.5)),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(alignment: Alignment.centerLeft, foregroundColor: C.muted),
            onPressed: app.showTipsAgain,
            icon: const Icon(Icons.help_outline, size: 18),
            label: const Text('Show tips again', style: TextStyle(fontWeight: FontWeight.w400, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

class _NavStrip extends StatelessWidget {
  const _NavStrip({required this.app});
  final AppState app;
  @override
  Widget build(BuildContext context) {
    final active = activeNav(app.screen);
    return Container(
      color: Colors.white,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        children: [
          for (final (id, text, icon) in navFor(app))
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextButton.icon(
                style: TextButton.styleFrom(backgroundColor: active == id ? C.tealSoft : null, foregroundColor: active == id ? C.tealDark : C.ink2),
                onPressed: () => app.go(id),
                icon: Icon(glyph(icon), size: 18),
                label: Text(text),
              ),
            ),
        ],
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.scroll});
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final roleKey = app.isAdmin ? Role.supervisor : app.role;
    final tip = kTips[roleKey]?[app.screen];
    final tipKey = '$roleKey:${app.screen}';
    final screen = screenFor(app.screen);
    return Scrollbar(
      controller: scroll,
      child: SingleChildScrollView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(32, 26, 32, 80),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tip != null && !app.tipHidden(tipKey)) ...[
              FadeUp(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: C.tealSoft,
                    border: Border.all(color: C.tealLine),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.help_outline, size: 20, color: C.tealDark),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(tip, style: const TextStyle(fontSize: 14, color: C.tealDark, height: 1.5)),
                      ),
                      const SizedBox(width: 12),
                      TextButton(
                        style: TextButton.styleFrom(backgroundColor: Colors.white, foregroundColor: C.tealDark, minimumSize: const Size(0, 32)),
                        onPressed: () => app.hideTip(tipKey),
                        child: const Text('Got it', style: TextStyle(fontSize: 13)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
            KeyedSubtree(
              key: ValueKey('${app.screen}/${app.current}'),
              child: FadeUp(child: screen),
            ),
          ],
        ),
      ),
    );
  }
}

/// The screen widget for a navigation id. Shared by the desktop and phone layouts.
Widget screenFor(String screen) => switch (screen) {
  'home' => const HomeScreen(),
  'submit' => const SubmitScreen(),
  'samples' => const SamplesScreen(),
  'sample' => const SampleDetail(),
  'inbox' => const InboxScreen(),
  'labs' => const AtLabsScreen(),
  'catalog' => const CatalogScreen(),
  'docs' => const DocsScreen(),
  'doc' => const DocDetail(),
  'reviews' => const ReviewsScreen(),
  'plag' => const PlagScreen(),
  'board' => const BoardScreen(),
  'users' => const UsersScreen(),
  'notifs' => const NotificationsScreen(),
  'it' => const HomeScreen(),
  _ => const HomeScreen(),
};

/// Small helper used by several screens.
Rec? firstWhere(Iterable<Rec> list, bool Function(Rec) test) {
  for (final r in list) {
    if (test(r)) return r;
  }
  return null;
}
