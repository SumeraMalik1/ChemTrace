import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../edition.dart';
import 'sign_in_guide.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets.dart';

/// The logo and lab name at the top of the sign-in screens on a phone.
/// In ChemTrace IT, tapping the logo 7 times also opens the IT console.
class _PhoneBrand extends StatefulWidget {
  const _PhoneBrand();
  @override
  State<_PhoneBrand> createState() => _PhoneBrandState();
}

class _PhoneBrandState extends State<_PhoneBrand> {
  int _taps = 0;
  DateTime _last = DateTime(2000);

  void _tap() {
    final now = DateTime.now();
    _taps = now.difference(_last).inMilliseconds > 2500 ? 1 : _taps + 1;
    _last = now;
    if (_taps >= 7) {
      _taps = 0;
      itTools?.openConsole(context);
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      GestureDetector(
        key: const ValueKey('signin-logo'),
        onTap: _tap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: C.teal, borderRadius: BorderRadius.circular(14)),
          child: const Icon(Icons.science_outlined, color: Colors.white, size: 28),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(appTitle, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            Text(BuildConfig.tagline, style: tiny),
          ],
        ),
      ),
    ],
  );
}

/// Two-panel frame used by sign-in, waiting and setup screens.
class SetupFrame extends StatelessWidget {
  const SetupFrame({super.key, required this.child, this.wide = false});
  final Widget child;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final brand = Container(
      color: C.header,
      padding: const EdgeInsets.all(40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: C.teal, borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.science_outlined, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appTitle,
                      style: const TextStyle(color: C.bg, fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                    Text(BuildConfig.tagline, style: const TextStyle(color: C.headerMuted, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          for (final (icon, text) in const [
            (Icons.science_outlined, 'Track every sample from submission to results'),
            (Icons.description_outlined, 'Keep thesis drafts, reviews and plagiarism reports together'),
            (Icons.cloud_sync_outlined, 'Works offline, syncs through the lab’s Google Drive'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: C.header2, borderRadius: BorderRadius.circular(10)),
                    child: Icon(icon, color: const Color(0xFF9FE3D6), size: 20),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(text, style: const TextStyle(color: Color(0xFFDCE3E0), fontSize: 15)),
                  ),
                ],
              ),
            ),
          const Spacer(),
          Text('Version ${BuildConfig.appVersion} · ${Platform.isAndroid ? 'Android' : 'Windows'}', style: const TextStyle(color: C.headerMuted, fontSize: 12)),
        ],
      ),
    );
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, c) {
          final content = Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 760 : 460),
                child: FadeUp(child: child),
              ),
            ),
          );
          if (c.maxWidth < 600) {
            return SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(padding: const EdgeInsets.fromLTRB(32, 28, 32, 0), child: const _PhoneBrand()),
                  Expanded(child: content),
                ],
              ),
            );
          }
          if (c.maxWidth < 900) return content;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 400, child: brand),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.needLab = false});
  final bool needLab;
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _busy = false;
  final _code = TextEditingController();

  Future<void> _signIn(AppState app, {bool guide = true}) async {
    // The first time, show what Google's screens look like before they appear.
    if (guide && !app.guideSeen && !Platform.isAndroid) {
      final go = await SignInGuide.show(context);
      await app.markGuideSeen();
      if (!go || !mounted) return;
    }
    setState(() => _busy = true);
    await app.signIn();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _send(AppState app) async {
    if (_code.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final ok = await app.requestToJoin(_code.text);
    if (mounted) setState(() => _busy = false);
    if (ok) _code.clear();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SetupFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.needLab ? 'Almost there' : 'Welcome', style: h1),
          gap(6),
          Text(
            widget.needLab
                ? 'Hi ${app.identity?.name.split(' ').first ?? ''}, ChemTrace can’t find your lab folder yet. Ask your supervisor or IT Support to add ${app.identity?.email ?? 'your Google email'} to ChemTrace. This screen checks again every 2 minutes.'
                : 'Sign in with the Google account your supervisor added.',
            style: const TextStyle(color: C.muted, fontSize: 15),
          ),
          gap(24),
          if (widget.needLab) ...[
            Row(
              children: [
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          await app.checkForRole();
                          if (mounted) setState(() => _busy = false);
                        },
                  child: Text(_busy ? 'Checking…' : 'Check again'),
                ),
              ],
            ),
            gap(20),
          ],
          if (!widget.needLab) ...[
            SizedBox(
              height: 50,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: C.ink,
                  side: const BorderSide(color: C.field),
                ),
                onPressed: _busy ? null : () => _signIn(app),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'G',
                      style: TextStyle(color: Color(0xFF4285F4), fontWeight: FontWeight.w800, fontSize: 20),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _busy ? (Platform.isAndroid ? 'Signing in…' : 'Finish signing in in your browser…') : 'Sign in with Google',
                      style: const TextStyle(fontSize: 15),
                    ),
                  ],
                ),
              ),
            ),
            gap(10),
            Text(
              Platform.isAndroid ? 'Pick your Google account on the next screen.' : 'Your browser opens so you can sign in. Then come back here.',
              style: tiny,
              textAlign: TextAlign.center,
            ),
            gap(14),
            if (app.driveNotTicked && !_busy)
              Container(
                key: const ValueKey('drive-not-ticked'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: C.warnBg, border: Border.all(color: C.warnLine), borderRadius: BorderRadius.circular(10)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Almost: Google Drive wasn’t ticked', style: TextStyle(fontWeight: FontWeight.w700)),
                    gap(4),
                    const Text(
                      'No harm done. Press Try again and, on Google’s last screen, tick the Google Drive box before Continue. '
                      'ChemTrace only opens the lab folders shared with you.',
                      style: small,
                    ),
                    gap(10),
                    const GuidePicture(step: 2),
                    gap(10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton(onPressed: () => _signIn(app, guide: false), child: const Text('Try again')),
                    ),
                  ],
                ),
              )
            else
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: C.warnBg, border: Border.all(color: C.warnLine), borderRadius: BorderRadius.circular(10)),
                child: const Text(
                  'Google may say it hasn’t verified ChemTrace. That is expected for a lab app: press Advanced, then Go to ChemTrace, '
                  'and tick Google Drive. ChemTrace only opens the lab folders shared with you.',
                  style: small,
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('show-guide'),
                onPressed: () async {
                  if (await SignInGuide.show(context) && mounted) await _signIn(app, guide: false);
                },
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Show me the sign-in steps with pictures'),
              ),
            ),
            gap(20),
            const Text('Forgot it, or locked out? Ask IT Support. They can move your profile to a new Google email.', style: small),
            gap(20),
          ],
          if (widget.needLab)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Have a lab code?', style: TextStyle(fontWeight: FontWeight.w700)),
                  gap(4),
                  const Text('Type the code IT Support or your supervisor gave you, like 5Ar8-34A8, to ask to join.', style: small),
                  gap(10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _code,
                          textCapitalization: TextCapitalization.none,
                          decoration: const InputDecoration(hintText: 'Lab code'),
                          onSubmitted: (_) => _send(app),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(onPressed: _busy ? null : () => _send(app), child: const Text('Send')),
                    ],
                  ),
                  if (app.joinRequestedAt != null) ...[
                    gap(10),
                    Text(
                      'Request sent ${day(app.joinRequestedAt!.millisecondsSinceEpoch)} at ${hm(app.joinRequestedAt!)}. Waiting for IT Support to give you a role.',
                      style: const TextStyle(color: C.tealText, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
          if (widget.needLab) ...[gap(16), TextButton(onPressed: app.signOut, child: const Text('Sign out'))],
          if (itTools != null && !app.sync.connected) ...[
            gap(28),
            Container(
              key: const ValueKey('new-lab'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(border: Border.all(color: C.line), borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Setting up a brand-new lab?', style: TextStyle(fontWeight: FontWeight.w700)),
                  gap(4),
                  const Text(
                    'Only for a lab that has never used ChemTrace. If your lab already uses it, just sign in above: '
                    'the IT account finds the lab by itself.',
                    style: small,
                  ),
                  gap(10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => itTools!.setupWizard())),
                      child: const Text('Set up a new lab'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class WaitingScreen extends StatefulWidget {
  const WaitingScreen({super.key});
  @override
  State<WaitingScreen> createState() => _WaitingScreenState();
}

class _WaitingScreenState extends State<WaitingScreen> {
  bool _checking = false;
  DateTime _checked = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SetupFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Hi ${app.identity?.name.split(' ').first ?? ''}, you’re signed in', style: h1),
          gap(10),
          const Text(
            'IT Support needs to give you a role (Student, Mentor or Supervisor) before you can see lab data. This is usually quick. ChemTrace checks by itself every two minutes and opens when it’s done.',
            style: TextStyle(color: C.muted, fontSize: 15, height: 1.5),
          ),
          gap(24),
          Panel(
            child: Row(
              children: [
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: C.teal)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Waiting for a role', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text('Signed in as ${app.identity?.email ?? ''} · checked ${hm(_checked)}', style: tiny),
                    ],
                  ),
                ),
              ],
            ),
          ),
          gap(16),
          Row(
            children: [
              FilledButton(
                onPressed: _checking
                    ? null
                    : () async {
                        setState(() => _checking = true);
                        await app.checkForRole();
                        if (mounted) {
                          setState(() {
                            _checking = false;
                            _checked = DateTime.now();
                          });
                        }
                      },
                child: Text(_checking ? 'Checking…' : 'Check again'),
              ),
              const SizedBox(width: 10),
              TextButton(onPressed: app.signOut, child: const Text('Sign out')),
            ],
          ),
          if (app.syncError != null) ...[gap(12), Text(app.syncError!, style: const TextStyle(color: C.red, fontSize: 13))],
        ],
      ),
    );
  }
}

class DeclinedScreen extends StatelessWidget {
  const DeclinedScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SetupFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('No access', style: h1),
          gap(10),
          Text(
            'The account ${app.identity?.email ?? ''} is not set up for this lab. If this is a mistake, ask IT Support.',
            style: const TextStyle(color: C.muted, fontSize: 15, height: 1.5),
          ),
          gap(20),
          Row(
            children: [
              FilledButton(onPressed: app.checkForRole, child: const Text('Check again')),
              const SizedBox(width: 10),
              TextButton(onPressed: app.signOut, child: const Text('Sign out')),
            ],
          ),
        ],
      ),
    );
  }
}
