import 'package:flutter/material.dart';

class RouterSettings {
  String host;
  String username;
  String password;
  String snmpCommunity;
  int snmpVersion; // 1 or 2 (2 = v2c)
  int snmpPort;
  int telnetPort;
  String telnetPassword; // blank = same as admin password

  RouterSettings({
    this.host = '192.168.1.1',
    this.username = 'admin',
    this.password = 'admin',
    this.snmpCommunity = 'public',
    this.snmpVersion = 2,
    this.snmpPort = 161,
    this.telnetPort = 23,
    this.telnetPassword = '',
  });

  String get effectiveTelnetPassword =>
      telnetPassword.isEmpty ? password : telnetPassword;

  bool get usesDefaultPassword => password == 'admin';
}

enum DeviceSource { dhcp, arp, both }

class NetDevice {
  final String mac; // normalized AA:BB:CC:DD:EE:FF
  String ip;
  String hostname;
  String? nickname;
  String? lease;
  DeviceSource source;
  int? latencyMs;
  bool? online;

  NetDevice({
    required this.mac,
    required this.ip,
    this.hostname = '',
    this.nickname,
    this.lease,
    this.source = DeviceSource.dhcp,
  });

  String get displayName {
    if (nickname != null && nickname!.trim().isNotEmpty) return nickname!;
    if (hostname.trim().isNotEmpty) return hostname;
    return 'Unknown device';
  }

  /// Guess a friendly icon from the device name.
  IconData get icon {
    final n = '${nickname ?? ''} $hostname'.toLowerCase();
    bool has(List<String> k) => k.any(n.contains);
    if (has(['iphone', 'android', 'galaxy', 'redmi', 'xiaomi', 'huawei', 'oppo', 'vivo', 'pixel', 'phone', 'realme', 'tecno', 'infinix'])) {
      return Icons.smartphone_rounded;
    }
    if (has(['ipad', 'tab', 'pad'])) return Icons.tablet_android_rounded;
    if (has(['tv', 'roku', 'chromecast', 'firestick', 'bravia'])) return Icons.tv_rounded;
    if (has(['laptop', 'macbook', 'notebook', 'thinkpad'])) return Icons.laptop_rounded;
    if (has(['desktop', 'pc', 'win', 'imac'])) return Icons.desktop_windows_rounded;
    if (has(['printer', 'hp', 'epson', 'canon'])) return Icons.print_rounded;
    if (has(['cam', 'ipc'])) return Icons.videocam_rounded;
    if (has(['ps4', 'ps5', 'xbox', 'playstation', 'switch'])) return Icons.sports_esports_rounded;
    if (has(['esp', 'tuya', 'smart', 'plug', 'bulb'])) return Icons.lightbulb_rounded;
    return Icons.devices_other_rounded;
  }
}

String normalizeMac(String raw) {
  final hex = raw.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toUpperCase();
  if (hex.length != 12) return raw.toUpperCase();
  final parts = <String>[];
  for (var i = 0; i < 12; i += 2) {
    parts.add(hex.substring(i, i + 2));
  }
  return parts.join(':');
}
