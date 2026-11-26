import 'package:flutter/material.dart';

import '../main.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'device_detail.dart';

enum _Filter { all, online, offline }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});
  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  String _q = '';
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final all = app.devices;
        var list = all.where((d) {
          if (_filter == _Filter.online && d.online != true) return false;
          if (_filter == _Filter.offline && d.online == true) return false;
          if (_q.isEmpty) return true;
          final q = _q.toLowerCase();
          return d.displayName.toLowerCase().contains(q) ||
              d.ip.contains(q) ||
              d.mac.toLowerCase().contains(q);
        }).toList();
        final onlineCount = all.where((d) => d.online == true).length;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Devices'),
            actions: [
              if (app.scanning)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
                )
              else
                IconButton(
                  tooltip: 'Scan again',
                  icon: const Icon(Icons.radar_rounded),
                  onPressed: app.refreshDevices,
                ),
            ],
          ),
          body: RefreshIndicator(
            color: NP.accent,
            onRefresh: app.refreshDevices,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                TextField(
                  onChanged: (v) => setState(() => _q = v),
                  decoration: const InputDecoration(
                    hintText: 'Search name, IP or MAC',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  _chip('All ${all.length}', _Filter.all),
                  _chip('Online $onlineCount', _Filter.online),
                  _chip('Offline ${all.length - onlineCount}', _Filter.offline),
                ]),
                if (app.webError != null) ...[
                  const SizedBox(height: 12),
                  InfoNote('Router list: ${app.webError}. Check the address and password in Settings.',
                      icon: Icons.error_outline_rounded, color: NP.bad),
                ],
                if (app.snmpArpNote != null && app.webError == null) ...[
                  const SizedBox(height: 12),
                  InfoNote('${app.snmpArpNote}. Turn on SNMP to also see devices with fixed IPs.'),
                ],
                const SizedBox(height: 8),
                if (list.isEmpty && !app.scanning)
                  Padding(
                    padding: const EdgeInsets.only(top: 60),
                    child: Column(children: [
                      const IconBadge(Icons.wifi_find_rounded, color: NP.muted, size: 64),
                      const SizedBox(height: 14),
                      Text(all.isEmpty ? 'No devices yet' : 'Nothing matches',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      const Text('Pull down to scan your network', style: TextStyle(color: NP.muted)),
                    ]),
                  ),
                for (final d in list) ...[
                  const SizedBox(height: 10),
                  _DeviceTile(d),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _chip(String label, _Filter f) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _filter == f,
          onSelected: (_) => setState(() => _filter = f),
          showCheckmark: false,
          selectedColor: NP.accent.withValues(alpha: 0.22),
          backgroundColor: NP.surface,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
}

class _DeviceTile extends StatelessWidget {
  final NetDevice d;
  const _DeviceTile(this.d);

  @override
  Widget build(BuildContext context) {
    final on = d.online == true;
    return NPCard(
      padding: const EdgeInsets.all(14),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DeviceDetail(device: d))),
      child: Row(children: [
        Stack(clipBehavior: Clip.none, children: [
          IconBadge(d.icon, color: on ? NP.accent : NP.muted),
          Positioned(right: -2, bottom: -2, child: StatusDot(on ? NP.good : NP.muted)),
        ]),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.displayName,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(d.ip, style: const TextStyle(color: NP.text, fontSize: 13)),
            Text(d.mac, style: const TextStyle(color: NP.muted, fontSize: 12, fontFamily: 'monospace')),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (d.latencyMs != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _latColor(d.latencyMs!).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('${d.latencyMs} ms',
                  style: TextStyle(color: _latColor(d.latencyMs!), fontSize: 12, fontWeight: FontWeight.w700)),
            )
          else
            Text(on ? 'Online' : 'Offline', style: const TextStyle(color: NP.muted, fontSize: 12)),
          const SizedBox(height: 6),
          const Icon(Icons.chevron_right_rounded, color: NP.muted),
        ]),
      ]),
    );
  }

  static Color _latColor(int ms) => ms < 30 ? NP.good : (ms < 120 ? NP.warn : NP.bad);
}
