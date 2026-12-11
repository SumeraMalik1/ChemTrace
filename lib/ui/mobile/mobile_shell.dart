import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/models.dart';
import '../edition.dart';
import '../scope.dart';
import '../shell.dart';
import '../theme.dart';
import '../widgets.dart';

/// Phones and narrow windows use this layout: a dark top bar, the screen,
/// and a bottom bar. Screens are the same ones the desktop uses.
const phoneWidth = 600.0;

bool isPhoneLayout(BuildContext context) => MediaQuery.sizeOf(context).width < phoneWidth;

const _short = {
  'home': 'Home',
  'submit': 'Submit',
  'samples': 'Samples',
  'docs': 'Thesis',
  'notifs': 'Alerts',
  'inbox': 'Submitted',
  'labs': 'At labs',
  'board': 'Status',
  'reviews': 'Reviews',
  'plag': 'Plagiarism',
  'catalog': 'Tests',
  'users': 'Users',
};

/// The bottom bar holds at most five places; the rest go under More.
const _bottomFor = {
  Role.mentor: ['home', 'inbox', 'labs', 'samples'],
  Role.supervisor: ['home', 'board', 'reviews', 'docs'],
  Role.it: ['home', 'board', 'reviews', 'docs'],
};

class MobileShell extends StatefulWidget {
  const MobileShell({super.key});
  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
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
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final nav = navFor(app);
    final bottomIds = app.isStudent
        ? nav.map((n) => n.$1).toList()
        : (_bottomFor[app.isAdmin ? Role.supervisor : app.role] ?? nav.take(4).map((n) => n.$1).toList());
    final more = nav.where((n) => !bottomIds.contains(n.$1)).toList();
    final active = activeNav(app.screen);
    var index = bottomIds.indexOf(active);
    if (index < 0) index = more.isEmpty ? 0 : bottomIds.length;
    final title = app.screen == 'sample'
        ? 'Sample'
        : app.screen == 'doc'
        ? 'Thesis or article'
        : nav.firstWhere((n) => n.$1 == active, orElse: () => nav.first).$2;

    return PopScope(
      canPop: app.screen == 'home',
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        app.go(switch (app.screen) {
          'sample' => 'samples',
          'doc' => 'docs',
          _ => 'home',
        });
      },
      child: Scaffold(
        backgroundColor: C.bg,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: _TopBar(title: title, onLogo: _logoTap),
        ),
        body: _MobileContent(scroll: _scroll),
        bottomNavigationBar: NavigationBar(
          height: 66,
          backgroundColor: Colors.white,
          indicatorColor: C.tealSoft,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: index,
          onDestinationSelected: (i) {
            if (i < bottomIds.length) {
              app.go(bottomIds[i]);
            } else {
              _showMore(context, app, more);
            }
          },
          destinations: [
            for (final id in bottomIds)
              NavigationDestination(
                icon: _badged(app, id, Icon(glyph(nav.firstWhere((n) => n.$1 == id).$3), color: C.ink2)),
                selectedIcon: _badged(app, id, Icon(glyph(nav.firstWhere((n) => n.$1 == id).$3), color: C.tealDark)),
                label: _short[id] ?? id,
              ),
            if (more.isNotEmpty)
              NavigationDestination(
                icon: _dot(more.any((n) => navBadge(app, n.$1) > 0), const Icon(Icons.menu, color: C.ink2)),
                selectedIcon: const Icon(Icons.menu, color: C.tealDark),
                label: 'More',
              ),
          ],
        ),
      ),
    );
  }

  Widget _badged(AppState app, String id, Widget icon) {
    final n = navBadge(app, id);
    return Badge(isLabelVisible: n > 0, label: Text('$n'), backgroundColor: C.amber, child: icon);
  }

  Widget _dot(bool on, Widget icon) => Badge(isLabelVisible: on, smallSize: 8, backgroundColor: C.amber, child: icon);

  void _showMore(BuildContext context, AppState app, List<(String, String, String)> more) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (id, text, icon) in more)
              ListTile(
                leading: Icon(glyph(icon), color: C.ink2),
                title: Text(text),
                trailing: navBadge(app, id) > 0 ? Pill('${navBadge(app, id)}', Tone.orange, small: true) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  app.go(id);
                },
              ),
            ListTile(
              leading: const Icon(Icons.help_outline, color: C.muted),
              title: const Text('Show tips again'),
              onTap: () {
                Navigator.pop(ctx);
                app.showTipsAgain();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.onLogo});
  final String title;
  final VoidCallback onLogo;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final name = app.me == null ? '' : app.nameOf(app.me!.id);
    final detail = app.screen == 'sample' || app.screen == 'doc';
    return Container(
      color: C.header,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              const SizedBox(width: 6),
              if (detail)
                IconButton(
                  tooltip: 'Back',
                  onPressed: () => app.go(app.screen == 'sample' ? 'samples' : 'docs'),
                  icon: const Icon(Icons.arrow_back, color: C.bg),
                )
              else
                GestureDetector(
                  key: const ValueKey('mobile-logo'),
                  onTap: onLogo,
                  child: Container(
                    margin: const EdgeInsets.only(left: 8),
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: C.teal, borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.science_outlined, color: Colors.white, size: 20),
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: C.bg, fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      app.syncLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: app.syncError != null ? const Color(0xFFF2B8A2) : C.headerMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Sync now',
                onPressed: app.syncing ? null : () => app.syncNow(),
                icon: app.syncing
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFDCE3E0)))
                    : Icon(app.syncError != null ? Icons.sync_problem : Icons.sync, color: const Color(0xFFDCE3E0)),
              ),
              IconButton(
                tooltip: 'Notifications',
                onPressed: () => app.go('notifs'),
                icon: Badge(
                  isLabelVisible: app.unread > 0,
                  label: Text('${app.unread}'),
                  backgroundColor: C.amber,
                  child: const Icon(Icons.notifications_none, color: C.bg),
                ),
              ),
              IconButton(tooltip: 'Account', onPressed: () => _account(context, app, name), icon: Avatar(name, size: 30)),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }

  void _account(BuildContext context, AppState app, String name) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Avatar(name, size: 40),
              title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${Role.label(app.role)} · ${app.identity?.email ?? ''}'),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.group_outlined),
              title: const Text('Switch account'),
              onTap: () async {
                Navigator.pop(ctx);
                await app.signOut();
                await app.signIn();
              },
            ),
            ListTile(
              leading: const Icon(Icons.logout, color: C.red),
              title: const Text(
                'Log out',
                style: TextStyle(color: C.red, fontWeight: FontWeight.w600),
              ),
              onTap: () {
                Navigator.pop(ctx);
                app.signOut();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _MobileContent extends StatelessWidget {
  const _MobileContent({required this.scroll});
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final roleKey = app.isAdmin ? Role.supervisor : app.role;
    final tip = kTips[roleKey]?[app.screen];
    final tipKey = '$roleKey:${app.screen}';
    return RefreshIndicator(
      color: C.teal,
      onRefresh: () => app.syncNow(),
      child: SingleChildScrollView(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tip != null && !app.tipHidden(tipKey)) ...[
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
                decoration: BoxDecoration(
                  color: C.tealSoft,
                  border: Border.all(color: C.tealLine),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.help_outline, size: 18, color: C.tealDark),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(tip, style: const TextStyle(fontSize: 13, color: C.tealDark, height: 1.45)),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        style: TextButton.styleFrom(foregroundColor: C.tealDark, minimumSize: const Size(0, 36)),
                        onPressed: () => app.hideTip(tipKey),
                        child: const Text('Got it', style: TextStyle(fontSize: 13)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            KeyedSubtree(
              key: ValueKey('${app.screen}/${app.current}'),
              child: FadeUp(child: screenFor(app.screen)),
            ),
          ],
        ),
      ),
    );
  }
}
