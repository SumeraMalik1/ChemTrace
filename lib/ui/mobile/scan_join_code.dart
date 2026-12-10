import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../theme.dart';

/// Opens the camera and returns the first ChemTrace join code it sees.
Future<String?> scanJoinCode(BuildContext context) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _ScanJoinCode(), fullscreenDialog: true));

class _ScanJoinCode extends StatefulWidget {
  const _ScanJoinCode();
  @override
  State<_ScanJoinCode> createState() => _ScanJoinCodeState();
}

class _ScanJoinCodeState extends State<_ScanJoinCode> {
  bool _done = false;
  String? _wrong;

  void _detect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final v = b.rawValue?.trim();
      if (v == null || v.isEmpty) continue;
      if (v.startsWith('CT1-')) {
        _done = true;
        Navigator.of(context).pop(v);
        return;
      }
      setState(() => _wrong = 'That QR code is not a ChemTrace join code.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: C.header, foregroundColor: C.bg, title: const Text('Scan the join code')),
    body: Stack(
      children: [
        MobileScanner(
          onDetect: _detect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'ChemTrace cannot use the camera (${error.errorCode.name}). Allow camera access in the phone’s settings, or paste the code instead.',
                style: const TextStyle(color: Colors.white, fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
            child: Text(
              _wrong ?? 'Point the camera at the QR code in IT Support’s join code screen.',
              style: const TextStyle(color: Colors.white, fontSize: 14),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    ),
  );
}
