import 'dart:convert';
import 'dart:typed_data';

class TlvMissingTagException implements Exception {
  final int tag;
  TlvMissingTagException(this.tag);
  @override
  String toString() => 'Missing TLV tag: 0x${tag.toRadixString(16)}';
}

class TlvParseException implements Exception {
  final String message;
  TlvParseException(this.message);
  @override
  String toString() => 'TlvParseException: $message';
}

class TlvEntry {
  final int tag; // 0..255
  final Uint8List value;

  TlvEntry(int tag, Uint8List value)
      : tag = tag & 0xFF,
        value = Uint8List.fromList(value);

  int get encodedLength => 1 + HuaweiVarInt.encodedSize(value.length) + value.length;

  Uint8List serialize() {
    final lenBytes = HuaweiVarInt.encode(value.length);
    final out = Uint8List(1 + lenBytes.length + value.length);
    out[0] = tag;
    out.setRange(1, 1 + lenBytes.length, lenBytes);
    out.setRange(1 + lenBytes.length, out.length, value);
    return out;
  }

  @override
  String toString() =>
      '{tag: ${tag.toRadixString(16)} - len: ${value.length}}';
}

/// Big-endian 7-bit varint used by HuaweiTLV (NOT LEB128).
class HuaweiVarInt {
  static int encodedSize(int value) {
    var v = value;
    var result = 0;
    do {
      result++;
      v = (v & 0xFFFFFFFF) >> 7;
    } while (v != 0);
    return result;
  }

  static Uint8List encode(int value) {
    final size = encodedSize(value);
    final result = Uint8List(size);
    var v = value;
    result[size - 1] = v & 0x7F;
    for (var offset = size - 2; offset >= 0; offset--) {
      v = (v & 0xFFFFFFFF) >> 7;
      result[offset] = (v & 0x7F) | 0x80;
    }
    return result;
  }

  static ({int value, int size}) decode(Uint8List src, int offset) {
    var result = 0;
    var pos = offset;
    while (true) {
      if (pos >= src.length) {
        throw TlvParseException('VarInt truncated at offset $pos');
      }
      final b = src[pos];
      result += (b & 0x7F);
      pos++;
      if ((b & 0x80) == 0) break;
      result <<= 7;
    }
    return (value: result, size: pos - offset);
  }
}

class HuaweiTlv {
  final List<TlvEntry> entries = [];

  HuaweiTlv();

  factory HuaweiTlv.parse(Uint8List buffer, [int offset = 0, int? length]) {
    final tlv = HuaweiTlv();
    tlv.parseInto(buffer, offset, length ?? (buffer.length - offset));
    return tlv;
  }

  void parseInto(Uint8List buffer, int offset, int length) {
    var parsed = 0;
    while (parsed < length) {
      final tag = buffer[offset + parsed] & 0xFF;
      parsed += 1;
      // Extra trailing null byte at end of decrypted payload is ignored
      if (parsed == length && tag == 0) break;
      final vi = HuaweiVarInt.decode(buffer, offset + parsed);
      parsed += vi.size;
      if (vi.value < 0 || vi.value > length - parsed) {
        throw TlvParseException(
          'TLV element size ${vi.value} exceeds remaining ${length - parsed}',
        );
      }
      final val = Uint8List.sublistView(
        buffer,
        offset + parsed,
        offset + parsed + vi.value,
      );
      entries.add(TlvEntry(tag, val));
      parsed += vi.value;
    }
  }

  int get length => entries.fold(0, (sum, e) => sum + e.encodedLength);

  Uint8List serialize() {
    final total = length;
    if (total == 0) return Uint8List(0);
    final out = Uint8List(total);
    var pos = 0;
    for (final e in entries) {
      final s = e.serialize();
      out.setRange(pos, pos + s.length, s);
      pos += s.length;
    }
    return out;
  }

  HuaweiTlv putEmpty(int tag) {
    entries.add(TlvEntry(tag, Uint8List(0)));
    return this;
  }

  HuaweiTlv putBytes(int tag, Uint8List? value) {
    if (value == null) return this;
    entries.add(TlvEntry(tag, value));
    return this;
  }

  HuaweiTlv putByte(int tag, int value) =>
      putBytes(tag, Uint8List.fromList([value & 0xFF]));

  HuaweiTlv putBool(int tag, bool value) =>
      putBytes(tag, Uint8List.fromList([value ? 1 : 0]));

  HuaweiTlv putShort(int tag, int value) {
    final bd = ByteData(2)..setInt16(0, value, Endian.big);
    return putBytes(tag, bd.buffer.asUint8List());
  }

  HuaweiTlv putInt(int tag, int value) {
    final bd = ByteData(4)..setInt32(0, value, Endian.big);
    return putBytes(tag, bd.buffer.asUint8List());
  }

  HuaweiTlv putLong(int tag, int value) {
    final bd = ByteData(8)..setInt64(0, value, Endian.big);
    return putBytes(tag, bd.buffer.asUint8List());
  }

  HuaweiTlv putDouble(int tag, double value) {
    final bd = ByteData(8)..setFloat64(0, value, Endian.little);
    return putBytes(tag, bd.buffer.asUint8List());
  }

  HuaweiTlv putString(int tag, String? value) {
    if (value == null) return this;
    return putBytes(tag, Uint8List.fromList(utf8.encode(value)));
  }

  HuaweiTlv putTlv(int tag, HuaweiTlv? value) {
    if (value == null) return this;
    return putBytes(tag, value.serialize());
  }

  bool contains(int tag) {
    final t = tag & 0xFF;
    return entries.any((e) => e.tag == t);
  }

  Uint8List getBytes(int tag) {
    final t = tag & 0xFF;
    for (final e in entries) {
      if (e.tag == t) return e.value;
    }
    throw TlvMissingTagException(tag);
  }

  Uint8List? getBytesOrNull(int tag) {
    final t = tag & 0xFF;
    for (final e in entries) {
      if (e.tag == t) return e.value;
    }
    return null;
  }

  int getByte(int tag) => getBytes(tag)[0] & 0xFF;

  int? getByteOrNull(int tag) {
    final b = getBytesOrNull(tag);
    return (b == null || b.isEmpty) ? null : (b[0] & 0xFF);
  }

  bool getBool(int tag) => getBytes(tag)[0] == 1;

  bool getBoolOr(int tag, bool def) {
    final b = getBytesOrNull(tag);
    return (b == null || b.isEmpty) ? def : (b[0] == 1);
  }

  int getShort(int tag) {
    final b = getBytes(tag);
    return ByteData.sublistView(b).getInt16(0, Endian.big);
  }

  int getInt(int tag) {
    final b = getBytes(tag);
    return ByteData.sublistView(b).getInt32(0, Endian.big);
  }

  int getLong(int tag) {
    final b = getBytes(tag);
    return ByteData.sublistView(b).getInt64(0, Endian.big);
  }

  int getAsInt(int tag) {
    final b = getBytes(tag);
    if (b.length == 1) return b[0] & 0xFF;
    if (b.length == 2) return ByteData.sublistView(b).getUint16(0, Endian.big);
    return ByteData.sublistView(b).getInt32(0, Endian.big);
  }

  int getAsIntOr(int tag, int def) {
    final b = getBytesOrNull(tag);
    if (b == null || b.isEmpty || b.length > 4) return def;
    var res = 0;
    for (var i = 0; i < b.length; i++) {
      res |= (b[i] & 0xFF) << ((b.length - i - 1) * 8);
    }
    return res;
  }

  String getString(int tag) => utf8.decode(getBytes(tag));

  String? getStringOrNull(int tag) {
    final b = getBytesOrNull(tag);
    return b == null ? null : utf8.decode(b);
  }

  HuaweiTlv getObject(int tag) => HuaweiTlv.parse(getBytes(tag));

  List<HuaweiTlv> getObjects(int tag) {
    final t = tag & 0xFF;
    return entries
        .where((e) => e.tag == t)
        .map((e) => HuaweiTlv.parse(e.value))
        .toList();
  }

  List<HuaweiTlv> getAllContainerObjects() {
    return entries
        .where((e) => (e.tag & 0x80) != 0)
        .map((e) => HuaweiTlv.parse(e.value))
        .toList();
  }

  Uint8List? removeLast(int tag) {
    final t = tag & 0xFF;
    for (var i = entries.length - 1; i >= 0; i--) {
      if (entries[i].tag == t) {
        return entries.removeAt(i).value;
      }
    }
    return null;
  }
}
