import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('HuaweiQrParser', () {
    test('parses exact live Band 11 Pro QR payload', () {
      const raw =
          'https://urldre.cloud.huawei.com/97J6mTfn5S?a=c&t=108&n=HUAWEI%20Band%2011%20Pro-877';
      final target = HuaweiQrParser.parse(raw);
      expect(target, isNotNull);
      expect(target!.btName, 'HUAWEI Band 11 Pro-877');
      expect(target.deviceType, 108);
      expect(target.action, 'c');
      expect(target.nameSuffix, '877');
      expect(target.hasTarget, isTrue);
    });

    test('parses CN URL with pid and mac', () {
      const raw =
          'https://url.cloud.huawei.com/1Lfn1eswP6?a=c&pid=1234&t=108&n=HUAWEI%20Band%2011%20Pro-C5A&m=AA:BB:CC:DD:EE:FF';
      final target = HuaweiQrParser.parse(raw);
      expect(target, isNotNull);
      expect(target!.btName, 'HUAWEI Band 11 Pro-C5A');
      expect(target.mac, 'AA:BB:CC:DD:EE:FF');
      expect(target.productId, '1234');
    });

    test('parses raw MAC and raw BT name fallbacks', () {
      final t1 = HuaweiQrParser.parse('aa-bb-cc-dd-ee-ff');
      expect(t1?.mac, 'AA:BB:CC:DD:EE:FF');

      final t2 = HuaweiQrParser.parse('HUAWEI Band 11 Pro-877');
      expect(t2?.btName, 'HUAWEI Band 11 Pro-877');
    });

    test('returns null for invalid or unrelated QR', () {
      expect(HuaweiQrParser.parse(''), isNull);
      expect(HuaweiQrParser.parse('https://example.com/hello'), isNull);
      expect(HuaweiQrParser.parse('random text'), isNull);
    });
  });
}
