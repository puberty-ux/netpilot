import 'package:flutter/material.dart';

import '../main.dart';
import '../services/net_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'router_page.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  final void Function(int tab) onNavigate;
  const HomeScreen({super.key, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final online = app.devices.where((d) => d.online == true).length;
        return Scaffold(
          appBar: AppBar(
            title: const Text('My Network'),
            actions: [
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_rounded),
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ],
          ),
          body: RefreshIndicator(
            color: NP.accent,
            onRefresh: () async {
              await Future.wait([app.refreshStatus(), app.refreshDevices()]);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                _RouterHero(onlineDevices: online),
                if (app.settings.usesDefaultPassword) ...[
                  const SizedBox(height: 12),
                  NPCard(
                    color: NP.warn.withValues(alpha: 0.12),
                    onTap: () => openRouterPage(context, 'Change admin password', '/'),
                    child: const Row(children: [
                      Icon(Icons.shield_outlined, color: NP.warn),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Your router still uses the default password "admin". Tap to open the router and change it (Maintenance → Administration).',
                          style: TextStyle(fontSize: 13, height: 1.35),
                        ),
                      ),
                    ]),
                  ),
                ],
                const SectionTitle('Live traffic'),
                // ignore: prefer_const_constructors
                _TrafficCard(),
                const SectionTitle('Quick actions'),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.55,
                  children: [
                    _Action(Icons.devices_rounded, 'Devices', '${app.devices.length} found', NP.accent, () => onNavigate(1)),
                    _Action(Icons.tune_rounded, 'Easy setup', 'Speed · Block · Wi-Fi', NP.accent2, () => onNavigate(2)),
                    _Action(Icons.terminal_rounded, 'Terminal', 'Telnet console', NP.upload, () => onNavigate(3)),
                    _Action(Icons.public_rounded, 'Router page', app.settings.host, NP.warn,
                        () => openRouterPage(context, 'Router', '/')),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RouterHero extends StatelessWidget {
  final int onlineDevices;
  const _RouterHero({required this.onlineDevices});

  @override
  Widget build(BuildContext context) {
    final reach = app.routerReachable;
    final statusColor = reach == null ? NP.muted : (reach ? NP.good : NP.bad);
    final statusText = reach == null
        ? 'Checking…'
        : reach
            ? 'Online · ${app.routerLatencyMs ?? '-'} ms'
            : 'Unreachable';
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF134E4A), Color(0xFF1E3A8A)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const IconBadge(Icons.router_rounded, color: Colors.white, size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  (app.sysName?.isNotEmpty ?? false) ? app.sysName! : 'TP-Link Router',
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Row(children: [
                  StatusDot(statusColor),
                  const SizedBox(width: 6),
                  Text(statusText, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                ]),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            _HeroStat('Devices', '${app.devices.length}', sub: '$onlineDevices online'),
            _HeroStat('Uptime', app.uptime == null ? '—' : formatUptime(app.uptime!)),
            _HeroStat('Address', app.settings.host),
          ]),
          if (app.sysDescr != null && app.sysDescr!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(app.sysDescr!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white60, fontSize: 12)),
          ],
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  final String label, value;
  final String? sub;
  const _HeroStat(this.label, this.value, {this.sub});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(height: 2),
        Text(value,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
        if (sub != null) Text(sub!, style: const TextStyle(color: Colors.white60, fontSize: 11)),
      ]),
    );
  }
}

class _TrafficCard extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _TrafficCard();

  @override
  Widget build(BuildContext context) {
    if (app.snmpError != null) {
      return NPCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            IconBadge(Icons.show_chart_rounded, color: NP.muted),
            SizedBox(width: 12),
            Expanded(
              child: Text('Live traffic needs SNMP',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ),
          ]),
          const SizedBox(height: 12),
          const Text(
            'Turn on SNMP in your router (Access Management → SNMP, Get community "public"), then pull down to refresh.',
            style: TextStyle(color: NP.muted, fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: () => openRouterPage(context, 'Router', '/'),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Open router settings'),
          ),
        ]),
      );
    }
    return NPCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _Rate(Icons.south_rounded, 'Download', formatBps(app.downBps), NP.download),
          const SizedBox(width: 12),
          _Rate(Icons.north_rounded, 'Upload', formatBps(app.upBps), NP.upload),
        ]),
        const SizedBox(height: 14),
        TrafficChart(down: app.downHistory, up: app.upHistory),
        if (app.interfaces.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Text('Interface', style: TextStyle(color: NP.muted, fontSize: 12)),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButton<int>(
                value: app.trafficIface,
                isExpanded: true,
                isDense: true,
                underline: const SizedBox(),
                dropdownColor: NP.surface2,
                items: app.interfaces
                    .map((i) => DropdownMenuItem(value: i.index, child: Text('${i.name}  (#${i.index})')))
                    .toList(),
                onChanged: (v) {
                  if (v != null) app.selectIface(v);
                },
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}

class _Rate extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final Color color;
  const _Rate(this.icon, this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Row(children: [
        IconBadge(icon, color: color, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: NP.muted, fontSize: 12)),
            Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
        ),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final Color color;
  final VoidCallback onTap;
  const _Action(this.icon, this.title, this.sub, this.color, this.onTap);

  @override
  Widget build(BuildContext context) {
    return NPCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconBadge(icon, color: color, size: 38),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            Text(sub, overflow: TextOverflow.ellipsis, style: const TextStyle(color: NP.muted, fontSize: 12)),
          ]),
        ],
      ),
    );
  }
}
