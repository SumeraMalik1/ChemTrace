import 'package:googleapis/drive/v3.dart' as drive;
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/google.dart';
import '../scope.dart';
import '../setup/setup.dart';
import '../theme.dart';
import '../widgets.dart';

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
    if (app.sync.connected) {
      // Setting up again here would split the lab in two.
      return SetupFrame(
        child: Column(
          key: const ValueKey('setup-refused'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('This computer already has a lab', style: h1),
            gap(10),
            const Text(
              'ChemTrace on this computer is already connected to a lab, so it won’t set up another one. '
              'To start the same lab again from empty, use the IT console › Delete data › Reset the lab instead.',
              style: TextStyle(color: C.muted, fontSize: 15, height: 1.5),
            ),
            gap(20),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back')),
            ),
          ],
        ),
      );
    }
    const labels = ['Drive account', 'Lab folder', 'Backups and alerts', 'IT code'];
    Widget body;
    switch (step) {
      case 1:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const ValueKey('new-lab-warning'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.warnBg, border: Border.all(color: C.warnLine), borderRadius: BorderRadius.circular(10)),
              child: const Text(
                'This makes a NEW, empty lab. Only do this once, for a lab that has never used ChemTrace. '
                'If your lab already uses ChemTrace, press Cancel and sign in with Google instead.',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            gap(16),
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
                text: 'You set up ChemTrace, so you are IT Support. Open the IT console with the ',
                children: [
                  TextSpan(
                    text: 'IT console',
                    style: TextStyle(fontWeight: FontWeight.w700, color: C.ink),
                  ),
                  TextSpan(text: ' button at the top of ChemTrace IT, then enter this code. The everyday ChemTrace app has no IT console at all.'),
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
    return SetupFrame(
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
        app.say('That folder is already a working ChemTrace lab. Sign in normally instead (staff computers find the lab by themselves), or pick a new folder.');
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
