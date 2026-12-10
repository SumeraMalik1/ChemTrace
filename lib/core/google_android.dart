import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart' hide GoogleIdentity;
import 'package:http/http.dart' as http;

import 'google.dart';

/// Google answered that this app (package name and signing key) is not
/// registered as an Android OAuth client in the lab's Google Cloud project.
class AndroidSignInNotRegistered implements Exception {
  const AndroidSignInNotRegistered();
}

/// Google sign-in on Android phones. Android shows its own account picker,
/// so no browser opens. Google recognises the app by its package name and
/// signing key (the Android OAuth client in Google Cloud), so no client ID
/// is needed here.
///
/// Only the person's name and email are used. The lab's Drive is reached
/// with the lab storage account from the join code, as on Windows.
class AndroidGoogleSignIn {
  static const _scopes = ['email', 'profile'];
  static bool _ready = false;

  static Future<void> _init() async {
    if (_ready) return;
    await GoogleSignIn.instance.initialize();
    _ready = true;
  }

  static Future<GoogleIdentity> signIn() async {
    await _init();
    final GoogleSignInClientAuthorization auth;
    try {
      auth = await GoogleSignIn.instance.authorizationClient.authorizeScopes(_scopes);
    } on GoogleSignInException catch (e) {
      // Google answers UNREGISTERED_ON_API_CONSOLE (or DEVELOPER_ERROR) when
      // this app's package name and signing key are not registered as an
      // Android OAuth client in the lab's Google Cloud project.
      final text = '${e.description} ${e.details}';
      if (text.contains('UNREGISTERED_ON_API_CONSOLE') || text.contains('DEVELOPER_ERROR') || text.contains('[10]')) {
        throw const AndroidSignInNotRegistered();
      }
      if (e.code == GoogleSignInExceptionCode.clientConfigurationError || e.code == GoogleSignInExceptionCode.providerConfigurationError) {
        throw const AndroidSignInNotRegistered();
      }
      throw StateError(switch (e.code) {
        GoogleSignInExceptionCode.canceled => 'Sign-in was cancelled. Press Sign in with Google to try again.',
        _ => 'Google sign-in did not finish (${e.description ?? e.code.name}). Check the internet and try again.',
      });
    }
    final r = await http.get(Uri.parse('https://openidconnect.googleapis.com/v1/userinfo'), headers: {'Authorization': 'Bearer ${auth.accessToken}'});
    if (r.statusCode != 200) throw StateError('Google did not return your account details (${r.statusCode}).');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final email = (j['email'] as String).toLowerCase();
    return GoogleIdentity(email, (j['name'] as String?) ?? email);
  }

  /// Forgets the account on this phone, so the next sign-in asks which one.
  static Future<void> signOut() async {
    try {
      await _init();
      await GoogleSignIn.instance.disconnect();
    } catch (_) {
      // Nothing to forget.
    }
  }
}
