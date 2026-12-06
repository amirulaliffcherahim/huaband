import 'dart:typed_data';

class HuaweiConstants {
  static const String serviceHuaweiUuid = '0000fe86-0000-1000-8000-00805f9b34fb';
  static const String charHuaweiWriteUuid = '0000fe01-0000-1000-8000-00805f9b34fb';
  static const String charHuaweiReadUuid = '0000fe02-0000-1000-8000-00805f9b34fb';
  static const String sppHuaweiUuid = '82ff3820-8411-400c-b85a-55bdb32cf060';

  static const String band11ProPrefix = 'HUAWEI Band 11 Pro-';
  static const String band11Prefix = 'HUAWEI Band 11-';

  static const String groupId =
      '7B0BC0CBCE474F6C238D9661C63400B797B166EA7849B3A370FC73A9A236E989';
  static final Uint8List keyType = Uint8List.fromList([0x00, 0x07]);

  static const int huaweiMagic = 0x5A;
  static const int protocolVersion = 0x02;

  static const int tagResult = 127;
  static const int resultSuccessInt = 0x000186A0; // 100000
  static final Uint8List resultSuccess =
      Uint8List.fromList([0x00, 0x01, 0x86, 0xA0]);

  /// `7F=000186A4` — the band's "unsupported / gated" result. Replying with
  /// this tells the band we understood the request but cannot serve it, which
  /// is different from staying silent (silence reads as a timeout).
  static const int resultUnsupportedInt = 0x000186A4;
  static final Uint8List resultUnsupported =
      Uint8List.fromList([0x00, 0x01, 0x86, 0xA4]);

  static const int cryptoTagEncryption = 124; // 0x7C
  static const int cryptoTagInitVector = 125; // 0x7D
  static const int cryptoTagCipherText = 126; // 0x7E
}
