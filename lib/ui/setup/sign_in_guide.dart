import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Pictures of Google's sign-in screens, drawn here so they always match
/// what people see. Shown before the first sign-in and on request.
class SignInGuide extends StatefulWidget {
  const SignInGuide({super.key, this.startAt = 0});
  final int startAt;

  /// Shows the guide. Returns true if the person pressed "Open Google sign-in".
  static Future<bool> show(BuildContext context, {int startAt = 0}) async =>
      await showDialog<bool>(context: context, builder: (_) => SignInGuide(startAt: startAt)) ?? false;

  @override
  State<SignInGuide> createState() => _SignInGuideState();
}

const _steps = [
  ('Pick your Google account', 'Your browser opens Google. Choose the account your supervisor or IT Support added. Your password stays with Google.'),
  ('“Google hasn’t verified this app”', 'This is normal for a lab’s own app. Press Advanced, then Go to ChemTrace.'),
  ('Tick Google Drive', 'Tick the Google Drive box, then press Continue. Without it ChemTrace can’t reach your lab folder.'),
  ('Back to ChemTrace', 'Google says you can close the tab. Come back to ChemTrace: it carries on by itself.'),
];

class _SignInGuideState extends State<SignInGuide> {
  late int step = widget.startAt;

  @override
  Widget build(BuildContext context) {
    final last = step == _steps.length - 1;
    return AlertDialog(
      key: const ValueKey('signin-guide'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      title: Row(
        children: [
          Expanded(child: Text('Signing in, step ${step + 1} of ${_steps.length}', style: const TextStyle(fontSize: 13, color: C.muted))),
          IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context, false), icon: const Icon(Icons.close, size: 20)),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_steps[step].$1, style: h2),
            const SizedBox(height: 6),
            Text(_steps[step].$2, style: small),
            const SizedBox(height: 16),
            GuidePicture(step: step),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _steps.length; i++)
                  Container(
                    width: i == step ? 18 : 8,
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(color: i == step ? C.teal : C.line, borderRadius: BorderRadius.circular(4)),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (step > 0) TextButton(onPressed: () => setState(() => step--), child: const Text('Back')),
        FilledButton(
          key: const ValueKey('guide-next'),
          onPressed: () => last ? Navigator.pop(context, true) : setState(() => step++),
          child: Text(last ? 'Open Google sign-in' : 'Next'),
        ),
      ],
    );
  }
}

/// A small drawing of one of Google's screens, with the thing to press
/// circled.
class GuidePicture extends StatelessWidget {
  const GuidePicture({super.key, required this.step});
  final int step;

  static const _blue = Color(0xFF1A73E8);

  Widget _browser(Widget child) => Container(
    decoration: BoxDecoration(color: Colors.white, border: Border.all(color: C.line), borderRadius: BorderRadius.circular(12)),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 26,
          color: const Color(0xFFF1F3F4),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              for (final c in const [Color(0xFFEA4335), Color(0xFFFBBC05), Color(0xFF34A853)])
                Container(width: 8, height: 8, margin: const EdgeInsets.only(right: 5), decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  height: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                  child: const Text('accounts.google.com', style: TextStyle(fontSize: 9, color: C.muted)),
                ),
              ),
            ],
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(22, 16, 22, 18), child: child),
      ],
    ),
  );

  Widget _ring(Widget child) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(border: Border.all(color: C.amber, width: 2.5), borderRadius: BorderRadius.circular(8)),
    child: child,
  );

  Widget _g() => const Text.rich(
    TextSpan(
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      children: [
        TextSpan(text: 'G', style: TextStyle(color: Color(0xFF4285F4))),
        TextSpan(text: 'o', style: TextStyle(color: Color(0xFFEA4335))),
        TextSpan(text: 'o', style: TextStyle(color: Color(0xFFFBBC05))),
        TextSpan(text: 'g', style: TextStyle(color: Color(0xFF4285F4))),
        TextSpan(text: 'l', style: TextStyle(color: Color(0xFF34A853))),
        TextSpan(text: 'e', style: TextStyle(color: Color(0xFFEA4335))),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    const t = TextStyle(fontSize: 12, color: C.ink);
    const m = TextStyle(fontSize: 11, color: C.muted);
    switch (step) {
      case 0:
        return _browser(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _g(),
              const SizedBox(height: 6),
              const Text('Choose an account', style: TextStyle(fontSize: 16)),
              const Text('to continue to ChemTrace', style: m),
              const SizedBox(height: 12),
              _ring(
                const Row(
                  children: [
                    CircleAvatar(radius: 12, backgroundColor: C.teal, child: Text('A', style: TextStyle(color: Colors.white, fontSize: 11))),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Text('Your name', style: t), Text('you@gmail.com', style: m)],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const Row(
                children: [
                  Icon(Icons.account_circle_outlined, size: 24, color: C.muted),
                  SizedBox(width: 10),
                  Flexible(child: Text('Use another account', style: t)),
                ],
              ),
            ],
          ),
        );
      case 1:
        return _browser(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: Color(0xFFD93025), size: 22),
                  SizedBox(width: 8),
                  Flexible(child: Text('Google hasn’t verified this app', style: TextStyle(fontSize: 15))),
                ],
              ),
              const SizedBox(height: 6),
              const Text('The app is requesting access to sensitive info in your Google Account…', style: m),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  _ring(const Text('① Advanced', style: TextStyle(fontSize: 12, color: _blue, fontWeight: FontWeight.w600))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(4)),
                    child: const Text('BACK TO SAFETY', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _ring(const Text('② Go to ChemTrace (unsafe)', style: TextStyle(fontSize: 12, color: _blue, decoration: TextDecoration.underline))),
            ],
          ),
        );
      case 2:
        return _browser(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ChemTrace wants access to your Google Account', style: TextStyle(fontSize: 14)),
              const SizedBox(height: 10),
              _ring(
                const Row(
                  children: [
                    Icon(Icons.check_box, color: _blue, size: 20),
                    SizedBox(width: 8),
                    Expanded(child: Text('See, edit, create and delete all of your Google Drive files', style: t)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Cancel', style: TextStyle(fontSize: 12, color: _blue)),
                  const SizedBox(width: 16),
                  _ring(
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(4)),
                      child: const Text('Continue', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      default:
        return _browser(
          Column(
            children: [
              const Icon(Icons.check_circle, color: Color(0xFF1E6B35), size: 34),
              const SizedBox(height: 8),
              const Text('Signed in to ChemTrace', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text('You can close this tab and go back to ChemTrace.', style: m),
              const SizedBox(height: 12),
              _ring(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(color: C.teal, borderRadius: BorderRadius.circular(6)),
                      child: const Icon(Icons.science_outlined, color: Colors.white, size: 14),
                    ),
                    const SizedBox(width: 6),
                    const Flexible(child: Text('ChemTrace on the taskbar', style: t)),
                  ],
                ),
              ),
            ],
          ),
        );
    }
  }
}
