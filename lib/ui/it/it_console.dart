import 'dart:async';

import 'package:flutter/services.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/db.dart';
import '../../core/models.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets.dart';

const _idle = Duration(minutes: 2);

/// The hidden IT Support console. Closes after 2 minutes without use.
class ItConsole extends StatefulWidget {
  const ItConsole({super.key});
  @override
  State<ItConsole> createState() => _ItConsoleState();
}

class _ItConsoleState extends State<ItConsole> {
  String tab = 'accounts';
  DateTime _last = DateTime.now();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (DateTime.now().difference(_last) >= _idle) {
        _tick?.cancel();
        Navigator.of(context).pop();
        AppScope.read(context).say('IT Support closed after 2 minutes without use.');
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _touch() => _last = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final left = _idle - DateTime.now().difference(_last);
    final pending = app.users.where((u) => u.s('role') == Role.pending).length;
    final tabs = [
      ('accounts', 'Accounts', Icons.group_outlined, pending),
      ('join', 'Lab code and key', Icons.key_outlined, app.sync.labKeyNeedsUpgrade ? 1 : 0),
      ('code', 'IT code', Icons.pin_outlined, 0),
      ('move', 'Move storage', Icons.drive_file_move_outline, 0),
      ('backups', 'Backups', Icons.backup_outlined, 0),
      ('notifs', 'All notifications', Icons.notifications_none, 0),
      ('logs', 'Sync and error logs', Icons.receipt_long_outlined, app.logs.where((l) => l.s('level') == 'error' && daysSince(l.i('at')) < 1).length),
      ('replaced', 'Replaced result files', Icons.history, 0),
      ('fix', 'Fix a record', Icons.build_outlined, 0),
      ('delete', 'Delete data', Icons.delete_forever_outlined, 0),
    ];
    final body = switch (tab) {
      'accounts' => const _Accounts(),
      'join' => const _Join(),
      'code' => const _Code(),
      'move' => const _Move(),
      'backups' => const _Backups(),
      'logs' => const _Logs(),
      'notifs' => const _AllNotifications(),
      'replaced' => const _Replaced(),
      'delete' => const _Delete(),
      _ => const _Fix(),
    };
    return Listener(
      onPointerDown: (_) => _touch(),
      onPointerHover: (_) => _touch(),
      onPointerSignal: (_) => _touch(),
      child: Focus(
        onKeyEvent: (_, _) {
          _touch();
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          body: Column(
            children: [
              Container(
                color: C.header,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.shield_outlined, color: Color(0xFF9FE3D6)),
                    const SizedBox(width: 10),
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ChemTrace · IT Support',
                          style: TextStyle(color: C.bg, fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        Text('Hidden role. Not shown in any user list.', style: TextStyle(color: C.headerMuted, fontSize: 12)),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      'Locks in ${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')} without use',
                      style: const TextStyle(color: C.headerMuted, fontSize: 12),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: C.bg,
                        side: const BorderSide(color: C.headerLine),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: const Text('Lock and leave'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 240,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(right: BorderSide(color: C.line)),
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          for (final (id, text, icon, badge) in tabs)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Material(
                                color: tab == id ? C.tealSoft : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => setState(() => tab = id),
                                  child: Container(
                                    constraints: const BoxConstraints(minHeight: 44),
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    child: Row(
                                      children: [
                                        Icon(icon, size: 20, color: tab == id ? C.tealDark : C.ink2),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            text,
                                            style: TextStyle(fontWeight: tab == id ? FontWeight.w700 : FontWeight.w400, color: tab == id ? C.tealDark : C.ink2),
                                          ),
                                        ),
                                        if (badge > 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                                            decoration: BoxDecoration(color: C.amber, borderRadius: BorderRadius.circular(10)),
                                            child: Text(
                                              '$badge',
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
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(32, 26, 32, 60),
                        child: KeyedSubtree(
                          key: ValueKey(tab),
                          child: FadeUp(child: body),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- Accounts ----------

class _Accounts extends StatefulWidget {
  const _Accounts();
  @override
  State<_Accounts> createState() => _AccountsState();
}

class _AccountsState extends State<_Accounts> {
  final Map<String, String> _pick = {};
  String? _moving;
  final _newEmail = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final pending = app.users.where((u) => u.s('role') == Role.pending).toList()..sort((a, b) => a.i('joined_at').compareTo(b.i('joined_at')));
    final others = app.users.where((u) => u.s('role') != Role.pending).toList()..sort((a, b) => app.nameOf(a.id).compareTo(app.nameOf(b.id)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Accounts', style: h1),
        gap(16),
        Panel(
          border: pending.isEmpty ? null : Border.all(color: C.warnLine, width: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Waiting for a role', style: h2)),
                  Pill('${pending.length}', pending.isEmpty ? Tone.grey : Tone.orange),
                ],
              ),
              gap(4),
              const Text('These people signed in for the first time. They see a waiting screen until you give them a role.', style: small),
              if (pending.isEmpty) const Empty('Nobody is waiting.'),
              for (final u in pending)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: C.line2)),
                  ),
                  child: Row(
                    children: [
                      Avatar(app.nameOf(u.id)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(app.nameOf(u.id), style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${u.s('email')} · signed in ${ago(u.i('joined_at'))}${u.s('device').isEmpty ? '' : ' on ${u.s('device')}'}', style: tiny),
                          ],
                        ),
                      ),
                      Select<String>(
                        width: 210,
                        value: _pick[u.id] ?? Role.student,
                        items: [for (final r in Role.assignable) (r, Role.label(r))],
                        onChanged: (v) => setState(() => _pick[u.id] = v ?? Role.student),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: () => app.setRole(u, _pick[u.id] ?? Role.student), child: const Text('Give role')),
                      const SizedBox(width: 4),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: C.red),
                        onPressed: () => app.setRole(u, Role.declined),
                        child: const Text('Not from the lab'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        gap(16),
        if (_moving != null) ...[
          Panel(
            border: Border.all(color: C.teal, width: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('New Google email for ${app.nameOf(_moving!)}', style: h2),
                const Text('Samples, results, documents and history stay with the profile. Only the sign-in changes.', style: small),
                gap(10),
                TextField(
                  controller: _newEmail,
                  decoration: const InputDecoration(hintText: 'new.address@gmail.com'),
                ),
                gap(10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => setState(() => _moving = null), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () async {
                        final e = _newEmail.text.trim().toLowerCase();
                        if (!e.contains('@')) return;
                        final u = app.user(_moving!);
                        if (u != null) await app.fixRecord('users', u.id, {'email': e}, 'Google email changed from ${u.s('email')}');
                        setState(() => _moving = null);
                      },
                      child: const Text('Move profile to new email'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          gap(16),
        ],
        DataBox(
          headers: const ['Person', 'Role', 'Google account', 'Account', 'Fix'],
          flex: const [3, 3, 3, 2, 3],
          rows: [
            for (final u in others)
              [
                Text(app.nameOf(u.id), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                u.s('role') == Role.it
                    ? const Text('IT Support', style: TextStyle(fontSize: 13))
                    : Select<String>(
                        value: u.s('role'),
                        items: [
                          for (final r in [...Role.assignable, Role.declined]) (r, Role.label(r)),
                        ],
                        onChanged: (v) => v == null || v == u.s('role') ? null : app.setRole(u, v),
                      ),
                Text(u.s('email'), style: const TextStyle(fontSize: 13)),
                Pill(u.s('state') == 'disabled' ? 'Locked' : 'Active', u.s('state') == 'disabled' ? Tone.red : Tone.green, small: true),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(minimumSize: const Size(0, 32), foregroundColor: C.tealText),
                      onPressed: () => setState(() {
                        _moving = u.id;
                        _newEmail.text = u.s('email');
                      }),
                      child: const Text('Change Google email', style: TextStyle(fontSize: 12)),
                    ),
                    if (u.s('role') != Role.it)
                      TextButton(
                        style: TextButton.styleFrom(minimumSize: const Size(0, 32), foregroundColor: u.s('state') == 'disabled' ? C.tealText : C.red),
                        onPressed: () => app.fixRecord('users', u.id, {
                          'state': u.s('state') == 'disabled' ? 'active' : 'disabled',
                        }, u.s('state') == 'disabled' ? 'Unlocked' : 'Locked'),
                        child: Text(u.s('state') == 'disabled' ? 'Unlock' : 'Lock', style: const TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ],
          ],
        ),
      ],
    );
  }
}

// ---------- Join code ----------

class _Join extends StatelessWidget {
  const _Join();
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Lab code and key', style: h1),
        gap(6),
        const Text(
          'People sign in with their own Google account. Students then get only their own private folder, once you add them. '
          'Staff computers find the lab key by themselves.',
          style: small,
        ),
        gap(16),
        Panel(
          child: Row(
            children: [
              Icon(app.sync.labKeyNeedsUpgrade ? Icons.warning_amber_rounded : Icons.verified_user_outlined, color: app.sync.labKeyNeedsUpgrade ? C.amber : C.teal),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(app.sync.labKeyNeedsUpgrade ? 'The lab key needs renewing' : 'The lab key is up to date', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      app.sync.labKeyNeedsUpgrade
                          ? 'Sign in once with ${app.sync.lab?.accountEmail ?? 'the lab storage account'}. Until then staff computers can’t open what students upload. The old key is switched off.'
                          : 'Lab storage account: ${app.sync.lab?.accountEmail ?? ''}. After removing a staff member, renew the key so their computer is cut off.',
                      style: tiny,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Renew the lab key?'),
                      content: Text(
                        'Use this after removing a supervisor, mentor or IT person. The current key is switched off at once on every computer, '
                        'including theirs. Then your browser opens: sign in with ${app.sync.lab?.accountEmail ?? 'the lab storage account'} to make the new key. '
                        'Staff who are still in the lab get it by themselves at their next sync. Have that account’s password ready.',
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Renew now')),
                      ],
                    ),
                  );
                  if (ok == true) await app.renewLabKey();
                },
                child: const Text('Renew lab key'),
              ),
            ],
          ),
        ),
        gap(16),
        const Text('Lab code', style: h2),
        gap(4),
        const Text(
          'Give this code to new people (for example on WhatsApp). They sign in with their own Google account, type it, '
          'and appear under Accounts › Waiting for a role. It keeps working until you change it. '
          'You can also skip the code and add people by email.',
          style: small,
        ),
        gap(10),
        Panel(
          child: Row(
            children: [
              Expanded(
                child: app.labCode == null
                    ? const Text('There is no lab code yet.')
                    : SelectableText(app.labCode!, style: const TextStyle(fontFamily: 'Consolas', fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 2)),
              ),
              if (app.labCode != null)
                FilledButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: app.labCode!));
                    app.say('Lab code copied.');
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('Copy'),
                ),
              const SizedBox(width: 10),
              OutlinedButton(onPressed: () => app.makeLabCode(), child: Text(app.labCode == null ? 'Make a code' : 'Change code')),
            ],
          ),
        ),
        if (BuildConfig.labEmail.isEmpty) ...[
          gap(8),
          const Text(
            'This build can’t send join requests yet: add the GitHub secret LAB_EMAIL (the lab storage account’s Gmail) and build again. Until then, add people by email.',
            style: TextStyle(color: C.red, fontSize: 13),
          ),
        ],
      ],
    );
  }
}

// ---------- IT code ----------

class _Code extends StatefulWidget {
  const _Code();
  @override
  State<_Code> createState() => _CodeState();
}

class _CodeState extends State<_Code> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _err;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('IT code', style: h1),
        gap(6),
        const Text('Opens this console together with the IT Google account. 5 wrong tries lock it for 15 minutes.', style: small),
        gap(16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Field(
                'New IT code',
                hint: 'At least 6 digits',
                child: TextField(controller: _a, obscureText: true),
              ),
              gap(10),
              Field('Type it again', child: TextField(controller: _b, obscureText: true)),
              if (_err != null) ...[gap(8), Text(_err!, style: const TextStyle(color: C.red, fontSize: 13))],
              gap(12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () async {
                    final c = _a.text.trim();
                    if (c.length < 6 || int.tryParse(c) == null) return setState(() => _err = 'Use at least 6 digits.');
                    if (c != _b.text.trim()) return setState(() => _err = 'The two codes are different.');
                    await app.changeItCode(c);
                    _a.clear();
                    _b.clear();
                    setState(() => _err = null);
                  },
                  child: const Text('Change IT code'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------- Move storage ----------

class _Move extends StatefulWidget {
  const _Move();
  @override
  State<_Move> createState() => _MoveState();
}

class _MoveState extends State<_Move> {
  int step = 1;
  String target = 'folder';
  final _name = TextEditingController(text: 'ChemTrace Lab Data ${DateTime.now().year}');
  bool agree = false;
  double pct = 0;
  String status = '';
  bool running = false;
  bool done = false;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final lab = app.sync.lab;
    final opts = [
      ('folder', 'New folder in the same Drive', 'Copies everything into a fresh folder in ${lab?.accountEmail ?? 'the lab account'}', true),
      ('google', 'Another Google account', 'Coming in a later version', false),
      ('onedrive', 'Microsoft OneDrive', 'Coming in a later version', false),
      ('s3', 'Amazon S3 or compatible', 'Coming in a later version', false),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Move storage', style: h1),
        gap(16),
        Panel(
          child: Row(
            children: [
              const Icon(Icons.folder_outlined, color: C.teal),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Now using', style: tiny),
                    Text('Google Drive · ${lab?.folderName ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(lab?.accountEmail ?? '', style: tiny),
                  ],
                ),
              ),
            ],
          ),
        ),
        gap(16),
        if (done)
          Panel(
            color: Tone.green.bg,
            child: Text(
              'Switched. Every computer moves to “${_name.text.trim()}” at its next sync. The old folder is left as it is, so you can still open it in Drive.',
              style: TextStyle(color: Tone.green.fg, fontWeight: FontWeight.w600),
            ),
          )
        else if (step == 1)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Where should the lab’s data go?', style: h2),
                gap(10),
                RadioGroup<String>(
                  groupValue: target,
                  onChanged: (v) => setState(() => target = v ?? target),
                  child: Column(
                    children: [
                      for (final (id, name, sub, on) in opts)
                        Opacity(
                          opacity: on ? 1 : .55,
                          child: RadioListTile<String>(
                            value: id,
                            enabled: on,
                            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text(sub, style: tiny),
                          ),
                        ),
                    ],
                  ),
                ),
                gap(8),
                Field('Name of the new folder', child: TextField(controller: _name)),
                gap(12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(onPressed: () => setState(() => step = 2), child: const Text('Next: copy and switch')),
                ),
              ],
            ),
          )
        else
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Switch every device to “${_name.text.trim()}”', style: h2),
                gap(6),
                const Text(
                  'A backup is taken first. Then every file is copied and each computer moves over at its next sync. The old folder stays in Drive, so nothing is lost.',
                  style: small,
                ),
                gap(12),
                if (running || pct > 0) ...[
                  LinearProgressIndicator(value: pct, minHeight: 8, borderRadius: BorderRadius.circular(4), color: C.teal, backgroundColor: C.line2),
                  gap(6),
                  Text('$status ${(pct * 100).round()}%', style: tiny),
                  gap(12),
                ],
                CheckboxListTile(
                  value: agree,
                  onChanged: running ? null : (v) => setState(() => agree = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('I understand. Switch the whole lab.'),
                ),
                gap(8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: running ? null : () => setState(() => step = 1), child: const Text('Back')),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: !agree || running
                          ? null
                          : () async {
                              setState(() => running = true);
                              final ok = await app.moveToNewFolder(_name.text.trim().isEmpty ? 'ChemTrace Lab Data (moved)' : _name.text.trim(), (p, s) {
                                if (mounted) {
                                  setState(() {
                                    pct = p;
                                    status = s;
                                  });
                                }
                              });
                              if (mounted) {
                                setState(() {
                                  running = false;
                                  done = ok;
                                });
                              }
                            },
                      child: Text(running ? 'Working…' : 'Switch storage'),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------- Backups ----------

class _Backups extends StatefulWidget {
  const _Backups();
  @override
  State<_Backups> createState() => _BackupsState();
}

class _BackupsState extends State<_Backups> {
  List<drive.File>? list;
  String? err;
  drive.File? confirm;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await AppScope.read(context).listBackups();
      if (mounted) setState(() => list = l);
    } catch (e) {
      if (mounted) setState(() => err = 'Could not read the backups. Check the internet connection.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final shown = (list ?? []).where((b) => (b.name ?? '').startsWith('backup-')).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Backups', style: h1)),
            FilledButton.icon(
              onPressed: () async {
                await app.backupNow();
                await _load();
              },
              icon: const Icon(Icons.backup_outlined, size: 18),
              label: const Text('Back up now'),
            ),
          ],
        ),
        gap(6),
        Text(
          app.labSettings['daily_backup'] == '0'
              ? 'Daily backups are off.'
              : 'A backup is made every day by the first computer that syncs, and the last 30 are kept in the lab Drive folder (Backups).',
          style: small,
        ),
        gap(16),
        if (confirm != null) ...[
          Panel(
            border: Border.all(color: C.warnLine, width: 2),
            color: C.warnBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Restore the backup from ${_dateOf(confirm!)}?', style: h2),
                gap(4),
                const Text('Every device returns to that day’s data at its next sync. A backup of today is made first, so this can be undone.', style: small),
                gap(10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => setState(() => confirm = null), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: C.red),
                      onPressed: () async {
                        final b = confirm!;
                        setState(() => confirm = null);
                        await app.restoreBackup(b);
                        await _load();
                      },
                      child: const Text('Restore this backup'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          gap(16),
        ],
        if (err != null)
          Panel(
            child: Text(err!, style: const TextStyle(color: C.red)),
          ),
        if (list == null && err == null)
          const Center(
            child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()),
          ),
        if (list != null)
          DataBox(
            headers: const ['Backup', 'Size', 'Restore'],
            flex: const [4, 2, 2],
            rows: [
              for (final b in shown)
                [
                  Text(_dateOf(b), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  Text(sizeText(int.tryParse(b.size ?? '') ?? 0), style: const TextStyle(fontSize: 13)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34)),
                      onPressed: () => setState(() => confirm = b),
                      child: const Text('Restore'),
                    ),
                  ),
                ],
            ],
          ),
        if (list != null) ...[gap(8), Text('Showing ${shown.length} of 30.', style: tiny)],
      ],
    );
  }

  String _dateOf(drive.File b) => (b.name ?? '').replaceAll('backup-', '').replaceAll('.json', '');
}

// ---------- Logs ----------

/// Every notification in the lab, whoever it was for.
class _AllNotifications extends StatefulWidget {
  const _AllNotifications();
  @override
  State<_AllNotifications> createState() => _AllNotificationsState();
}

class _AllNotificationsState extends State<_AllNotifications> {
  String _role = '';
  String _who = '';

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return FutureBuilder<List<Rec>>(
      // Rebuilt whenever the app's data changes.
      key: ValueKey(app.notifications.length + app.users.length + app.logs.length),
      future: app.allNotifications(),
      builder: (context, snap) {
        final all = snap.data ?? const <Rec>[];
        final roleOf = {for (final u in app.users) u.id: u.s('role')};
        String roleFor(Rec n) => n.s('role').isNotEmpty ? n.s('role') : (roleOf[n.s('user_id')] ?? '');
        final list = all.where((n) => (_role.isEmpty || roleFor(n) == _role) && (_who.isEmpty || n.s('user_id') == _who)).toList();
        final people = {for (final n in all) n.s('user_id')}.toList()..sort((a, b) => app.nameOf(a).compareTo(app.nameOf(b)));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('All notifications', style: h1),
            gap(4),
            const Text('Every notification sent in the lab, to anyone. People only see their own, for the role they have now.', style: small),
            gap(16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 200,
                  child: Select<String>(
                    value: _role,
                    items: [('', 'All roles'), for (final r in [Role.student, Role.mentor, Role.supervisor, Role.it, Role.pending]) (r, Role.label(r))],
                    onChanged: (v) => setState(() => _role = v ?? ''),
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: Select<String>(
                    value: people.contains(_who) ? _who : '',
                    items: [('', 'Everyone'), for (final id in people) (id, app.nameOf(id))],
                    onChanged: (v) => setState(() => _who = v ?? ''),
                  ),
                ),
                Text('${list.length} shown', style: tiny),
                if (list.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: Text('Remove ${list.length} notifications?'),
                          content: const Text('They go for everyone, on every computer, at the next sync.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
                          ],
                        ),
                      );
                      if (ok == true) {
                        await app.wipeNotifications(list);
                        if (mounted) setState(() {});
                      }
                    },
                    icon: const Icon(Icons.clear_all, size: 18),
                    label: const Text('Remove the ones shown'),
                  ),
              ],
            ),
            gap(16),
            if (list.isEmpty)
              const Panel(child: Empty('No notifications.'))
            else
              DataBox(
                headers: const ['When', 'To', 'Role', 'Notification', 'Read'],
                flex: const [2, 3, 2, 6, 1],
                rows: [
                  for (final n in list.take(500))
                    [
                      Text('${day(n.i('at'))} ${hm(DateTime.fromMillisecondsSinceEpoch(n.i('at')))}', style: const TextStyle(fontSize: 13)),
                      Text(app.nameOf(n.s('user_id')), style: const TextStyle(fontSize: 13)),
                      Text(Role.label(roleFor(n)), style: const TextStyle(fontSize: 13)),
                      Text('${n.s('title')}${n.s('body').isEmpty ? '' : ' · ${n.s('body')}'}', style: const TextStyle(fontSize: 13)),
                      Text(n.b('read') ? 'Yes' : 'No', style: const TextStyle(fontSize: 13)),
                    ],
                ],
              ),
          ],
        );
      },
    );
  }
}

class _Logs extends StatelessWidget {
  const _Logs();
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final errs = app.logs.where((l) => l.s('level') == 'error' && daysSince(l.i('at')) < 1).length;
    final devName = {for (final d in app.devices) d.id: d.s('name')};
    final recent = app.devices.where((d) => daysSince(d.i('last_sync')) < 30).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Sync and error logs', style: h1),
        gap(16),
        AutoGrid(
          minWidth: 220,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Devices syncing', style: tiny),
                  Text('${recent.length}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                  Text(
                    '${recent.where((d) => d.s('platform') == 'windows').length} Windows · ${recent.where((d) => d.s('platform') == 'android').length} Android',
                    style: tiny,
                  ),
                ],
              ),
            ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('This computer last synced', style: tiny),
                  Text(app.lastSync == null ? '—' : hm(app.lastSync!), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                  Text(app.syncError ?? 'No problems', style: tiny, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Problems today', style: tiny),
                  Text(
                    '$errs',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: errs > 0 ? C.red : C.ink),
                  ),
                  const Text('sync and uploads', style: tiny),
                ],
              ),
            ),
          ],
        ),
        gap(16),
        const Text('Devices', style: h2),
        gap(8),
        DataBox(
          headers: const ['Device', 'Person', 'Last seen', 'Version'],
          flex: const [3, 3, 2, 1],
          rows: [
            for (final d in app.devices.toList()..sort((a, b) => b.i('last_sync').compareTo(a.i('last_sync'))))
              [
                Text('${d.s('name')} (${d.s('platform')})', style: const TextStyle(fontSize: 13)),
                Text(d.s('user_email'), style: const TextStyle(fontSize: 13)),
                Text(ago(d.i('last_sync')), style: const TextStyle(fontSize: 13)),
                Text(d.s('app_version'), style: const TextStyle(fontSize: 13)),
              ],
          ],
        ),
        gap(16),
        const Text('Log', style: h2),
        gap(8),
        DataBox(
          headers: const ['Time', 'Level', 'Device', 'What happened'],
          flex: const [2, 1, 2, 6],
          rows: [
            for (final l in app.logs.take(100))
              [
                Text('${day(l.i('at'))} ${hm(DateTime.fromMillisecondsSinceEpoch(l.i('at')))}', style: const TextStyle(fontSize: 12)),
                Pill(
                  l.s('level'),
                  l.s('level') == 'error'
                      ? Tone.red
                      : l.s('level') == 'warning'
                      ? Tone.orange
                      : Tone.grey,
                  small: true,
                ),
                Text(devName[l.s('device')] ?? l.s('device'), style: const TextStyle(fontSize: 12)),
                Text(l.s('message'), style: const TextStyle(fontSize: 12)),
              ],
          ],
        ),
      ],
    );
  }
}

// ---------- Replaced result files ----------

class _Replaced extends StatelessWidget {
  const _Replaced();
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = <(Rec, int, Map<String, dynamic>)>[];
    for (final t in app.tests) {
      final r = t.list('replaced_json');
      for (var i = 0; i < r.length; i++) {
        rows.add((t, i, Map<String, dynamic>.from(r[i] as Map)));
      }
    }
    rows.sort((a, b) => ((b.$3['replaced_at'] as num?) ?? 0).compareTo((a.$3['replaced_at'] as num?) ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Replaced result files', style: h1),
        gap(6),
        const Text('When the mentor replaces a wrong result, the old file is kept here. Only Admin / Supervisor and IT can see it.', style: small),
        gap(16),
        if (rows.isEmpty)
          const Panel(child: Empty('No result files have been replaced.'))
        else
          DataBox(
            headers: const ['Old file', 'Sample · test', 'Replaced by', 'Action'],
            flex: const [3, 4, 2, 3],
            rows: [
              for (final (t, i, f) in rows)
                [
                  Text('${f['n']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  Text('${app.sample(t.s('sample_id'))?.s('compound') ?? ''} · ${t.s('tech')}', style: const TextStyle(fontSize: 13)),
                  Text('${app.nameOf('${f['replaced_by']}')} · ${day((f['replaced_at'] as num?)?.toInt() ?? 0)}', style: const TextStyle(fontSize: 12)),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton(onPressed: () => app.openFile(f), child: const Text('Download')),
                      TextButton(onPressed: () => app.putBack(t, i), child: const Text('Put back')),
                    ],
                  ),
                ],
            ],
          ),
      ],
    );
  }
}

// ---------- Fix a record ----------

class _Fix extends StatefulWidget {
  const _Fix();
  @override
  State<_Fix> createState() => _FixState();
}

class _FixState extends State<_Fix> {
  String? sampleId;
  final _name = TextEditingController();
  String? owner;
  final Map<String, int> stage = {};
  final _reason = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.sample(sampleId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Fix a record', style: h1),
        gap(6),
        const Text('Correct a sample that was saved wrongly. Every fix is logged with your reason.', style: small),
        gap(16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Field(
                'Sample',
                child: Select<String>(
                  value: sampleId,
                  items: [for (final x in app.samples) (x.id, '${x.s('compound')} · ${app.nameOf(x.s('owner_id'))}')],
                  onChanged: (v) => setState(() {
                    sampleId = v;
                    final x = app.sample(v);
                    _name.text = x?.s('compound') ?? '';
                    owner = x?.s('owner_id');
                    stage.clear();
                  }),
                ),
              ),
              if (s != null) ...[
                gap(6),
                Text('Created ${day(s.i('created_at'))} by ${app.nameOf(s.s('owner_id'))}', style: tiny),
                gap(12),
                Field('Sample name', child: TextField(controller: _name)),
                gap(12),
                Field(
                  'Owner',
                  child: Select<String>(
                    value: owner,
                    items: [for (final u in app.scholars) (u.id, app.nameOf(u.id))],
                    onChanged: (v) => setState(() => owner = v),
                  ),
                ),
                gap(12),
                for (final t in app.testsOf(s.id))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(width: 160, child: Text('${t.s('tech')} stage', style: label)),
                        Select<int>(
                          width: 220,
                          value: stage[t.id] ?? t.i('stage'),
                          items: [for (var i = 0; i < kStages.length; i++) (i, kStages[i])],
                          onChanged: (v) => setState(() => stage[t.id] = v ?? t.i('stage')),
                        ),
                      ],
                    ),
                  ),
                gap(8),
                Field('Reason for the change', child: TextField(controller: _reason)),
                gap(12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () async {
                      if (_reason.text.trim().isEmpty) {
                        app.say('Write a reason first. It goes in the log.');
                        return;
                      }
                      await app.fixRecord('samples', s.id, {'compound': _name.text.trim(), 'owner_id': owner ?? s.s('owner_id')}, _reason.text.trim());
                      for (final e in stage.entries) {
                        await app.fixRecord('tests', e.key, {'stage': e.value}, _reason.text.trim());
                      }
                      _reason.clear();
                    },
                    child: const Text('Save fix'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ---------- Delete data ----------

/// Asks the person to type [word] before a permanent delete.
Future<bool> confirmTyped(
  BuildContext context, {
  required String title,
  required String body,
  String word = 'DELETE',
  String action = 'Delete for good',
}) async {
  final c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(body, style: small),
              gap(10),
              Text(
                'This cannot be undone, except by restoring an older backup. Type $word to confirm.',
                style: const TextStyle(fontSize: 13, color: C.red, fontWeight: FontWeight.w600),
              ),
              gap(10),
              TextField(
                controller: c,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(hintText: word),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.red),
            onPressed: c.text.trim() == word ? () => Navigator.pop(context, true) : null,
            child: Text(action),
          ),
        ],
      ),
    ),
  );
  return ok == true;
}

class _Delete extends StatefulWidget {
  const _Delete();
  @override
  State<_Delete> createState() => _DeleteState();
}

class _DeleteState extends State<_Delete> {
  String table = 'samples';
  final _q = TextEditingController();
  bool people = false, lists = false, backups = false, busy = false;

  static const kinds = [
    ('samples', 'Samples (with their tests and result files)'),
    ('tests', 'Single tests and their result files'),
    ('docs', 'Theses and articles (with their files)'),
    ('users', 'People (with everything they made)'),
    ('labs', 'Laboratories'),
    ('catalog', 'Test types'),
    ('statuses', 'Work statuses'),
    ('status_requests', 'Status requests'),
  ];

  List<(Rec, String, String)> _rows(AppState app) {
    final out = <(Rec, String, String)>[];
    switch (table) {
      case 'samples':
        for (final r in app.samples) {
          out.add((r, r.s('compound'), '${app.nameOf(r.s('owner_id'))} · ${day(r.i('created_at'))}'));
        }
      case 'tests':
        for (final r in app.tests) {
          out.add((
            r,
            '${r.s('tech')} · ${app.sample(r.s('sample_id'))?.s('compound') ?? ''}',
            '${kStages[r.i('stage').clamp(0, 2)]} · ${r.list('files_json').length} files',
          ));
        }
      case 'docs':
        for (final r in app.docs) {
          out.add((r, r.s('title'), '${app.nameOf(r.s('owner_id'))} · ${r.s('kind')}'));
        }
      case 'users':
        for (final r in app.users.where((u) => u.s('role') != Role.it)) {
          out.add((r, app.nameOf(r.id), '${r.s('email')} · ${Role.label(r.s('role'))}'));
        }
      case 'labs':
        for (final r in app.labs) {
          out.add((r, r.s('name'), r.s('place')));
        }
      case 'catalog':
        for (final r in app.catalog) {
          out.add((r, r.s('name'), r.b('active') ? 'On the Submit form' : 'Removed from the form'));
        }
      case 'statuses':
        for (final r in app.statuses) {
          out.add((r, app.nameOf(r.id), r.s('text')));
        }
      case 'status_requests':
        for (final r in app.requests) {
          out.add((r, r.s('item'), '${app.nameOf(r.s('scholar_id'))} · ${day(r.i('at'))}'));
        }
    }
    final q = _q.text.trim().toLowerCase();
    return out.where((e) => q.isEmpty || '${e.$2} ${e.$3}'.toLowerCase().contains(q)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = _rows(app);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Delete data', style: h1),
        gap(6),
        const Text(
          'Deletes for good, on every computer and in the lab Drive, including stored files. Use it to clear test entries. Every delete is written to the log.',
          style: small,
        ),
        gap(16),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            SizedBox(
              width: 380,
              child: Field(
                'What to delete',
                child: Select<String>(value: table, items: kinds, onChanged: (v) => setState(() => table = v ?? table)),
              ),
            ),
            SizedBox(
              width: 300,
              child: Field(
                'Search',
                child: TextField(
                  controller: _q,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(hintText: 'Name, email, title…'),
                ),
              ),
            ),
          ],
        ),
        gap(12),
        if (rows.isEmpty)
          const Panel(child: Empty('Nothing here.'))
        else
          DataBox(
            headers: const ['Item', 'Details', ''],
            flex: const [4, 4, 2],
            rows: [
              for (final (r, title, sub) in rows.take(300))
                [
                  Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  Text(
                    sub,
                    style: const TextStyle(fontSize: 12, color: C.muted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: C.red, minimumSize: const Size(0, 34)),
                      onPressed: busy
                          ? null
                          : () async {
                              final ok = await confirmTyped(context, title: 'Delete “$title”?', body: app.deleteSummary(table, r.id));
                              if (!ok) return;
                              setState(() => busy = true);
                              await app.deleteForGood(table, r.id);
                              if (mounted) setState(() => busy = false);
                            },
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete'),
                    ),
                  ),
                ],
            ],
          ),
        gap(28),
        Panel(
          border: Border.all(color: C.red, width: 1.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Reset the lab', style: h2),
              gap(4),
              const Text(
                'Clears all samples, tests, results, theses and articles, statuses, requests, notifications, logs and every stored file. The IT account and lab settings stay.',
                style: small,
              ),
              gap(8),
              CheckboxListTile(
                value: people,
                onChanged: (v) => setState(() => people = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text('Also remove all people (they sign in again and wait for a role)'),
              ),
              CheckboxListTile(
                value: lists,
                onChanged: (v) => setState(() => lists = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text('Also remove the list of test types and laboratories'),
              ),
              CheckboxListTile(
                value: backups,
                onChanged: (v) => setState(() => backups = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text('Also delete old backups (otherwise they can still bring the test data back)'),
              ),
              gap(8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: C.red),
                  onPressed: busy
                      ? null
                      : () async {
                          final ok = await confirmTyped(
                            context,
                            title: 'Reset the whole lab?',
                            body: 'Every computer gets the empty lab at its next sync.',
                            word: 'RESET',
                            action: 'Reset the lab',
                          );
                          if (!ok) return;
                          setState(() => busy = true);
                          await app.resetLab(people: people, lists: lists, backups: backups);
                          if (mounted) setState(() => busy = false);
                        },
                  icon: busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.restart_alt, size: 18),
                  label: const Text('Reset the lab'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
