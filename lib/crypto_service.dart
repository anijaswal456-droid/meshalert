import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;

class CryptoService {
  static enc.Key? _key;

  static void setPassphrase(String p) {
    final bytes = sha256.convert(utf8.encode(p)).bytes;
    _key = enc.Key(Uint8List.fromList(bytes));
  }

  static Uint8List encrypt(Uint8List plain) {
    final iv = enc.IV.fromSecureRandom(12);
    final e = enc.Encrypter(enc.AES(_key!, mode: enc.AESMode.gcm));
    final out = e.encryptBytes(plain, iv: iv);
    return Uint8List.fromList([...iv.bytes, ...out.bytes]);
  }

  // Returns null if the key is wrong or the data was changed
  static Uint8List? decrypt(Uint8List data) {
    try {
      final iv = enc.IV(Uint8List.fromList(data.sublist(0, 12)));
      final e = enc.Encrypter(enc.AES(_key!, mode: enc.AESMode.gcm));
      final out = e.decryptBytes(
          enc.Encrypted(Uint8List.fromList(data.sublist(12))),
          iv: iv);
      return Uint8List.fromList(out);
    } catch (_) {
      return null;
    }
  }
}