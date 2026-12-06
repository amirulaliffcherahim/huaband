import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as dart_crypto;
import 'package:pointycastle/export.dart';

class HuaweiCryptoException implements Exception {
  final String message;
  HuaweiCryptoException(this.message);
  @override
  String toString() => 'HuaweiCryptoException: $message';
}

class HuaweiCrypto {
  static final Uint8List secretKey1V1 = Uint8List.fromList([
    0x6F, 0x75, 0x6A, 0x79, 0x6D, 0x77, 0x71, 0x34,
    0x63, 0x6C, 0x76, 0x39, 0x33, 0x37, 0x38, 0x79,
  ]);
  static final Uint8List secretKey2V1 = Uint8List.fromList([
    0x62, 0x31, 0x30, 0x6A, 0x67, 0x66, 0x64, 0x39,
    0x79, 0x37, 0x76, 0x73, 0x75, 0x64, 0x61, 0x39,
  ]);
  static final Uint8List secretKey1V23 = Uint8List.fromList([
    0x55, 0x53, 0x86, 0xFC, 0x63, 0x20, 0x07, 0xAA,
    0x86, 0x49, 0x35, 0x22, 0xB8, 0x6A, 0xE2, 0x5C,
  ]);
  static final Uint8List secretKey2V23 = Uint8List.fromList([
    0x33, 0x07, 0x9B, 0xC5, 0x7A, 0x88, 0x6D, 0x3C,
    0xF5, 0x61, 0x37, 0x09, 0x6F, 0x22, 0x80, 0x00,
  ]);

  static final Uint8List digestSecretV1 = Uint8List.fromList([
    0x70, 0xFB, 0x6C, 0x24, 0x03, 0x5F, 0xDB, 0x55,
    0x2F, 0x38, 0x89, 0x8A, 0xEE, 0xDE, 0x3F, 0x69,
  ]);
  static final Uint8List digestSecretV2 = Uint8List.fromList([
    0x93, 0xAC, 0xDE, 0xF7, 0x6A, 0xCB, 0x09, 0x85,
    0x7D, 0xBF, 0xE5, 0x26, 0x1A, 0xAB, 0xCD, 0x78,
  ]);
  static final Uint8List digestSecretV3 = Uint8List.fromList([
    0x9C, 0x27, 0x63, 0xA9, 0xCC, 0xE1, 0x34, 0x76,
    0x6D, 0xE3, 0xFF, 0x61, 0x18, 0x20, 0x05, 0x53,
  ]);

  static final Uint8List messageResponse = Uint8List.fromList([0x01, 0x10]);
  static final Uint8List messageChallenge = Uint8List.fromList([0x01, 0x00]);
  static final Uint8List messageChallengeV4 = Uint8List.fromList([0x04, 0x00]);

  static const int encryptionCounterMax = 0xFFFFFFFF;

  final int authVersion;
  final int deviceSupportType;
  final int authAlgo;
  final int authMode;

  static final Random _secureRandom = Random.secure();

  HuaweiCrypto({
    required this.authVersion,
    this.deviceSupportType = 0,
    this.authAlgo = 0,
    this.authMode = 0,
  });

  static Uint8List generateNonce([int length = 16]) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _secureRandom.nextInt(256);
    }
    return out;
  }

  static String hexUpper(Uint8List bytes) {
    const chars = '0123456789ABCDEF';
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(chars[(b >> 4) & 0xF]);
      buf.write(chars[b & 0xF]);
    }
    return buf.toString();
  }

  static String hexLower(Uint8List bytes) => hexUpper(bytes).toLowerCase();

  static Uint8List hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'[\s:-]'), '');
    final out = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static Uint8List sha256(Uint8List data) {
    return Uint8List.fromList(dart_crypto.sha256.convert(data).bytes);
  }

  static Uint8List hmacSha256(Uint8List secretKey, Uint8List message) {
    final hmac = dart_crypto.Hmac(dart_crypto.sha256, secretKey);
    return Uint8List.fromList(hmac.convert(message).bytes);
  }

  static Uint8List pbkdf2Sha256(
    String password,
    String salt,
    int iterations,
    int keyBits,
  ) {
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64));
    derivator.init(Pbkdf2Parameters(
      Uint8List.fromList(utf8.encode(salt)),
      iterations,
      keyBits ~/ 8,
    ));
    return derivator.process(Uint8List.fromList(utf8.encode(password)));
  }

  static Uint8List hkdfSha256(
    Uint8List secretKey,
    Uint8List salt,
    Uint8List info,
    int outputLength,
  ) {
    final prk = hmacSha256(salt, secretKey);
    const hashLen = 32;
    final n = (outputLength + hashLen - 1) ~/ hashLen;
    final out = BytesBuilder(copy: false);
    var prev = Uint8List(0);
    for (var round = 1; round <= n; round++) {
      final input = BytesBuilder(copy: false)
        ..add(prev)
        ..add(info)
        ..addByte(round);
      prev = hmacSha256(prk, input.toBytes());
      out.add(prev);
    }
    return Uint8List.sublistView(out.toBytes(), 0, outputLength);
  }

  Uint8List _getDigestSecret() {
    if (authVersion == 1 || authVersion == 4) {
      return Uint8List.fromList(digestSecretV1);
    } else if (authVersion == 2) {
      return Uint8List.fromList(digestSecretV2);
    } else {
      return Uint8List.fromList(digestSecretV3);
    }
  }

  Uint8List computeDigest(Uint8List message, Uint8List nonce) {
    final secret = _getDigestSecret();
    final msgToDigest = Uint8List(16 + message.length)
      ..setRange(0, 16, secret)
      ..setRange(16, 16 + message.length, message);
    final step1 = hmacSha256(msgToDigest, nonce);
    final step2 = hmacSha256(step1, nonce);
    return Uint8List(64)
      ..setRange(0, 32, step2)
      ..setRange(32, 64, step1);
  }

  Uint8List computeDigestHiChainLite(
    Uint8List message,
    Uint8List key,
    Uint8List nonce,
  ) {
    final hashKey = sha256(Uint8List.fromList(utf8.encode(hexUpper(key))));
    final secret = _getDigestSecret();
    for (var i = 0; i < secret.length; i++) {
      secret[i] = (hashKey[i] ^ secret[i]) & 0xFF;
    }
    final msgToDigest = Uint8List(18)
      ..setRange(0, 16, secret)
      ..setRange(16, 18, message);
    final Uint8List step1;
    if (authAlgo == 0x01) {
      step1 = pbkdf2Sha256(
        hexUpper(msgToDigest),
        hexUpper(nonce),
        0x3E8,
        0x100,
      );
    } else {
      step1 = hmacSha256(msgToDigest, nonce);
    }
    final step2 = hmacSha256(step1, nonce);
    return Uint8List(64)
      ..setRange(0, 32, step2)
      ..setRange(32, 64, step1);
  }

  Uint8List? digestChallenge(Uint8List? secretKey, Uint8List nonce) {
    if (authMode == 0x02) {
      if (secretKey == null) return null;
      if (authVersion == 0x02) {
        final key = Uint8List(18)
          ..setRange(0, secretKey.length, secretKey)
          ..setRange(secretKey.length, secretKey.length + 2, messageChallenge);
        final mac = hmacSha256(key, nonce);
        return Uint8List(64)
          ..setRange(0, 32, mac)
          ..setRange(32, 32 + key.length, key);
      }
      return computeDigestHiChainLite(messageChallenge, secretKey, nonce);
    }
    if (authVersion == 4) {
      return computeDigest(messageChallengeV4, nonce);
    }
    return computeDigest(messageChallenge, nonce);
  }

  Uint8List? digestResponse(Uint8List? secretKey, Uint8List nonce) {
    if (authMode == 0x02) {
      if (secretKey == null) return null;
      if (authVersion == 0x02) {
        final key = Uint8List(18)
          ..setRange(0, secretKey.length, secretKey)
          ..setRange(secretKey.length, secretKey.length + 2, messageResponse);
        final mac = hmacSha256(key, nonce);
        return Uint8List(64)
          ..setRange(0, 32, mac)
          ..setRange(32, 32 + key.length, key);
      }
      return computeDigestHiChainLite(messageResponse, secretKey, nonce);
    }
    return computeDigest(messageResponse, nonce);
  }

  static ({Uint8List iv, int nextCounter}) initializationVector(int counter) {
    final next = (counter == encryptionCounterMax) ? 1 : (counter + 1);
    final iv = Uint8List(16);
    iv.setRange(0, 12, generateNonce(12));
    final bd = ByteData(8)..setInt64(0, next, Endian.big);
    iv.setRange(12, 16, bd.buffer.asUint8List(), 4);
    return (iv: iv, nextCounter: next & 0xFFFFFFFF);
  }

  Uint8List createSecretKey(String macAddress) {
    final s1 = (authVersion == 1) ? secretKey1V1 : secretKey1V23;
    final s2 = (authVersion == 1) ? secretKey2V1 : secretKey2V23;
    final macKey = utf8.encode('${macAddress.replaceAll(':', '')}0000');

    final mixed = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      mixed[i] = (((s1[i] << 4) ^ s2[i]) & 0xFF);
    }
    final mixedHash = sha256(mixed);
    final finalMixed = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      finalMixed[i] = (((mixedHash[i] >> 6) ^ macKey[i]) & 0xFF);
    }
    final finalHash = sha256(finalMixed);
    return Uint8List.sublistView(finalHash, 0, 16);
  }

  Uint8List decryptPinCode(int encryptMethod, Uint8List message, Uint8List iv) {
    final secretKey = _getDigestSecret();
    return decrypt(encryptMethod == 0x01, message, secretKey, iv);
  }

  static Uint8List encrypt(
    bool useGcm,
    Uint8List message,
    Uint8List key,
    Uint8List iv, {
    Uint8List? aad,
  }) {
    try {
      if (useGcm) {
        final cipher = GCMBlockCipher(AESEngine())
          ..init(
            true,
            AEADParameters(
              KeyParameter(key),
              128,
              iv,
              aad ?? Uint8List(0),
            ),
          );
        return cipher.process(message);
      } else {
        final cipher = PaddedBlockCipherImpl(
          PKCS7Padding(),
          CBCBlockCipher(AESEngine()),
        )..init(
            true,
            PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
              ParametersWithIV<KeyParameter>(KeyParameter(key), iv),
              null,
            ),
          );
        return cipher.process(message);
      }
    } catch (e) {
      throw HuaweiCryptoException('Encrypt failed: $e');
    }
  }

  static Uint8List decrypt(
    bool useGcm,
    Uint8List message,
    Uint8List key,
    Uint8List iv, {
    Uint8List? aad,
  }) {
    try {
      if (useGcm) {
        final cipher = GCMBlockCipher(AESEngine())
          ..init(
            false,
            AEADParameters(
              KeyParameter(key),
              128,
              iv,
              aad ?? Uint8List(0),
            ),
          );
        return cipher.process(message);
      } else {
        final cipher = PaddedBlockCipherImpl(
          PKCS7Padding(),
          CBCBlockCipher(AESEngine()),
        )..init(
            false,
            PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
              ParametersWithIV<KeyParameter>(KeyParameter(key), iv),
              null,
            ),
          );
        return cipher.process(message);
      }
    } catch (e) {
      throw HuaweiCryptoException('Decrypt failed: $e');
    }
  }
}
