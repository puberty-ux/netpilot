import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'router_web.dart';
import 'settings_store.dart';
import 'snmp.dart';

class IfaceInfo {
  final int index;
  final String name;
  IfaceInfo(this.index, this.name);
}

/// App-wide state: router status, device list, live traffic.
class NetController extends ChangeNotifier {
  final SettingsStore store;
  RouterSettings settings;

  NetController(this.store) : settings = store.load();

  // devices
  List<NetDevice> devices = [];
  bool scanning = false;
  DateTime? lastScan;
  String? webError;
  String? snmpArpNote;

  // status
  bool? routerReachable;
  int? routerLatencyMs;
  String? sysDescr;
  String? sysName;
  Duration? uptime;
  String? snmpError;

  // traffic
  List<IfaceInfo> interfaces = [];
  int? trafficIface;
  final List<double> downHistory = [];
  final List<double> upHistory = [];
  double downBps = 0, upBps = 0;
  BigInt? _lastIn, _lastOut;
  DateTime? _lastSample;
  Timer? _trafficTimer;
  bool _polling = false;

  SnmpClient get snmp => SnmpClient(
        host: settings.host,
        community: settings.snmpCommunity,
        version: settings.snmpVersion,
        port: settings.snmpPort,
      );

  Future<void> start() async {
    await Future.wait([refreshStatus(), refreshDevices()]);
    _startTraffic();
  }

  Future<void> applySettings(RouterSettings s) async {
    settings = s;
    await store.save(s);
    interfaces = [];
    _resetTraffic();
    notifyListeners();
    await start();
  }

  // ---------------------------------------------------------------- status
  Future<void> refreshStatus() async {
    final sw = Stopwatch()..start();
    try {
      final sock = await Socket.connect(settings.host, 80, timeout: const Duration(seconds: 3));
      routerLatencyMs = sw.elapsedMilliseconds;
      routerReachable = true;
      sock.destroy();
    } catch (_) {
      routerReachable = false;
      routerLatencyMs = null;
    }
    try {
      final c = snmp;
      sysDescr = (await c.get(Oids.sysDescr)).value.asString;
      sysName = (await c.get(Oids.sysName)).value.asString;
      final ticks = (await c.get(Oids.sysUpTime)).value.asInt ?? 0;
      uptime = Duration(milliseconds: ticks * 10);
      snmpError = null;
    } catch (e) {
      snmpError = e.toString();
      sysDescr = null;
      uptime = null;
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- devices
  Future<void> refreshDevices() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();

    final web = RouterWeb(settings);
    final results = await Future.wait([
      web.fetchDhcpClients(),
      _snmpArp(),
    ]);
    final webRes = results[0] as WebResult;
    final arp = results[1] as List<NetDevice>;

    webError = webRes.error;
    final merged = <String, NetDevice>{};
    for (final d in webRes.devices) {
      d.source = DeviceSource.dhcp;
      merged[d.mac] = d;
    }
    for (final d in arp) {
      final m = merged[d.mac];
      if (m == null) {
        d.source = DeviceSource.arp;
        merged[d.mac] = d;
      } else {
        m.source = DeviceSource.both;
        m.ip = d.ip;
      }
    }
    final nick = store.nicknames();
    for (final d in merged.values) {
      d.nickname = nick[d.mac];
    }
    final list = merged.values.toList();
    await Future.wait(list.map((d) async {
      d.latencyMs = await ping(d.ip);
      d.online = d.latencyMs != null || d.source != DeviceSource.dhcp;
    }));
    list.sort((a, b) {
      final on = (b.online == true ? 1 : 0) - (a.online == true ? 1 : 0);
      if (on != 0) return on;
      return _ipKey(a.ip).compareTo(_ipKey(b.ip));
    });
    devices = list;
    lastScan = DateTime.now();
    scanning = false;
    notifyListeners();
  }

  static int _ipKey(String ip) {
    final p = ip.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    if (p.length != 4) return 0;
    return ((p[0] * 256 + p[1]) * 256 + p[2]) * 256 + p[3];
  }

  Future<List<NetDevice>> _snmpArp() async {
    try {
      final rows = await snmp.walk(Oids.arpPhys, max: 256);
      final out = <NetDevice>[];
      for (final r in rows) {
        // OID suffix: ifIndex.a.b.c.d
        final parts = r.oid.substring(Oids.arpPhys.length + 1).split('.');
        if (parts.length < 5) continue;
        final ip = parts.sublist(parts.length - 4).join('.');
        if (ip == settings.host) continue;
        final mac = normalizeMac(r.value.asString);
        if (mac.length != 17 || mac == '00:00:00:00:00:00') continue;
        out.add(NetDevice(mac: mac, ip: ip));
      }
      snmpArpNote = null;
      return out;
    } catch (e) {
      snmpArpNote = 'SNMP off: only DHCP clients are listed';
      return [];
    }
  }

  Future<void> rename(NetDevice d, String? name) async {
    await store.setNickname(d.mac, name);
    d.nickname = (name == null || name.trim().isEmpty) ? null : name.trim();
    notifyListeners();
  }

  /// ICMP ping via Android's ping binary; returns ms or null.
  static Future<int?> ping(String ip) async {
    try {
      final r = await Process.run('ping', ['-c', '1', '-W', '1', ip])
          .timeout(const Duration(seconds: 3));
      if (r.exitCode != 0) return null;
      final m = RegExp(r'time[=<]\s*([\d.]+)').firstMatch(r.stdout.toString());
      if (m == null) return 1;
      return double.parse(m.group(1)!).round();
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------- traffic
  void _resetTraffic() {
    _trafficTimer?.cancel();
    _trafficTimer = null;
    downHistory.clear();
    upHistory.clear();
    _lastIn = _lastOut = null;
    _lastSample = null;
    downBps = upBps = 0;
  }

  Future<void> loadInterfaces() async {
    try {
      final rows = await snmp.walk(Oids.ifDescr, max: 64);
      interfaces = rows
          .map((r) => IfaceInfo(int.parse(r.oid.split('.').last), r.value.asString))
          .toList();
      final saved = store.trafficIface;
      if (saved != null && interfaces.any((i) => i.index == saved)) {
        trafficIface = saved;
      } else {
        // Prefer the internet side: ppp / nas / wan / adsl
        IfaceInfo? pick;
        for (final key in ['ppp', 'nas', 'wan', 'adsl', 'dsl', 'eth']) {
          for (final i in interfaces) {
            if (i.name.toLowerCase().contains(key)) {
              pick = i;
              break;
            }
          }
          if (pick != null) break;
        }
        trafficIface = (pick ?? (interfaces.isNotEmpty ? interfaces.first : null))?.index;
      }
    } catch (_) {
      interfaces = [];
      trafficIface = null;
    }
    notifyListeners();
  }

  Future<void> selectIface(int index) async {
    trafficIface = index;
    await store.setTrafficIface(index);
    downHistory.clear();
    upHistory.clear();
    _lastIn = _lastOut = null;
    notifyListeners();
  }

  void _startTraffic() {
    _trafficTimer?.cancel();
    _trafficTimer = Timer.periodic(const Duration(seconds: 2), (_) => _sampleTraffic());
  }

  Future<void> _sampleTraffic() async {
    if (_polling || snmpError != null) return;
    _polling = true;
    try {
      if (interfaces.isEmpty) await loadInterfaces();
      final idx = trafficIface;
      if (idx == null) return;
      final c = snmp;
      final inV = (await c.get('${Oids.ifInOctets}.$idx')).value.value;
      final outV = (await c.get('${Oids.ifOutOctets}.$idx')).value.value;
      if (inV is! BigInt || outV is! BigInt) return;
      final now = DateTime.now();
      if (_lastIn != null && _lastSample != null) {
        final secs = now.difference(_lastSample!).inMilliseconds / 1000.0;
        if (secs > 0) {
          downBps = _delta(_lastIn!, inV) * 8 / secs;
          upBps = _delta(_lastOut!, outV) * 8 / secs;
          downHistory.add(downBps);
          upHistory.add(upBps);
          if (downHistory.length > 60) downHistory.removeAt(0);
          if (upHistory.length > 60) upHistory.removeAt(0);
        }
      }
      _lastIn = inV;
      _lastOut = outV;
      _lastSample = now;
      notifyListeners();
    } catch (_) {
      // ignore single failed samples
    } finally {
      _polling = false;
    }
  }

  static double _delta(BigInt a, BigInt b) {
    var d = b - a;
    if (d < BigInt.zero) d += BigInt.from(4294967296); // counter32 wrap
    return d.toDouble();
  }

  @override
  void dispose() {
    _trafficTimer?.cancel();
    super.dispose();
  }
}

String formatBps(double bps) {
  if (bps >= 1e6) return '${(bps / 1e6).toStringAsFixed(1)} Mbps';
  if (bps >= 1e3) return '${(bps / 1e3).toStringAsFixed(0)} kbps';
  return '${bps.toStringAsFixed(0)} bps';
}

String formatUptime(Duration d) {
  final days = d.inDays;
  final h = d.inHours % 24;
  final m = d.inMinutes % 60;
  if (days > 0) return '${days}d ${h}h';
  if (h > 0) return '${h}h ${m}m';
  return '${m}m';
}
