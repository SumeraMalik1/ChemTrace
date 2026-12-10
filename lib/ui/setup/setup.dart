import 'dart:io';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/google.dart';
import '../it/it_unlock.dart';
import '../mobile/scan_join_code.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets.dart';

/// The logo and lab name at the top of the sign-in screens on a phone.
/// Tapping the logo 7 times opens IT Support.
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
      openItUnlock(context);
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
            const Text('ChemTrace', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const Text('From Sample to Scientific Publication', style: tiny),
          ],
        ),
      ),
    ],
  );
}

/// Two-panel frame used by sign-in, waiting and setup screens.
class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.wide = false});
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
                    const Text(
                      'ChemTrace',
                      style: TextStyle(color: C.bg, fontSize: 22, fontWeight: FontWeight.w700),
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
  bool _join = false;
  bool _busy = false;
  final _code = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final showJoin = _join;
    return _Frame(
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
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        await app.signIn();
                        if (mounted) setState(() => _busy = false);
                      },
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
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.warnBg, border: Border.all(color: C.warnLine), borderRadius: BorderRadius.circular(10)),
              child: const Text(
                'Google may say it hasn’t verified ChemTrace. That is expected for a lab app: press Advanced, then Go to ChemTrace, '
                'and allow Google Drive. ChemTrace only opens the lab folders shared with you.',
                style: small,
              ),
            ),
            gap(20),
            const Text('Forgot it, or locked out? Ask IT Support. They can move your profile to a new Google email.', style: small),
            gap(20),
          ],
          if (!showJoin)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: C.tealText),
                onPressed: () => setState(() => _join = true),
                icon: const Icon(Icons.vpn_key_outlined, size: 18),
                label: Text(widget.needLab ? 'Staff: IT gave me a join code' : 'IT gave me a join code'),
              ),
            )
          else
            FadeUp(
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Field(
                      'Join code',
                      hint: 'Only needed if ChemTrace says it can’t find the lab',
                      child: TextField(
                        controller: _code,
                        maxLines: 3,
                        decoration: const InputDecoration(hintText: 'CT1-…'),
                      ),
                    ),
                    gap(10),
                    if (Platform.isAndroid) ...[
                      OutlinedButton.icon(
                        onPressed: () async {
                          final scanned = await scanJoinCode(context);
                          if (scanned != null && mounted) setState(() => _code.text = scanned);
                        },
                        icon: const Icon(Icons.qr_code_scanner, size: 18),
                        label: const Text('Scan QR'),
                      ),
                      gap(10),
                    ],
                    FilledButton(
                      onPressed: () async {
                        final ok = await app.useJoinCode(_code.text);
                        if (ok && mounted) {
                          setState(() => _join = false);
                          app.say(app.identity == null ? 'Connected to the lab. Now sign in with Google.' : 'Connected to the lab.');
                        }
                      },
                      child: const Text('Connect to the lab'),
                    ),
                  ],
                ),
              ),
            ),
          if (widget.needLab) ...[gap(16), TextButton(onPressed: app.signOut, child: const Text('Sign out'))],
          if (!widget.needLab && !app.sync.connected && !Platform.isAndroid) ...[
            gap(28),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: C.muted),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SetupWizard())),
                child: const Text('Setting up the lab for the first time? IT: set up ChemTrace →'),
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
    return _Frame(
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
    return _Frame(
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

/// First-run setup. Whoever does this becomes IT Support.
class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key});
  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  int step = 1;
  bool busy = false;
  GoogleIdentity? who;
  Map<String, dynamic>? creds;
  List<drive.File> folders = [];
  String? folderId; // null = new folder
  bool backups = true;
  final _code = TextEditingController();
  final _code2 = TextEditingController();
  String? error;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    const labels = ['Drive account', 'Lab folder', 'Backups and alerts', 'IT code'];
    Widget body;
    switch (step) {
      case 1:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Connect the lab’s Google Drive', style: h2),
            gap(6),
            const Text(
              'ChemTrace keeps a copy of all data on each computer and phone, and uses one Drive folder to keep them in step. Use the lab’s own Google account, not a personal one. This account also becomes the IT Support account.',
              style: small,
            ),
            gap(16),
            if (who == null)
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        setState(() => busy = true);
                        final r = await app.setupConnectDrive();
                        if (r != null) {
                          who = r.$1;
                          creds = r.$2;
                          try {
                            folders = await app.setupListFolders(who!, creds!);
                          } catch (_) {}
                        }
                        if (mounted) setState(() => busy = false);
                      },
                icon: const Icon(Icons.login, size: 18),
                label: Text(busy ? 'Finish signing in in your browser…' : 'Sign in with Google'),
              )
            else
              Panel(
                child: Row(
                  children: [
                    Avatar(who!.name),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(who!.email, style: const TextStyle(fontWeight: FontWeight.w700)),
                          const Text(
                            'Connected',
                            style: TextStyle(color: Color(0xFF1E6B35), fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        who = null;
                        creds = null;
                      }),
                      child: const Text('Change'),
                    ),
                  ],
                ),
              ),
          ],
        );
      case 2:
        final opts = <(String?, String, String)>[
          (null, BuildConfig.defaultFolderName, 'New folder · recommended'),
          for (final f in folders) (f.id, f.name ?? '', 'Made by ChemTrace earlier'),
        ];
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Choose the lab folder', style: h2),
            gap(6),
            const Text('Every device will use this folder. IT Support can move it later.', style: small),
            gap(16),
            for (final o in opts)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: folderId == o.$1 ? C.teal : C.line, width: folderId == o.$1 ? 2 : 1),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => folderId = o.$1),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 64),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Icon(folderId == o.$1 ? Icons.radio_button_checked : Icons.radio_button_off, color: folderId == o.$1 ? C.teal : C.faint),
                          const SizedBox(width: 14),
                          const Icon(Icons.folder_outlined, color: C.muted),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(o.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text(o.$3, style: tiny),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      case 3:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Backups and alerts', style: h2),
            gap(16),
            Panel(
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: backups,
                activeThumbColor: C.teal,
                onChanged: (v) => setState(() => backups = v),
                title: const Text('Daily backup to the lab folder', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Keeps the last 30 days. IT Support can restore any of them.', style: tiny),
              ),
            ),
            gap(10),
            const Panel(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Phone and desktop notifications', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('Coming in a later version. Until then, alerts appear inside ChemTrace on the bell.', style: tiny),
                trailing: Pill('Later', Tone.grey),
              ),
            ),
          ],
        );
      case 4:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Your IT Support code', style: h2),
            gap(6),
            const Text.rich(
              TextSpan(
                style: small,
                text: 'You set up ChemTrace, so you are IT Support. The IT console is hidden from everyone. To open it, press ',
                children: [
                  TextSpan(
                    text: 'Ctrl+Shift+F12',
                    style: TextStyle(fontWeight: FontWeight.w700, color: C.ink),
                  ),
                  TextSpan(text: ' on Windows or click the ChemTrace logo 7 times, then enter this code.'),
                ],
              ),
            ),
            gap(16),
            Field(
              'IT code',
              hint: 'At least 6 digits',
              child: TextField(controller: _code, obscureText: true, keyboardType: TextInputType.number),
            ),
            gap(12),
            Field(
              'Type it again',
              child: TextField(controller: _code2, obscureText: true, keyboardType: TextInputType.number),
            ),
            gap(10),
            const Text(
              'The console also needs the lab IT Google account, so the code alone is not enough. It closes after 2 minutes without use.',
              style: tiny,
            ),
            if (error != null) ...[gap(10), Text(error!, style: const TextStyle(color: C.red, fontSize: 13))],
          ],
        );
      default:
        body = const SizedBox.shrink();
    }

    final canNext = switch (step) {
      1 => who != null,
      _ => !busy,
    };
    return _Frame(
      wide: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Set up ChemTrace', style: h1),
          gap(16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < labels.length; i++)
                Container(
                  padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
                  decoration: BoxDecoration(
                    color: step == i + 1
                        ? C.tealSoft
                        : step > i + 1
                        ? Tone.green.bg
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: step == i + 1
                              ? C.teal
                              : step > i + 1
                              ? Tone.green.strong
                              : const Color(0xFF9AA49F),
                        ),
                        child: Text(
                          step > i + 1 ? '✓' : '${i + 1}',
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        labels[i],
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: step == i + 1 ? C.tealDark : C.muted),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          gap(20),
          Panel(
            padding: const EdgeInsets.all(24),
            child: KeyedSubtree(
              key: ValueKey(step),
              child: FadeUp(child: body),
            ),
          ),
          gap(16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: () => step == 1 ? Navigator.of(context).pop() : setState(() => step--), child: Text(step == 1 ? 'Cancel' : 'Back')),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: canNext ? () => _next(app) : null,
                child: Text(
                  busy
                      ? 'Setting up…'
                      : step == 4
                      ? 'Finish setup'
                      : 'Continue',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _next(AppState app) async {
    if (step == 2 && folderId != null) {
      setState(() => busy = true);
      bool used = false;
      try {
        used = await app.setupFolderInUse(who!, creds!, folderId!);
      } catch (_) {}
      if (!mounted) return;
      setState(() => busy = false);
      if (used) {
        app.say('That folder is already a working ChemTrace lab. Ask its IT Support for a join code instead, or pick a new folder.');
        return;
      }
    }
    if (step < 4) {
      setState(() => step++);
      return;
    }
    final c = _code.text.trim();
    if (c.length < 6 || int.tryParse(c) == null) {
      setState(() => error = 'Use at least 6 digits.');
      return;
    }
    if (c != _code2.text.trim()) {
      setState(() => error = 'The two codes are different.');
      return;
    }
    setState(() {
      error = null;
      busy = true;
    });
    final name = folderId == null ? null : folders.firstWhere((f) => f.id == folderId).name;
    final ok = await app.setupFinish(who: who!, creds: creds!, existingFolderId: folderId, existingFolderName: name, dailyBackup: backups, itCode: c);
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) {
      Navigator.of(context).pop();
      app.say('ChemTrace is ready. Everyone else just installs it and signs in with Google. Give them a role in the IT console.');
    }
  }
}
