import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The secret this device uses to encrypt its copy of the lab data (the
/// local database and cached files). It is made on first run and kept in
/// the system's protected store (Windows Credential Manager / DPAPI, the
/// Android Keystore), so the files can only be read through ChemTrace on
/// this device.
class DeviceSecrets {
  /// Tests set a fixed key instead of using the system store.
  static String? testKey;

  static const _name = 'chemtrace_db_key_v1';
  static String? _cached;

  static Future<String> dbKey() async {
    if (testKey != null) return testKey!;
    if (_cached != null) return _cached!;
    const store = FlutterSecureStorage();
    var k = await store.read(key: _name);
    if (k == null || k.length < 32) {
      final r = Random.secure();
      k = List.generate(32, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await store.write(key: _name, value: k);
    }
    return _cached = k;
  }
}

/// Encrypts cached copies of lab files (AES-256-GCM). The key comes from
/// the device secret, so the cache is useless outside ChemTrace.
class FileVault {
  FileVault(String secret) : _key = SecretKey(hash.sha256.convert(utf8.encode('chemtrace-files:$secret')).bytes);
  final SecretKey _key;
  static final _algo = AesGcm.with256bits();
  static const _magic = [0x43, 0x54, 0x45, 0x31]; // "CTE1"

  Future<Uint8List> seal(List<int> plain) async {
    final box = await _algo.encrypt(plain, secretKey: _key);
    return Uint8List.fromList([..._magic, ...box.concatenation()]);
  }

  /// Returns null if the bytes were not sealed by this device.
  Future<Uint8List?> open(List<int> sealed) async {
    if (sealed.length < 4 + 12 + 16) return null;
    for (var i = 0; i < 4; i++) {
      if (sealed[i] != _magic[i]) return null;
    }
    try {
      final box = SecretBox.fromConcatenation(sealed.sublist(4), nonceLength: 12, macLength: 16);
      return Uint8List.fromList(await _algo.decrypt(box, secretKey: _key));
    } catch (_) {
      return null;
    }
  }
}
