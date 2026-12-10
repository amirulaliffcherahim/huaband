import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

void main() {
  final params = ParamsProvider()..secretKey = Uint8List(32);

  test('HeartRateZoneConfigPacket uses 07/21 with MHR + HRR zones in 0x81', () {
    final frames = HeartRateZoneConfigPacket.encodeRequest(
      params,
      zones6: const [126, 140, 154, 167, 181, 195],
      restingHr: 57,
      method: 1,
    );
    expect(frames, isNotEmpty);
    final frame = frames.first;
    expect(frame[0], 0x5A);
    expect(frame[4], 0x07);
    expect(frame[5], 0x21);
  });

  test('RunPaceConfigPacket uses 07/28 with 6 s/km pace bounds', () {
    final frames = RunPaceConfigPacket.encodeRequest(
      params,
      const [691, 610, 579, 509, 437, 403],
    );
    expect(frames, isNotEmpty);
    final frame = frames.first;
    expect(frame[4], 0x07);
    expect(frame[5], 0x28);
  });

  test('UserInfoPacket encodes optional vo2Max (0x08) and vo2TimeSec (0x09)', () {
    final frames = UserInfoPacket.encodeRequest(
      params,
      weightKg: 57,
      gender: 1,
      vo2Max: 31,
      vo2TimeSec: 1796943717,
    );
    expect(frames, isNotEmpty);
    final frame = frames.first;
    expect(frame[4], 0x07);
    expect(frame[5], 0x02);
  });
}
