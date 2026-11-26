import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';

class WebResult {
  final List<NetDevice> devices;
  final String? error;
  final bool authFailed;
  WebResult(this.devices, {this.error, this.authFailed = false});
}

/// Reads the DHCP client table from the router's web interface
/// (TrendChip-based TP-Link ADSL routers such as the TD-W8961N v1-v3).
class RouterWeb {
  final RouterSettings s;
  RouterWeb(this.s);

  static const candidatePages = [
    '/basic/home_lan.htm',
    '/status/status_deviceinfo.htm',
    '/status/status_lan.htm',
    '/maintenance/tools_dhcp.htm',
  ];

  Map<String, String> get _headers => {
        'Authorization':
            'Basic ${base64Encode(utf8.encode('${s.username}:${s.password}'))}',
        'User-Agent': 'Mozilla/5.0 (Linux; Android) NetPilot',
        // TrendChip firmware answers 403 to inner pages without a same-site Referer.
        'Referer': 'http://${s.host}/',
      };

  Uri _uri(String path) => Uri.parse('http://${s.host}$path');

  /// Quick reachability + auth check. Returns null if OK, else a message.
  Future<String?> check() async {
    try {
      final r = await http
          .get(_uri('/'), headers: _headers)
          .timeout(const Duration(seconds: 4));
      if (r.statusCode == 401) return 'Wrong router username or password';
      return null;
    } on TimeoutException {
      return 'Router at ${s.host} did not answer';
    } catch (e) {
      return 'Cannot reach ${s.host}: $e';
    }
  }

  Future<WebResult> fetchDhcpClients() async {
    final found = <String, NetDevice>{};
    var anyOk = false;
    var auth = false;
    String? lastErr;
    for (final page in candidatePages) {
      try {
        final r = await http
            .get(_uri(page), headers: _headers)
            .timeout(const Duration(seconds: 5));
        if (r.statusCode == 401) {
          auth = true;
          continue;
        }
        if (r.statusCode == 403) continue;
        if (r.statusCode != 200) continue;
        anyOk = true;
        final body = latin1.decode(r.bodyBytes, allowInvalid: true);
        for (final d in parseDevices(body)) {
          if (d.ip == s.host) continue;
          final prev = found[d.mac];
          if (prev == null) {
            found[d.mac] = d;
          } else if (prev.hostname.isEmpty && d.hostname.isNotEmpty) {
            prev.hostname = d.hostname;
          }
        }
      } on TimeoutException {
        lastErr = 'Router did not answer in time';
      } catch (e) {
        lastErr = 'Cannot reach router: $e';
      }
    }
    if (found.isEmpty && auth && !anyOk) {
      return WebResult([], error: 'Wrong router username or password', authFailed: true);
    }
    if (found.isEmpty && !anyOk) {
      return WebResult([], error: lastErr ?? 'Router web pages not found');
    }
    return WebResult(found.values.toList());
  }

  // ------------------------------------------------------------------ parsing
  static final _ipRe = RegExp(r'\b((?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3})\b');
  static final _macRe = RegExp(r'\b([0-9A-Fa-f]{2}(?:[:-][0-9A-Fa-f]{2}){5})\b');
  static final _rowRe = RegExp(r'<tr[^>]*>(.*?)</tr>', caseSensitive: false, dotAll: true);
  static final _cellRe = RegExp(r'<t[dh][^>]*>(.*?)</t[dh]>', caseSensitive: false, dotAll: true);

  static String _clean(String html) => html
      .replaceAll(RegExp(r'<script.*?</script>', caseSensitive: false, dotAll: true), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static List<NetDevice> parseDevices(String html) {
    final out = <NetDevice>[];
    final seen = <String>{};

    // 1) Proper HTML tables: one row per client.
    for (final row in _rowRe.allMatches(html)) {
      final rowHtml = row.group(1)!;
      if (_rowRe.hasMatch(rowHtml)) continue; // nested table wrapper row
      final cells = _cellRe.allMatches(rowHtml).map((m) => _clean(m.group(1)!)).toList();
      if (cells.length < 2) continue;
      String? ip, mac, name, lease;
      for (final c in cells) {
        if (mac == null && _macRe.hasMatch(c) && c.length <= 20) {
          mac = normalizeMac(_macRe.firstMatch(c)!.group(1)!);
        } else if (ip == null && _ipRe.hasMatch(c) && c.length <= 16) {
          ip = _ipRe.firstMatch(c)!.group(1);
        }
      }
      if (ip == null || mac == null) continue;
      for (final c in cells) {
        if (c.isEmpty || _ipRe.hasMatch(c) || _macRe.hasMatch(c)) continue;
        final looksLikeTime = RegExp(r'\d+\s*:\s*\d+|\bday|\bsec|\bmin|\bhour', caseSensitive: false).hasMatch(c);
        if (looksLikeTime) {
          lease ??= c;
          continue;
        }
        if (RegExp(r'^\d+$').hasMatch(c)) continue;
        if (RegExp(r'^(static|dynamic|enabled?|disabled?|yes|no|lan|wlan)$', caseSensitive: false).hasMatch(c)) continue;
        name ??= c;
      }
      if (mac == '00:00:00:00:00:00' || mac == 'FF:FF:FF:FF:FF:FF') continue;
      if (seen.add(mac)) {
        out.add(NetDevice(mac: mac, ip: ip, hostname: name ?? '', lease: lease));
      }
    }
    if (out.isNotEmpty) return out;

    // 2) Fallback: clients held in JavaScript arrays / document.write calls.
    for (final m in _macRe.allMatches(html)) {
      final mac = normalizeMac(m.group(1)!);
      if (mac == '00:00:00:00:00:00' || mac == 'FF:FF:FF:FF:FF:FF' || seen.contains(mac)) continue;
      final int start = m.start - 160 < 0 ? 0 : m.start - 160;
      final int end = m.end + 160 > html.length ? html.length : m.end + 160;
      final window = html.substring(start, end);
      final ipM = _ipRe.firstMatch(window);
      if (ipM == null) continue;
      String name = '';
      final quoted = RegExp(r'''["']([^"'<>]{1,40})["']''').allMatches(window.substring(0, (m.start - start)));
      for (final q in quoted.toList().reversed) {
        final v = q.group(1)!.trim();
        if (v.isEmpty || _ipRe.hasMatch(v) || _macRe.hasMatch(v)) continue;
        name = v;
        break;
      }
      seen.add(mac);
      out.add(NetDevice(mac: mac, ip: ipM.group(1)!, hostname: name));
    }
    return out;
  }
}
