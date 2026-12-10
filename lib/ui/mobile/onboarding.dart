import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import '../theme.dart';
import '../widgets.dart';

/// Three swipeable screens shown once, the first time ChemTrace opens on a
/// phone. Skip or finishing them never shows them again.
class Onboarding extends StatefulWidget {
  const Onboarding({super.key});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _Page {
  const _Page(this.title, this.text, this.art);
  final String title;
  final String text;
  final Widget art;
}

const _pages = [
  _Page(
    'Submit and track every sample',
    'Give each sample a short code, pick the tests, and send them to your mentor. '
        'Each test moves on its own, from mentor to laboratory to results.',
    _SamplesArt(),
  ),
  _Page(
    'Your thesis and articles, step by step',
    'Keep every version of your thesis and articles, choose the results that go into each, '
        'and answer status requests from your mentor and supervisor. Ask for a review or a plagiarism report.',
    _DocsArt(),
  ),
  _Page(
    'Results arrive through the lab Drive',
    'When results are ready you get them on your phone. Everything syncs through the lab’s '
        'Google Drive and still works when you are offline.',
    _SyncArt(),
  ),
];

class _OnboardingState extends State<Onboarding> {
  final _pc = PageController();
  int _i = 0;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  void _next() {
    if (_i == _pages.length - 1) {
      AppScope.read(context).finishIntro();
    } else {
      _pc.nextPage(duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _i == _pages.length - 1;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(
                children: [
                  const _Logo(),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('ChemTrace', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        Text('From Sample to Scientific Publication', style: tiny, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  if (!last)
                    TextButton(
                      key: const ValueKey('intro-skip'),
                      style: TextButton.styleFrom(foregroundColor: C.muted),
                      onPressed: () => AppScope.read(context).finishIntro(),
                      child: const Text('Skip'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pc,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _i = i),
                itemBuilder: (_, i) => _PageView(_pages[i]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Row(
                children: [
                  for (var d = 0; d < _pages.length; d++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      margin: const EdgeInsets.only(right: 6),
                      width: d == _i ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(color: d == _i ? C.teal : C.field, borderRadius: BorderRadius.circular(4)),
                    ),
                  const Spacer(),
                  FilledButton(
                    key: const ValueKey('intro-next'),
                    style: FilledButton.styleFrom(minimumSize: const Size(132, 48)),
                    onPressed: _next,
                    child: Text(last ? 'Get started' : 'Next'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PageView extends StatelessWidget {
  const _PageView(this.page);
  final _Page page;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: c.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 340), child: page.art),
            ),
            const SizedBox(height: 32),
            Text(page.title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.2, letterSpacing: -.2)),
            const SizedBox(height: 12),
            Text(page.text, style: const TextStyle(fontSize: 16, color: C.muted, height: 1.5)),
            const SizedBox(height: 16),
          ],
        ),
      ),
    ),
  );
}

class _Logo extends StatelessWidget {
  const _Logo();
  @override
  Widget build(BuildContext context) => Container(
    width: 34,
    height: 34,
    decoration: BoxDecoration(color: C.teal, borderRadius: BorderRadius.circular(10)),
    child: const Icon(Icons.science_outlined, color: Colors.white, size: 20),
  );
}

/// A white card used in the drawings.
class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: C.line),
      boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, 10))],
    ),
    child: child,
  );
}

class _Art extends StatelessWidget {
  const _Art({required this.icon, required this.child});
  final IconData icon;
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Container(
        height: 250,
        decoration: BoxDecoration(color: C.tealSoft, borderRadius: BorderRadius.circular(28)),
      ),
      Positioned(
        right: 18,
        top: 18,
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(color: C.teal, borderRadius: BorderRadius.circular(16)),
          child: Icon(icon, color: Colors.white, size: 28),
        ),
      ),
      Positioned(left: 20, right: 20, bottom: 22, child: child),
    ],
  );
}

class _SamplesArt extends StatelessWidget {
  const _SamplesArt();
  @override
  Widget build(BuildContext context) {
    Widget row(String test, String stage, Tone tone) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(test, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 10),
          Flexible(child: Pill(stage, tone, small: true)),
        ],
      ),
    );
    return _Art(
      icon: Icons.science_outlined,
      child: _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('ZnO nanoparticles', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const Text('3 samples · 3 tests', style: tiny),
            row('XRD', 'Results ready', Tone.green),
            row('FTIR', 'At laboratory', Tone.blue),
            row('SEM', 'With mentor', Tone.orange),
          ],
        ),
      ),
    );
  }
}

class _DocsArt extends StatelessWidget {
  const _DocsArt();
  @override
  Widget build(BuildContext context) => _Art(
    icon: Icons.description_outlined,
    child: _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              FileBadge('thesis.docx'),
              SizedBox(width: 10),
              Expanded(
                child: Text('MS thesis', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
              Flexible(child: Pill('Version 4', Tone.grey, small: true)),
            ],
          ),
          const SizedBox(height: 12),
          const Wrap(spacing: 6, runSpacing: 6, children: [Pill('Writing results', Tone.blue, small: true), Pill('Review asked', Tone.purple, small: true)]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: C.warnBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: C.warnLine),
            ),
            child: const Text('Supervisor asked: “How far is chapter 3?”', style: TextStyle(fontSize: 13, color: Color(0xFF6B2E05))),
          ),
        ],
      ),
    ),
  );
}

class _SyncArt extends StatelessWidget {
  const _SyncArt();
  @override
  Widget build(BuildContext context) => _Art(
    icon: Icons.cloud_sync_outlined,
    child: _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.notifications_active_outlined, color: C.teal, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text('New results: XRD', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const FileRow(name: 'ZnO-XRD.xlsx', sub: '2 MB · just now'),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.check_circle, size: 16, color: Color(0xFF2F8F4E)),
              const SizedBox(width: 6),
              Flexible(
                child: Text('Synced with the lab Drive', style: tiny.copyWith(color: const Color(0xFF1E6B35))),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
