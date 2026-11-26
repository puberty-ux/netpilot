import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../models.dart';
import '../services/net_controller.dart';
import '../services/router_fill.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'router_page.dart';

class DeviceDetail extends StatefulWidget {
  final NetDevice device;
  const DeviceDetail({super.key, required this.device});
  @override
  State<DeviceDetail> createState() => _DeviceDetailState();
}

class _DeviceDetailState extends State<DeviceDetail> {
  final List<int?> _pings = [];
  bool _pinging = false;
  late Priority _priority = _loadPriority();
  late bool _blocked = app.store.isBlocked(widget.device.mac);

  NetDevice get d => widget.device;

  Priority _loadPriority() {
    final v = app.store.priorityOf(widget.device.mac);
    return Priority.values.firstWhere((p) => p.name == v, orElse: () => Priority.normal);
  }

  Widget _priorityTile(Priority p) {
    final selected = p == _priority;
    final color = switch (p) {
      Priority.top => NP.accent,
      Priority.high => NP.accent2,
      Priority.normal => NP.muted,
      Priority.low => NP.warn,
    };
    final icon = switch (p) {
      Priority.top => Icons.rocket_launch_rounded,
      Priority.high => Icons.trending_up_rounded,
      Priority.normal => Icons.horizontal_rule_rounded,
      Priority.low => Icons.trending_down_rounded,
    };
    return Material(
      color: selected ? color.withValues(alpha: 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: selected ? null : () => _setPriority(p),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            IconBadge(icon, color: color, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 2),
                Text(p.explain, style: const TextStyle(color: NP.muted, fontSize: 12, height: 1.35)),
              ]),
            ),
            if (selected) Icon(Icons.check_circle_rounded, color: color),
          ]),
        ),
      ),
    );
  }

  Future<bool> _confirm(String title, String body, String action, {bool danger = false}) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: NP.surface,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text(body, style: const TextStyle(color: NP.muted, fontSize: 14, height: 1.45)),
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: danger ? NP.bad : null,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
        ]),
      ),
    );
    return ok == true;
  }

  Future<void> _setPriority(Priority p) async {
    final rule = app.store.qosRuleFor(d.mac);
    final ok = await _confirm(
      '${p.title} for ${d.displayName}?',
      '${p.explain}\n\nNetPilot will open your router, fill in the settings for you, and you just tap Save.',
      'Continue',
    );
    if (!ok || !mounted) return;
    final job = FillJob.priority(
      device: d,
      level: p,
      ruleIndex: rule,
      path: app.store.pathFor('qos', '/advanced/adv_qos.htm'),
      onSaved: () => app.store.setPriority(d.mac, p == Priority.normal ? null : p.name, rule),
    );
    final saved = await runFillJob(context, job);
    if (saved && mounted) setState(() => _priority = p);
  }

  Future<bool> _isThisPhone() async {
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
      return ifs.any((i) => i.addresses.any((a) => a.address == d.ip));
    } catch (_) {
      return false;
    }
  }

  Future<void> _toggleBlock() async {
    final block = !_blocked;
    if (block && await _isThisPhone()) {
      if (!mounted) return;
      await _confirm('This is your phone',
          'Blocking it would cut NetPilot off from your router. Pick a different device.', 'OK');
      return;
    }
    if (!mounted) return;
    final ok = await _confirm(
      block ? 'Block ${d.displayName}?' : 'Unblock ${d.displayName}?',
      block
          ? 'It will be kicked off your Wi-Fi and can\'t join again until you unblock it here. Devices plugged in with a cable aren\'t affected.'
          : 'It will be able to join your Wi-Fi again with the password.',
      block ? 'Block device' : 'Unblock device',
      danger: block,
    );
    if (!ok || !mounted) return;
    final job = FillJob.block(
      device: d,
      block: block,
      path: app.store.pathFor('wireless', '/basic/home_wireless.htm'),
      onSaved: () => app.store.setBlocked(d.mac, block, d.displayName),
    );
    final saved = await runFillJob(context, job);
    if (saved && mounted) setState(() => _blocked = block);
  }

  Future<void> _pingTest() async {
    setState(() {
      _pinging = true;
      _pings.clear();
    });
    for (var i = 0; i < 10 && mounted; i++) {
      final ms = await NetController.ping(d.ip);
      if (!mounted) return;
      setState(() => _pings.add(ms));
    }
    if (mounted) setState(() => _pinging = false);
  }

  void _copy(String label, String v) {
    Clipboard.setData(ClipboardData(text: v));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label copied')));
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: d.nickname ?? d.hostname);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NP.surface,
        title: const Text('Rename device'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Dad\'s phone')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Reset')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    if (name == null) return;
    await app.rename(d, name);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final on = d.online == true;
    final ok = _pings.whereType<int>().toList();
    final loss = _pings.isEmpty ? 0 : ((_pings.length - ok.length) * 100 ~/ _pings.length);
    final avg = ok.isEmpty ? null : (ok.reduce((a, b) => a + b) / ok.length).round();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Device'),
        actions: [IconButton(icon: const Icon(Icons.edit_rounded), onPressed: _rename)],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          NPCard(
            child: Column(children: [
              const SizedBox(height: 6),
              IconBadge(d.icon, color: on ? NP.accent : NP.muted, size: 72),
              const SizedBox(height: 12),
              Text(d.displayName, textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                StatusDot(on ? NP.good : NP.muted),
                const SizedBox(width: 6),
                Text(on ? 'Connected' : 'Not responding', style: const TextStyle(color: NP.muted)),
              ]),
              const SizedBox(height: 6),
            ]),
          ),
          const SectionTitle('Details'),
          NPCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(children: [
              _row('IP address', d.ip, copy: true),
              _row('MAC address', d.mac, copy: true, mono: true),
              _row('Host name', d.hostname.isEmpty ? '—' : d.hostname),
              _row('Seen via', switch (d.source) {
                DeviceSource.dhcp => 'DHCP table',
                DeviceSource.arp => 'ARP (SNMP)',
                DeviceSource.both => 'DHCP + ARP',
              }),
              if (d.lease != null) _row('Lease', d.lease!),
              _row('Latency', d.latencyMs == null ? '—' : '${d.latencyMs} ms', last: true),
            ]),
          ),
          const SectionTitle('Connection test'),
          NPCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                _miniStat('Sent', '${_pings.length}/10'),
                _miniStat('Average', avg == null ? '—' : '$avg ms'),
                _miniStat('Loss', '$loss%'),
              ]),
              const SizedBox(height: 12),
              SizedBox(
                height: 36,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(10, (i) {
                    final v = i < _pings.length ? _pings[i] : null;
                    final h = v == null ? 4.0 : (8 + (v.clamp(0, 200) / 200) * 28).toDouble();
                    final c = i >= _pings.length ? NP.line : (v == null ? NP.bad : NP.accent);
                    return Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        height: h,
                        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _pinging ? null : _pingTest,
                  icon: const Icon(Icons.network_ping_rounded),
                  label: Text(_pinging ? 'Testing…' : 'Run ping test'),
                ),
              ),
            ]),
          ),
          const SectionTitle('Internet priority'),
          NPCard(
            padding: const EdgeInsets.all(8),
            child: Column(children: [
              for (final p in Priority.values) _priorityTile(p),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text(
              'When the internet is busy, the router lets higher-priority devices go first. It can\'t set an exact speed.',
              style: TextStyle(color: NP.muted, fontSize: 12, height: 1.4),
            ),
          ),
          const SectionTitle('Wi-Fi access'),
          NPCard(
            child: Row(children: [
              IconBadge(_blocked ? Icons.block_rounded : Icons.wifi_rounded, color: _blocked ? NP.bad : NP.good),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_blocked ? 'Blocked from Wi-Fi' : 'Allowed on Wi-Fi',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  Text(_blocked ? 'Can\'t join your Wi-Fi' : 'Can use your Wi-Fi normally',
                      style: const TextStyle(color: NP.muted, fontSize: 12)),
                ]),
              ),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  backgroundColor: (_blocked ? NP.good : NP.bad).withValues(alpha: 0.18),
                  foregroundColor: _blocked ? NP.good : NP.bad,
                ),
                onPressed: _toggleBlock,
                child: Text(_blocked ? 'Unblock' : 'Block'),
              ),
            ]),
          ),
          const SectionTitle('More'),
          _actionTile(
            Icons.push_pin_rounded,
            NP.warn,
            'Keep the same address',
            'Makes priority settings stick to this device',
            () {
              Clipboard.setData(ClipboardData(text: d.mac));
              openRouterPage(context, 'LAN & DHCP', app.store.pathFor('lan', '/basic/home_lan.htm'),
                  hint: 'MAC ${d.mac} is copied. In the DHCP part of this page, add a fixed address ${d.ip} for this MAC, then Save.');
            },
          ),
        ],
      ),
    );
  }

  Widget _row(String k, String v, {bool copy = false, bool mono = false, bool last = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: NP.line)),
      ),
      child: Row(children: [
        Expanded(child: Text(k, style: const TextStyle(color: NP.muted))),
        Flexible(
          child: Text(v,
              textAlign: TextAlign.right,
              style: TextStyle(fontWeight: FontWeight.w600, fontFamily: mono ? 'monospace' : null)),
        ),
        if (copy)
          InkWell(
            onTap: () => _copy(k, v),
            child: const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(Icons.copy_rounded, size: 16, color: NP.muted),
            ),
          ),
      ]),
    );
  }

  Widget _miniStat(String label, String value) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: NP.muted, fontSize: 12)),
          Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _actionTile(IconData icon, Color color, String title, String sub, VoidCallback onTap) {
    return NPCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        IconBadge(icon, color: color),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            Text(sub, style: const TextStyle(color: NP.muted, fontSize: 12)),
          ]),
        ),
        const Icon(Icons.chevron_right_rounded, color: NP.muted),
      ]),
    );
  }
}
