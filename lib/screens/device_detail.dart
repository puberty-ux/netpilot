import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../models.dart';
import '../services/net_controller.dart';
import '../services/settings_store.dart';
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

  NetDevice get d => widget.device;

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

  String _path(String keyword, String fallback) {
    for (final l in app.store.links()) {
      if (l.title.toLowerCase().contains(keyword)) return l.path;
    }
    return fallback;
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
          const SectionTitle('Control'),
          _actionTile(
            Icons.block_rounded,
            NP.bad,
            'Block from Wi-Fi',
            'Add this MAC to the router\'s wireless MAC filter',
            () {
              Clipboard.setData(ClipboardData(text: d.mac));
              openRouterPage(context, 'Wireless MAC filter', _path('wireless', '/basic/home_wireless.htm'),
                  hint: 'MAC ${d.mac} is copied. Scroll to "Wireless MAC Address Filter", set it to Active / Deny, paste the MAC and Save.');
            },
          ),
          const SizedBox(height: 10),
          _actionTile(
            Icons.speed_rounded,
            NP.accent2,
            'Prioritize with QoS',
            'Give this device high or low priority',
            () {
              Clipboard.setData(ClipboardData(text: d.ip));
              openRouterPage(context, 'QoS rules', _path('qos', SettingsStore.defaultLinks[3].path),
                  hint: 'IP ${d.ip} is copied. Activate QoS, add a rule with this IP as Source, and pick a queue: high to favour it, low to slow it down. This router cannot set an exact speed cap.');
            },
          ),
          const SizedBox(height: 10),
          _actionTile(
            Icons.push_pin_rounded,
            NP.warn,
            'Reserve this IP',
            'Keep the same address for this device',
            () {
              Clipboard.setData(ClipboardData(text: d.mac));
              openRouterPage(context, 'LAN & DHCP', _path('lan', '/basic/home_lan.htm'),
                  hint: 'MAC ${d.mac} is copied. In the DHCP section, add a static lease for ${d.ip} with this MAC and Save.');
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
