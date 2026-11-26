import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Minimal SNMP v1 / v2c client (GET, GETNEXT, walk) written in pure Dart.
class SnmpValue {
  final int type;
  final Object? value; // int, BigInt, String, List<int>, null
  final List<int> raw;
  SnmpValue(this.type, this.value, this.raw);

  bool get isEndOfView => type == 0x80 || type == 0x81 || type == 0x82;

  int? get asInt {
    final v = value;
    if (v is int) return v;
    if (v is BigInt) return v.toInt();
    return null;
  }

  String get asString {
    final v = value;
    if (v == null) return '';
    if (type == 0x04) {
      // printable text or hex (e.g. MAC addresses)
      final printable = raw.every((b) => b == 9 || b == 10 || b == 13 || (b >= 32 && b < 127));
      if (printable) return String.fromCharCodes(raw);
      return raw.map((b) => b.toRadixString(16).padLeft(2, '0')).join(':').toUpperCase();
    }
    if (type == 0x40 && raw.length == 4) return raw.join('.');
    return v.toString();
  }
}

class SnmpVarBind {
  final String oid;
  final SnmpValue value;
  SnmpVarBind(this.oid, this.value);
}

class SnmpException implements Exception {
  final String message;
  SnmpException(this.message);
  @override
  String toString() => message;
}

class SnmpClient {
  final String host;
  final String community;
  final int version; // 1 or 2
  final int port;
  final Duration timeout;
  int _reqId = DateTime.now().millisecondsSinceEpoch & 0x7fffff;

  SnmpClient({
    required this.host,
    this.community = 'public',
    this.version = 2,
    this.port = 161,
    this.timeout = const Duration(milliseconds: 1800),
  });

  Future<SnmpVarBind> get(String oid) async => (await _request(0xA0, oid));
  Future<SnmpVarBind> getNext(String oid) async => (await _request(0xA1, oid));

  Future<List<SnmpVarBind>> walk(String rootOid, {int max = 400}) async {
    final out = <SnmpVarBind>[];
    var current = rootOid;
    for (var i = 0; i < max; i++) {
      SnmpVarBind vb;
      try {
        vb = await getNext(current);
      } on SnmpException catch (e) {
        if (e.message.contains('noSuchName')) break; // v1 end of MIB
        rethrow;
      }
      if (vb.value.isEndOfView) break;
      if (!vb.oid.startsWith('$rootOid.')) break;
      if (vb.oid == current) break;
      out.add(vb);
      current = vb.oid;
    }
    return out;
  }

  // ---------------------------------------------------------------- transport
  Future<SnmpVarBind> _request(int pduType, String oid) async {
    final id = (++_reqId) & 0x7fffffff;
    final packet = _encodeRequest(pduType, id, oid);
    final address = (await InternetAddress.lookup(host)).first;
    for (var attempt = 0; attempt < 2; attempt++) {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final completer = Completer<Uint8List?>();
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket.receive();
          if (dg != null && !completer.isCompleted) completer.complete(dg.data);
        }
      });
      socket.send(packet, address, port);
      Uint8List? data;
      try {
        data = await completer.future.timeout(timeout);
      } on TimeoutException {
        data = null;
      }
      await sub.cancel();
      socket.close();
      if (data != null) return _decodeResponse(data);
    }
    throw SnmpException('No SNMP reply from $host (is SNMP enabled and the community "$community" correct?)');
  }

  // ---------------------------------------------------------------- encoding
  Uint8List _encodeRequest(int pduType, int reqId, String oid) {
    final varbind = _tlv(0x30, [..._tlv(0x06, _encodeOid(oid)), 0x05, 0x00]);
    final varbinds = _tlv(0x30, varbind);
    final pdu = _tlv(pduType, [
      ..._tlv(0x02, _encodeInt(reqId)),
      ..._tlv(0x02, [0]),
      ..._tlv(0x02, [0]),
      ...varbinds,
    ]);
    final msg = _tlv(0x30, [
      ..._tlv(0x02, [version == 1 ? 0 : 1]),
      ..._tlv(0x04, community.codeUnits),
      ...pdu,
    ]);
    return Uint8List.fromList(msg);
  }

  static List<int> _tlv(int tag, List<int> value) =>
      [tag, ..._encodeLength(value.length), ...value];

  static List<int> _encodeLength(int len) {
    if (len < 0x80) return [len];
    if (len < 0x100) return [0x81, len];
    return [0x82, (len >> 8) & 0xff, len & 0xff];
  }

  static List<int> _encodeInt(int v) {
    final bytes = <int>[];
    var x = v;
    do {
      bytes.insert(0, x & 0xff);
      x >>= 8;
    } while (x != 0 && x != -1);
    if (v >= 0 && (bytes.first & 0x80) != 0) bytes.insert(0, 0);
    return bytes;
  }

  static List<int> _encodeOid(String oid) {
    final parts = oid.split('.').where((s) => s.isNotEmpty).map(int.parse).toList();
    if (parts.length < 2) throw SnmpException('Bad OID $oid');
    final out = <int>[parts[0] * 40 + parts[1]];
    for (final p in parts.skip(2)) {
      final stack = <int>[p & 0x7f];
      var x = p >> 7;
      while (x > 0) {
        stack.insert(0, (x & 0x7f) | 0x80);
        x >>= 7;
      }
      out.addAll(stack);
    }
    return out;
  }

  // ---------------------------------------------------------------- decoding
  SnmpVarBind _decodeResponse(Uint8List data) {
    final r = _Reader(data);
    r.expect(0x30);
    r.readLength();
    r.readTlv(); // version
    r.readTlv(); // community
    final pduTag = r.readByte();
    if (pduTag != 0xA2) throw SnmpException('Unexpected PDU type 0x${pduTag.toRadixString(16)}');
    r.readLength();
    r.readTlv(); // request id
    final errStatus = _decodeIntBytes(r.readTlv().$2);
    r.readTlv(); // error index
    if (errStatus != 0) {
      const names = {1: 'tooBig', 2: 'noSuchName', 3: 'badValue', 4: 'readOnly', 5: 'genErr'};
      throw SnmpException('SNMP error: ${names[errStatus] ?? errStatus}');
    }
    r.expect(0x30);
    r.readLength();
    r.expect(0x30);
    r.readLength();
    final oidTlv = r.readTlv();
    final oid = _decodeOid(oidTlv.$2);
    final valTlv = r.readTlv();
    return SnmpVarBind(oid, _decodeValue(valTlv.$1, valTlv.$2));
  }

  static SnmpValue _decodeValue(int type, List<int> b) {
    switch (type) {
      case 0x02:
        return SnmpValue(type, _decodeIntBytes(b), b);
      case 0x41:
      case 0x42:
      case 0x43:
      case 0x46:
        var v = BigInt.zero;
        for (final x in b) {
          v = (v << 8) | BigInt.from(x);
        }
        return SnmpValue(type, v, b);
      case 0x04:
        return SnmpValue(type, String.fromCharCodes(b), b);
      case 0x06:
        return SnmpValue(type, _decodeOid(b), b);
      case 0x40:
        return SnmpValue(type, b.join('.'), b);
      case 0x05:
      default:
        return SnmpValue(type, null, b);
    }
  }

  static int _decodeIntBytes(List<int> b) {
    if (b.isEmpty) return 0;
    var v = (b[0] & 0x80) != 0 ? -1 : 0;
    for (final x in b) {
      v = (v << 8) | x;
    }
    return v;
  }

  static String _decodeOid(List<int> b) {
    if (b.isEmpty) return '';
    final parts = <int>[b[0] ~/ 40, b[0] % 40];
    var acc = 0;
    for (final x in b.skip(1)) {
      acc = (acc << 7) | (x & 0x7f);
      if ((x & 0x80) == 0) {
        parts.add(acc);
        acc = 0;
      }
    }
    return parts.join('.');
  }
}

class _Reader {
  final Uint8List d;
  int pos = 0;
  _Reader(this.d);

  int readByte() {
    if (pos >= d.length) throw SnmpException('Truncated SNMP packet');
    return d[pos++];
  }

  void expect(int tag) {
    final t = readByte();
    if (t != tag) throw SnmpException('Malformed SNMP packet');
  }

  int readLength() {
    final first = readByte();
    if (first < 0x80) return first;
    final n = first & 0x7f;
    var len = 0;
    for (var i = 0; i < n; i++) {
      len = (len << 8) | readByte();
    }
    return len;
  }

  (int, List<int>) readTlv() {
    final tag = readByte();
    final len = readLength();
    if (pos + len > d.length) throw SnmpException('Truncated SNMP packet');
    final v = d.sublist(pos, pos + len);
    pos += len;
    return (tag, v);
  }
}

/// Well-known OIDs used by the app.
class Oids {
  static const sysDescr = '1.3.6.1.2.1.1.1.0';
  static const sysUpTime = '1.3.6.1.2.1.1.3.0';
  static const sysName = '1.3.6.1.2.1.1.5.0';
  static const ifDescr = '1.3.6.1.2.1.2.2.1.2';
  static const ifOperStatus = '1.3.6.1.2.1.2.2.1.8';
  static const ifInOctets = '1.3.6.1.2.1.2.2.1.10';
  static const ifOutOctets = '1.3.6.1.2.1.2.2.1.16';
  static const arpPhys = '1.3.6.1.2.1.4.22.1.2'; // ipNetToMediaPhysAddress
}
