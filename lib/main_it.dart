import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'ui/edition.dart';
import 'ui/it/it_unlock.dart';
import 'ui/it/setup_wizard.dart';

/// ChemTrace IT: the everyday app plus the lab setup and the IT console.
/// Built with `flutter build windows -t lib/main_it.dart`.
Future<void> main() async {
  useItTools(_It());
  await runChemTrace();
}

class _It implements ItTools {
  @override
  Widget setupWizard() => const SetupWizard();

  @override
  Future<void> openConsole(BuildContext context) => openItUnlock(context);
}
