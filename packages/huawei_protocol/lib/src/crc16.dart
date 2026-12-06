import 'dart:typed_data';

/// CRC-16 matching Gadgetbridge CheckSums.getCRC16(byte[], int initCrc).
/// For Link Protocol v2 frames, initCrc is 0x0000.
int huaweiCrc16(Uint8List data, [int crc = 0x0000]) {
  for (final b in data) {
    crc = (((crc & 0xFFFF) >> 8) | ((crc << 8) & 0xFFFF)) & 0xFFFF;
    crc ^= (b & 0xFF);
    crc ^= ((crc & 0xFF) >> 4);
    crc ^= ((crc << 12) & 0xFFFF);
    crc ^= (((crc & 0xFF) << 5) & 0xFFFF);
  }
  return crc & 0xFFFF;
}

Uint8List huaweiCrc16Bytes(Uint8List data, [int crc = 0x0000]) {
  final c = huaweiCrc16(data, crc);
  return Uint8List.fromList([(c >> 8) & 0xFF, c & 0xFF]);
}
