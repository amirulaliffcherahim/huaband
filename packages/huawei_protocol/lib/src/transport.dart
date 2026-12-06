import 'dart:typed_data';

abstract class HuaweiTransport {
  Stream<Uint8List> get incomingChunks;
  Stream<bool> get connectionState;
  Future<void> sendFrames(List<Uint8List> frames);
}
