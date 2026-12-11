import 'package:material_ui/material_ui.dart';

/// What only the ChemTrace IT app has. The everyday ChemTrace app never sets
/// this, and nothing else imports the IT screens, so the setup wizard and the
/// IT console are not in its program at all.
abstract class ItTools {
  /// The first-run wizard that makes a new lab.
  Widget setupWizard();

  /// Asks for the IT code, then opens the IT console.
  Future<void> openConsole(BuildContext context);
}

ItTools? _itTools;

/// Set once, by the ChemTrace IT app's main().
void useItTools(ItTools tools) => _itTools = tools;

/// For tests: back to the everyday app.
void clearItTools() => _itTools = null;

ItTools? get itTools => _itTools;
bool get isItApp => _itTools != null;
String get appTitle => isItApp ? 'ChemTrace IT' : 'ChemTrace';
