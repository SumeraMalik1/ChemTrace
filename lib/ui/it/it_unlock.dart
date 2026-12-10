import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import '../theme.dart';
import '../mobile/mobile_it.dart';
import '../mobile/mobile_shell.dart';
import 'it_console.dart';

Future<void> openItUnlock(BuildContext context) async {
  final ok = await showDialog<bool>(context: context, builder: (_) => const _ItUnlock());
  if (ok == true && context.mounted) {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => isPhoneLayout(context) ? const MobileItConsole() : const ItConsole(), fullscreenDialog: true));
  }
}

class _ItUnlock extends StatefulWidget {
  const _ItUnlock();
  @override
  State<_ItUnlock> createState() => _ItUnlockState();
}

class _ItUnlockState extends State<_ItUnlock> {
  final _code = TextEditingController();
  String? _err;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final acc = app.isItAccount;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.shield_outlined, color: C.teal),
          SizedBox(width: 10),
          Text('IT Support'),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(acc ? Icons.check_circle : Icons.cancel, size: 20, color: acc ? const Color(0xFF1E6B35) : C.red),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    acc ? 'Signed in with the lab IT Google account' : 'Not signed in with the lab IT Google account',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _code,
              autofocus: true,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'IT code'),
              onSubmitted: (_) => _unlock(),
            ),
            if (_err != null) ...[const SizedBox(height: 8), Text(_err!, style: const TextStyle(color: C.red, fontSize: 13))],
            const SizedBox(height: 12),
            const Text(
              'Needs the IT code and the lab’s IT Google account. 5 wrong tries lock it for 15 minutes. The console closes after 2 minutes without use.',
              style: tiny,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _unlock, child: const Text('Unlock')),
      ],
    );
  }

  Future<void> _unlock() async {
    setState(() => _busy = true);
    final err = await AppScope.read(context).checkItCode(_code.text.trim());
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _err = err;
        _busy = false;
        _code.clear();
      });
    }
  }
}
