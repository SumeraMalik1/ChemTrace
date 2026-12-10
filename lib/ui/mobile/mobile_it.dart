import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/config.dart';
import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/models.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets.dart';

const _idle = Duration(minutes: 2);

/// The IT console on a phone: people waiting for a role and the join code.
/// Everything else (IT code, backups, logs, moving storage, fixing records)
/// stays in the console on Windows.
class MobileItConsole extends StatefulWidget {
  const MobileItConsole({super.key});
  @override
  State<MobileItConsole> createState() => _MobileItConsoleState();
}

class _MobileItConsoleState extends State<MobileItConsole> {
  DateTime _last = DateTime.now();
  Timer? _tick;
  final Map<String, String> _pick = {};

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

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final left = _idle - DateTime.now().difference(_last);
    final pending = app.users.where((u) => u.s('role') == Role.pending).toList();
    final code = app.currentJoinCode;
    final exp = code == null ? null : JoinCode.expiry(code);
    final valid = exp != null && exp.isAfter(DateTime.now());

    return Listener(
      onPointerDown: (_) => _last = DateTime.now(),
      child: Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(
          backgroundColor: C.header,
          foregroundColor: C.bg,
          automaticallyImplyLeading: false,
          titleSpacing: 16,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('IT Support', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              Text(
                'Locks in ${left.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')} without use',
                style: const TextStyle(color: C.headerMuted, fontSize: 11),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: C.bg),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.lock_outline, size: 18),
              label: const Text('Lock'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: RefreshIndicator(
          color: C.teal,
          onRefresh: () => app.syncNow(quiet: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: [
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(child: Text('Waiting for a role', style: h2)),
                        Pill('${pending.length}', pending.isEmpty ? Tone.grey : Tone.orange),
                      ],
                    ),
                    if (pending.isEmpty) const Empty('No one is waiting.'),
                    for (final u in pending)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: const BoxDecoration(
                          border: Border(top: BorderSide(color: C.line2)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Avatar(app.nameOf(u.id), size: 34),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(app.nameOf(u.id), style: const TextStyle(fontWeight: FontWeight.w700)),
                                      Text(u.s('email'), style: tiny, overflow: TextOverflow.ellipsis),
                                      Text('Signed in ${ago(u.i('joined_at'))}${u.s('device').isEmpty ? '' : ' on ${u.s('device')}'}', style: tiny),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final r in [...Role.assignable, Role.declined])
                                  ChoiceChip(
                                    label: Text(Role.label(r)),
                                    selected: (_pick[u.id] ?? Role.student) == r,
                                    selectedColor: r == Role.declined ? Tone.red.bg : C.tealSoft,
                                    onSelected: (_) => setState(() => _pick[u.id] = r),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            FilledButton(
                              style: (_pick[u.id] ?? Role.student) == Role.declined ? FilledButton.styleFrom(backgroundColor: C.red) : null,
                              onPressed: () => app.setRole(u, _pick[u.id] ?? Role.student),
                              child: Text((_pick[u.id] ?? Role.student) == Role.declined ? 'Turn away' : 'Give role'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              gap(14),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Join code', style: h2),
                    gap(4),
                    const Text('Only for a staff phone that can’t find the lab: scan it on the sign-in screen (IT gave me a join code › Scan QR). Never give it to a student, because it opens the whole lab.', style: small),
                    gap(12),
                    if (code == null || !valid)
                      FilledButton(onPressed: app.makeJoinCode, child: const Text('Make a join code'))
                    else ...[
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          color: Colors.white,
                          child: QrImageView(data: code, size: 220, errorCorrectionLevel: QrErrorCorrectLevel.L),
                        ),
                      ),
                      gap(8),
                      Text('Works for 7 days · made ${day(int.tryParse(app.labSettings['join_made'] ?? '') ?? 0)}', style: tiny, textAlign: TextAlign.center),
                      gap(10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: code));
                                app.say('Join code copied. Send it privately, never in a public group.');
                              },
                              icon: const Icon(Icons.copy, size: 18),
                              label: const Text('Copy'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(onPressed: app.makeJoinCode, child: const Text('New code')),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              gap(14),
              const Text('IT code, backups, logs, moving storage and record fixes are in the IT console on Windows (Ctrl+Shift+F12).', style: tiny),
            ],
          ),
        ),
      ),
    );
  }
}
