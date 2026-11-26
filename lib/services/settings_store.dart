import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

class QuickLink {
  final String title;
  final String path;
  const QuickLink(this.title, this.path);
  Map<String, String> toJson() => {'t': title, 'p': path};
  static QuickLink fromJson(Map<String, dynamic> j) =>
      QuickLink(j['t'] as String, j['p'] as String);
}

class SettingsStore {
  static const _kHost = 'host',
      _kUser = 'user',
      _kPass = 'pass',
      _kComm = 'community',
      _kVer = 'snmpVer',
      _kSnmpPort = 'snmpPort',
      _kTelPort = 'telPort',
      _kTelPass = 'telPass',
      _kNick = 'nicknames',
      _kSetup = 'setupDone',
      _kLinks = 'routerLinks',
      _kCmds = 'telnetCmds',
      _kIface = 'trafficIface';

  static const defaultLinks = <QuickLink>[
    QuickLink('Router home', '/'),
    QuickLink('LAN & DHCP clients', '/basic/home_lan.htm'),
    QuickLink('Wireless & MAC filter', '/basic/home_wireless.htm'),
    QuickLink('QoS rules', '/advanced/adv_qos.htm'),
  ];

  static const defaultCommands = <String>[
    '?',
    'sys version',
    'wan adsl status',
    'ip arp status',
    'sys reboot',
  ];

  late SharedPreferences _p;

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
  }

  bool get setupDone => _p.getBool(_kSetup) ?? false;
  Future<void> markSetupDone() => _p.setBool(_kSetup, true);

  RouterSettings load() => RouterSettings(
        host: _p.getString(_kHost) ?? '192.168.1.1',
        username: _p.getString(_kUser) ?? 'admin',
        password: _p.getString(_kPass) ?? 'admin',
        snmpCommunity: _p.getString(_kComm) ?? 'public',
        snmpVersion: _p.getInt(_kVer) ?? 2,
        snmpPort: _p.getInt(_kSnmpPort) ?? 161,
        telnetPort: _p.getInt(_kTelPort) ?? 23,
        telnetPassword: _p.getString(_kTelPass) ?? '',
      );

  Future<void> save(RouterSettings s) async {
    await _p.setString(_kHost, s.host.trim());
    await _p.setString(_kUser, s.username);
    await _p.setString(_kPass, s.password);
    await _p.setString(_kComm, s.snmpCommunity);
    await _p.setInt(_kVer, s.snmpVersion);
    await _p.setInt(_kSnmpPort, s.snmpPort);
    await _p.setInt(_kTelPort, s.telnetPort);
    await _p.setString(_kTelPass, s.telnetPassword);
  }

  Map<String, String> nicknames() {
    final raw = _p.getString(_kNick);
    if (raw == null) return {};
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return m.map((k, v) => MapEntry(k, v.toString()));
  }

  Future<void> setNickname(String mac, String? name) async {
    final m = nicknames();
    if (name == null || name.trim().isEmpty) {
      m.remove(mac);
    } else {
      m[mac] = name.trim();
    }
    await _p.setString(_kNick, jsonEncode(m));
  }

  List<QuickLink> links() {
    final raw = _p.getString(_kLinks);
    if (raw == null) return List.of(defaultLinks);
    final l = jsonDecode(raw) as List<dynamic>;
    return l.map((e) => QuickLink.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> saveLinks(List<QuickLink> l) =>
      _p.setString(_kLinks, jsonEncode(l.map((e) => e.toJson()).toList()));

  List<String> commands() =>
      _p.getStringList(_kCmds) ?? List.of(defaultCommands);
  Future<void> saveCommands(List<String> c) => _p.setStringList(_kCmds, c);

  // ----- per-device controls remembered by the app -----
  Map<String, dynamic> _json(String key) {
    final raw = _p.getString(key);
    if (raw == null) return {};
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  /// Saved priority name for a MAC ("top", "high", "low"), or null for normal.
  String? priorityOf(String mac) => _json('priorities')[mac] as String?;

  /// QoS rule number NetPilot uses for this device (picks 16, 15, 14… so it
  /// stays away from rules you may have made yourself).
  int qosRuleFor(String mac) {
    final m = _json('qosRules');
    final existing = m[mac];
    if (existing is int) return existing;
    final used = m.values.whereType<int>().toSet();
    for (var i = 16; i >= 1; i--) {
      if (!used.contains(i)) return i;
    }
    return 16;
  }

  Future<void> setPriority(String mac, String? level, int rule) async {
    final p = _json('priorities');
    final r = _json('qosRules');
    if (level == null) {
      p.remove(mac);
    } else {
      p[mac] = level;
    }
    r[mac] = rule;
    await _p.setString('priorities', jsonEncode(p));
    await _p.setString('qosRules', jsonEncode(r));
  }

  bool isBlocked(String mac) => _json('blocked')[mac] == true;

  Map<String, String> blockedDevices() =>
      _json('blockedNames').map((k, v) => MapEntry(k, v.toString()));

  Future<void> setBlocked(String mac, bool blocked, String name) async {
    final b = _json('blocked');
    final n = _json('blockedNames');
    if (blocked) {
      b[mac] = true;
      n[mac] = name;
    } else {
      b.remove(mac);
      n.remove(mac);
    }
    await _p.setString('blocked', jsonEncode(b));
    await _p.setString('blockedNames', jsonEncode(n));
  }

  String pathFor(String keyword, String fallback) {
    for (final l in links()) {
      if (l.title.toLowerCase().contains(keyword)) return l.path;
    }
    return fallback;
  }

  int? get trafficIface => _p.getInt(_kIface);
  Future<void> setTrafficIface(int i) => _p.setInt(_kIface, i);
}
