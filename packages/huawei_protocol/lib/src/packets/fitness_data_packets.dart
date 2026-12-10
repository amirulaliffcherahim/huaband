import 'dart:typed_data';

import '../frame.dart';
import '../tlv.dart';

class FitnessDataService {
  static const int id = 0x07;
}

class FitnessTotalsPacket {
  static const int cmdId = 0x03;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FitnessDataService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class FitnessTotalsResponse {
  final int totalSteps;
  final int totalCalories;
  final int totalDistance;

  FitnessTotalsResponse({
    required this.totalSteps,
    required this.totalCalories,
    required this.totalDistance,
  });

  factory FitnessTotalsResponse.fromTlv(HuaweiTlv tlv) {
    var steps = 0;
    var calories = 0;
    var distance = 0;
    if (!tlv.contains(0x81)) {
      return FitnessTotalsResponse(
        totalSteps: 0,
        totalCalories: 0,
        totalDistance: 0,
      );
    }
    final container = tlv.getObject(0x81);
    for (final item in container.getObjects(0x83)) {
      if (item.contains(0x05)) steps += item.getInt(0x05);
      if (item.contains(0x06)) calories += item.getShort(0x06);
      if (item.contains(0x07)) distance += item.getInt(0x07);
    }
    return FitnessTotalsResponse(
      totalSteps: steps,
      totalCalories: calories,
      totalDistance: distance,
    );
  }
}

class MessageCountPacket {
  static const int stepCmdId = 0x0A;
  static const int sleepCmdId = 0x0C;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int commandId,
    required int startEpochSec,
    required int endEpochSec,
  }) {
    final tlv = HuaweiTlv()
      ..putEmpty(0x81)
      ..putInt(0x03, startEpochSec)
      ..putInt(0x04, endEpochSec);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FitnessDataService.id,
      commandId: commandId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static int parseCount(HuaweiTlv tlv) =>
      tlv.contains(0x81) ? tlv.getObject(0x81).getShort(0x02) : 0;
}

class MessageDataPacket {
  static const int stepCmdId = 0x0B;
  static const int sleepCmdId = 0x0D;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int commandId,
    required int count,
  }) {
    final tlv = HuaweiTlv()..putTlv(0x81, HuaweiTlv()..putShort(0x02, count));
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FitnessDataService.id,
      commandId: commandId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class StepSample {
  final int timestampSec;
  final int steps;
  final int calories;
  final int distance;
  final int heartRate;
  final int spo2;
  final int restingHeartRate;

  StepSample({
    required this.timestampSec,
    this.steps = -1,
    this.calories = -1,
    this.distance = -1,
    this.heartRate = -1,
    this.spo2 = -1,
    this.restingHeartRate = -1,
  });
}

class StepDataResponse {
  final int number;
  final int baseTimestampSec;
  final List<StepSample> samples;

  StepDataResponse({
    required this.number,
    required this.baseTimestampSec,
    required this.samples,
  });

  factory StepDataResponse.fromTlv(HuaweiTlv tlv) {
    final container = tlv.getObject(0x81);
    final number = container.getShort(0x02);
    final baseTs = container.getInt(0x03);
    final samples = <StepSample>[];

    for (final sub in container.getObjects(0x84)) {
      final offsetMin = sub.getByte(0x05);
      final ts = baseTs + 60 * offsetMin;
      final data = sub.getBytes(0x06);
      samples.add(_parseSample(ts, data));
    }
    return StepDataResponse(
      number: number,
      baseTimestampSec: baseTs,
      samples: samples,
    );
  }

  static StepSample _parseSample(int ts, Uint8List data) {
    if (data.isEmpty) return StepSample(timestampSec: ts);
    var i = 0;
    final bitmap1 = data[i++] & 0xFF;
    var bitmap2 = 0;
    if ((bitmap1 & 0x80) != 0 && i < data.length) {
      bitmap2 = data[i++] & 0xFF;
    }

    var steps = -1;
    var calories = -1;
    var distance = -1;
    var hr = -1;
    var spo2 = -1;
    var rhr = -1;

    for (var bit = 1; bit < 0x80; bit <<= 1) {
      if ((bitmap1 & bit) == 0) continue;
      final isSingleByte = bit == 0x20 || bit == 0x40;
      if (isSingleByte) {
        if (i >= data.length) break;
        final val = data[i++] & 0xFF;
        if (bit == 0x40) hr = val;
      } else {
        if (i + 1 >= data.length) break;
        final val = ((data[i++] & 0xFF) << 8) | (data[i++] & 0xFF);
        if (bit == 0x02) steps = val;
        if (bit == 0x04) calories = val;
        if (bit == 0x08) distance = val;
      }
    }

    if (bitmap2 != 0) {
      for (var bit = 1; bit < 0x100; bit <<= 1) {
        if ((bitmap2 & bit) == 0) continue;
        if (i >= data.length) break;
        final val = data[i++] & 0xFF;
        if (bit == 0x01) spo2 = val;
        if (bit == 0x02) rhr = val;
      }
    }

    return StepSample(
      timestampSec: ts,
      steps: steps,
      calories: calories,
      distance: distance,
      heartRate: hr,
      spo2: spo2,
      restingHeartRate: rhr,
    );
  }
}

class SleepFrame {
  final int type;
  final Uint8List timestampBytes;

  SleepFrame({required this.type, required this.timestampBytes});
}

class SleepDataResponse {
  final int number;
  final List<SleepFrame> frames;

  SleepDataResponse({required this.number, required this.frames});

  factory SleepDataResponse.fromTlv(HuaweiTlv tlv) {
    final container = tlv.getObject(0x81);
    final number = container.getShort(0x02);
    final frames = container.getObjects(0x83).map((sub) {
      return SleepFrame(
        type: sub.getByte(0x04),
        timestampBytes: sub.getBytes(0x05),
      );
    }).toList();
    return SleepDataResponse(number: number, frames: frames);
  }
}

/// `07/02` — push athlete profile (height, weight, sex, stride) to the band.
/// Verified against official Turn 4 (`349.669 TX 07/02`).
class UserInfoPacket {
  static const int cmdId = 0x02;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    int? heightCm,
    int? weightKg,
    int? age,
    int? birthdayEncoded, // (year << 16) | (month << 8) | day
    int? gender, // 1 = male, 2 = female
    int? walkStepCm,
    int? runStepCm,
    int? vo2Max, // tag 0x08 (VO2max / Running Ability sync)
    int? vo2TimeSec, // tag 0x09 (measurement epoch seconds)
  }) {
    final tlv = HuaweiTlv();
    if (heightCm != null && heightCm > 0) tlv.putByte(0x01, heightCm.clamp(50, 250));
    if (weightKg != null && weightKg > 0) tlv.putByte(0x02, weightKg.clamp(20, 250));
    if (age != null && age > 0) tlv.putByte(0x03, age.clamp(5, 120));
    if (birthdayEncoded != null && birthdayEncoded > 0) {
      tlv.putInt(0x04, birthdayEncoded);
    }
    if (gender != null) tlv.putByte(0x05, gender);
    if (walkStepCm != null && walkStepCm > 0) tlv.putByte(0x06, walkStepCm.clamp(30, 150));
    if (runStepCm != null && runStepCm > 0) tlv.putByte(0x07, runStepCm.clamp(40, 200));
    if (vo2Max != null && vo2Max > 0) {
      tlv.putInt(0x08, vo2Max);
      if (vo2TimeSec != null && vo2TimeSec > 0) {
        tlv.putInt(0x09, vo2TimeSec);
      }
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FitnessDataService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `07/0E` — push daily activity goals to the band (verified Turn 4 `349.640`).
class FitnessGoalsPacket {
  static const int cmdId = 0x0E;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    int stepGoal = 10000,
    int calorieGoal = 500,
    int distanceGoalM = 5000,
    int activeMinGoal = 30,
  }) {
    // 07/01 step goal / 07/0E goal container matching official 81={02=goal...}
    final inner = HuaweiTlv()
      ..putShort(0x01, calorieGoal.clamp(50, 5000))
      ..putShort(0x03, activeMinGoal.clamp(10, 600))
      ..putInt(0x04, stepGoal.clamp(1000, 100000))
      ..putShort(0x05, distanceGoalM.clamp(500, 50000));
    final tlv = HuaweiTlv()..putTlv(0x81, inner);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FitnessDataService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}
