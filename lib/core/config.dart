import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Lab settings baked in when the app is built (from GitHub secrets).
/// See .github/workflows/build-windows.yml.
class BuildConfig {
  static const clientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
  static const clientSecret = String.fromEnvironment('GOOGLE_CLIENT_SECRET');

  /// The lab storage account's Google email (GitHub secret LAB_EMAIL). Join
  /// requests made with the lab code are shared with it.
  static const labEmail = String.fromEnvironment('LAB_EMAIL');

  static const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');
  static const labName = 'ChemTrace';
  static const tagline = 'From Sample to Scientific Publication';
  static const defaultFolderName = 'ChemTrace Lab Data';

  static bool get hasClient => clientId.isNotEmpty;
}

/// How this device reaches the lab's storage: the Drive folder and the lab
/// storage account's sign-in. Kept on the device; shared with new installs
/// through a join code.
class LabConnection {
  LabConnection({
    required this.folderId,
    required this.folderName,
    required this.credentials,
    required this.accountEmail,
    this.clientId = '',
    this.clientSecret = '',
  });

  final String folderId;
  final String folderName;

  /// googleapis_auth AccessCredentials as JSON.
  final Map<String, dynamic> credentials;
  final String accountEmail;
  final String clientId;
  final String clientSecret;

  Map<String, dynamic> toJson() => {
    'folderId': folderId,
    'folderName': folderName,
    'credentials': credentials,
    'accountEmail': accountEmail,
    'clientId': clientId,
    'clientSecret': clientSecret,
  };

  factory LabConnection.fromJson(Map<String, dynamic> j) => LabConnection(
    folderId: j['folderId'] as String,
    folderName: (j['folderName'] as String?) ?? BuildConfig.defaultFolderName,
    credentials: Map<String, dynamic>.from(j['credentials'] as Map),
    accountEmail: (j['accountEmail'] as String?) ?? '',
    clientId: (j['clientId'] as String?) ?? '',
    clientSecret: (j['clientSecret'] as String?) ?? '',
  );

  LabConnection copyWith({String? folderId, String? folderName, Map<String, dynamic>? credentials}) => LabConnection(
    folderId: folderId ?? this.folderId,
    folderName: folderName ?? this.folderName,
    credentials: credentials ?? this.credentials,
    accountEmail: accountEmail,
    clientId: clientId,
    clientSecret: clientSecret,
  );
}

/// Join codes carry a LabConnection. They are long, so people copy and
/// paste them, or scan the QR code on a phone.
class JoinCode {
  static const _prefix = 'CT1-';
  static const validFor = Duration(days: 7);

  static String make(LabConnection c) {
    final creds = Map<String, dynamic>.from(c.credentials);
    // The access token is short-lived; the refresh token is what matters.
    creds.remove('accessToken');
    final payload = {...c.copyWith(credentials: creds).toJson(), 'exp': DateTime.now().add(validFor).millisecondsSinceEpoch};
    return _prefix + base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '');
  }

  /// Returns the connection, or throws a [FormatException] with a message
  /// that can be shown to the user.
  static LabConnection read(String code, {bool checkExpiry = true}) {
    var c = code.trim().replaceAll(RegExp(r'\s'), '');
    if (!c.startsWith(_prefix)) throw const FormatException('This is not a ChemTrace join code.');
    c = c.substring(_prefix.length);
    while (c.length % 4 != 0) {
      c += '=';
    }
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(base64Url.decode(c))) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('The join code is incomplete. Copy it again from IT Support.');
    }
    final exp = (j['exp'] as num?)?.toInt() ?? 0;
    if (checkExpiry && exp < DateTime.now().millisecondsSinceEpoch) {
      throw const FormatException('This join code has expired. Ask IT Support for a new one.');
    }
    final creds = Map<String, dynamic>.from(j['credentials'] as Map);
    creds['accessToken'] ??= {'type': 'Bearer', 'data': 'expired', 'expiry': DateTime.utc(2000).toIso8601String()};
    j['credentials'] = creds;
    return LabConnection.fromJson(j);
  }

  static DateTime? expiry(String code) {
    try {
      var c = code.substring(_prefix.length);
      while (c.length % 4 != 0) {
        c += '=';
      }
      final j = jsonDecode(utf8.decode(base64Url.decode(c))) as Map<String, dynamic>;
      return DateTime.fromMillisecondsSinceEpoch((j['exp'] as num).toInt());
    } catch (_) {
      return null;
    }
  }
}

/// The short lab code, e.g. "5Ar8-34A8". No 0/O, 1/l/I, so it's easy to
/// read out; typing it in any case works.
class LabCode {
  static const _chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';

  static String make([Random? r]) {
    final rnd = r ?? Random.secure();
    String part() => List.generate(4, (_) => _chars[rnd.nextInt(_chars.length)]).join();
    return '${part()}-${part()}';
  }

  /// Compares codes the way people type them: any case, with or without
  /// the dash and spaces.
  static String norm(String code) => code.replaceAll(RegExp(r'[\s\-]'), '').toUpperCase();

  static bool same(String a, String b) => norm(a).isNotEmpty && norm(a) == norm(b);

  static bool looksLike(String s) => norm(s).length == 8;
}

/// A name for this device in user and device lists. Android phones all call
/// themselves "localhost", so they are shown as "Android phone".
String get deviceName => Platform.isAndroid ? 'Android phone' : Platform.localHostname;
