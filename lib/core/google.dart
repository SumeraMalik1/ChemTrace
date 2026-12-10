import 'dart:convert';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'config.dart';

/// Credentials as plain JSON data. AccessCredentials.toJson() keeps the
/// AccessToken as an object, which breaks when read back without encoding.
Map<String, dynamic> credentialsJson(AccessCredentials c) => jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>;

/// Someone who signed in with Google.
class GoogleIdentity {
  GoogleIdentity(this.email, this.name);
  final String email;
  final String name;
  Map<String, String> toJson() => {'email': email, 'name': name};
  factory GoogleIdentity.fromJson(Map<String, dynamic> j) => GoogleIdentity((j['email'] as String).toLowerCase(), (j['name'] as String?) ?? '');
}

const _doneHtml = '''<!doctype html><html><head><meta charset="utf-8"><title>ChemTrace</title></head>
<body style="font-family:Segoe UI,system-ui,sans-serif;background:#F5F6F3;color:#13201C;display:flex;align-items:center;justify-content:center;height:100vh;margin:0">
<div style="background:#fff;border:1px solid #DCE0DB;border-radius:14px;padding:32px 40px;text-align:center">
<div style="font-size:22px;font-weight:700;margin-bottom:8px">You are signed in</div>
<div style="color:#46514C">You can close this tab and go back to ChemTrace.</div></div></body></html>''';

/// Google sign-in for Windows (and other desktops): the system browser opens,
/// the person signs in, and Google sends them back to the app.
class GoogleAuth {
  static const identityScopes = ['openid', 'email', 'profile'];
  static const driveScopes = [drive.DriveApi.driveFileScope, 'openid', 'email'];

  static ClientId? clientId({LabConnection? lab}) {
    if (BuildConfig.hasClient) {
      return ClientId(BuildConfig.clientId, BuildConfig.clientSecret.isEmpty ? null : BuildConfig.clientSecret);
    }
    if (lab != null && lab.clientId.isNotEmpty) {
      return ClientId(lab.clientId, lab.clientSecret.isEmpty ? null : lab.clientSecret);
    }
    return null;
  }

  static Future<AutoRefreshingAuthClient> _consent(ClientId id, List<String> scopes) {
    return clientViaUserConsent(id, scopes, (url) {
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }, customPostAuthPage: _doneHtml);
  }

  static Future<GoogleIdentity> _whoAmI(http.Client client) async {
    final r = await client.get(Uri.parse('https://openidconnect.googleapis.com/v1/userinfo'));
    if (r.statusCode != 200) throw StateError('Google did not return your account details (${r.statusCode}).');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    return GoogleIdentity((j['email'] as String).toLowerCase(), (j['name'] as String?) ?? (j['email'] as String));
  }

  /// Signs a person in. Only their name and email are used.
  static Future<GoogleIdentity> signIn(ClientId id) async {
    final client = await _consent(id, identityScopes);
    try {
      return await _whoAmI(client);
    } finally {
      client.close();
    }
  }

  /// Signs in the lab storage account with access to the files ChemTrace makes.
  static Future<(GoogleIdentity, AccessCredentials)> connectStorage(ClientId id) async {
    final client = await _consent(id, driveScopes);
    try {
      final who = await _whoAmI(client);
      return (who, client.credentials);
    } finally {
      client.close();
    }
  }

  static AutoRefreshingAuthClient storageClient(LabConnection lab, void Function(AccessCredentials) onUpdate) {
    final id = clientId(lab: lab);
    if (id == null) throw StateError('ChemTrace was built without the lab Google client. Use a join code.');
    final creds = AccessCredentials.fromJson(jsonDecode(jsonEncode(lab.credentials)) as Map<String, dynamic>);
    final c = autoRefreshingClient(id, creds, http.Client());
    c.credentialUpdates.listen(onUpdate);
    return c;
  }
}
