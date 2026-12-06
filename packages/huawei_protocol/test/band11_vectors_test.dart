import 'dart:convert';
import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('Band 11 Pro live vectors (clean-20261202-144809.json)', () {
    test('01/01 LinkParams, 01/2C PinCode decrypt, and 01/28 Step-1 token verify', () {
      final params = ParamsProvider()..transactionsCrypted = false;
      final codec = HuaweiFrameCodec();

      // 1. LinkParams RX
      final lpRx = HuaweiCrypto.hexToBytes(
        '5a0035000101010102020203fe030202020402000005120001aff454c0d0b7829d964b18a8c21fef1b0701040901000d01000f0101100100b9ba',
      );
      final lpPkts = codec.feedChunk(lpRx, params);
      expect(lpPkts.length, 1);
      final lp = LinkParamsResponse.fromTlv(lpPkts[0].tlv!);
      expect(lp.protocolVersion, 2);
      expect(lp.sliceSize, 1022);
      expect(lp.mtu, 514);
      expect(lp.authVersion, 1);
      expect(lp.deviceSupportType, 4);
      expect(lp.encryptMethod, 0);

      params.authVersion = lp.authVersion;
      params.deviceSupportType = lp.deviceSupportType;
      params.encryptMethod = lp.encryptMethod;

      // 2. PinCode RX -> decrypt 64-byte opaque token with DIGEST_SECRET_v1
      final pinRx = HuaweiCrypto.hexToBytes(
        '5a006700012c0150549df7f11c3a95ebf426fca1269a7ce59c664cb8aa7ec7873c05ff9be0907a53a6371f0b9356e2b7c33049971603a4ff6e8e63f720a5d63f178477bc641e187f4ee47c81f7c05c22b2c516c9993eb2370210e18b8b126fdf2aa2fdea0685b6edad91514a',
      );
      final pinPkts = codec.feedChunk(pinRx, params);
      expect(pinPkts.length, 1);
      final pinToken = PinCodePacket.decodePinCode(params, pinPkts[0].tlv!);
      expect(pinToken.length, 64);

      // 3. HiChain Step 1 RX (514B + 321B split notification, trailing NUL in JSON)
      final rx1 = HuaweiCrypto.hexToBytes(
        '5a033e0001280186257b2261757468466f726d223a302c227061796c6f6164223a7b2269736f53616c74223a223433303045314534383634444246364538393543334534304638324334453536222c22746f6b656e223a2236343931373831313632424146353344353138353443393534354445303845393942344630334541343635443830454146433142443839453931463630443936222c2270656572417574684964223a223335333033313330343634353432333233303433333133303331333633383436333434333332333633363435333433343338343634323434333034313330343233373432343534353334333233323339333633353436333734353431333834313434333733393338333633353333343233363433333133303434343134363435222c22706565725573657254797065223a302c226f7065726174696f6e436f6465223a312c2276657273696f6e223a7b226d696e56657273696f6e223a22312e302e30222c2263757272656e7456657273696f6e223a22322e302e3136227d7d2c226d657373616765223a33323736392c2267726f7570416e644d6f64756c6556657273696f6e223a22322e302e31222c2267726f75704964223a223742304243304342434534373446364332333844393636314336333430304237393742313636454137383439423341333730464337334139413233364539',
      );
      final rx2 = HuaweiCrypto.hexToBytes(
        '3839222c2267726f75704e616d65223a226865616c74685f67726f75705f6e616d65222c2267726f75704f70223a322c2267726f757054797065223a3235362c22706565724465766963654964223a2235303130464542323043313031363846344332363645343438464244304130423742454534323239363546374541384144373938363533423643313044414645222c22636f6e6e4465766963654964223a2235303130464542323043313031363846344332363645343438464244304130423742454534323239363546374541384144373938363533423643313044414645222c226170704964223a22636f6d2e6875617765692e6865616c7468222c22726571756573744964223a2231373936313934303936373932222c226f776e65724e616d65223a22227d000201010308000001a23582d6980401000501008484',
      );
      expect(codec.feedChunk(rx1, params), isEmpty);
      final s1Pkts = codec.feedChunk(rx2, params);
      expect(s1Pkts.length, 1);

      final s1 = HiChainResponse.fromTlv(s1Pkts[0].tlv!);
      expect(s1.step, 1);
      expect(s1.errorCode, 0);

      // Verify peer token HMAC
      final selfIso = HuaweiCrypto.hexToBytes('CBB6ED1FE14805A95CC1F2473DAE7444');
      final seed = HuaweiCrypto.hexToBytes(
        'B9FBD8BCB52C06A515CE9C5172D7FBA6D314395C91F859DC588A7671DA1B0406',
      );
      final selfAuthId = Uint8List.fromList(utf8.encode('204c6eff7c21198f'));
      final baseKey = HuaweiCrypto.sha256(
        Uint8List.fromList(utf8.encode(HuaweiCrypto.hexUpper(pinToken))),
      );
      final psk = HuaweiCrypto.hmacSha256(baseKey, seed);
      final msg = Uint8List(
        s1.isoSalt!.length + selfIso.length + selfAuthId.length + s1.peerAuthId!.length,
      );
      var p = 0;
      msg.setRange(p, p + s1.isoSalt!.length, s1.isoSalt!);
      p += s1.isoSalt!.length;
      msg.setRange(p, p + selfIso.length, selfIso);
      p += selfIso.length;
      msg.setRange(p, p + selfAuthId.length, selfAuthId);
      p += selfAuthId.length;
      msg.setRange(p, p + s1.peerAuthId!.length, s1.peerAuthId!);

      final computedToken = HuaweiCrypto.hmacSha256(psk, msg);
      expect(
        HuaweiCrypto.hexUpper(computedToken),
        '6491781162BAF53D51854C9545DE08E99B4F03EA465D80EAFC1BD89E91F60D96',
      );
      expect(computedToken, equals(s1.token));
    });
  });
}
