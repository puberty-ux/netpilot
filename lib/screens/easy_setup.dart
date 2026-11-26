import 'package:flutter/material.dart';

import '../main.dart';
import '../models.dart';
import '../services/router_fill.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'device_detail.dart';
import 'router_page.dart';

/// Simple, plain-language tasks at the top of the Control tab.
class EasySetup extends StatefulWidget {
  const EasySetup({super.key});
  @override
  State<EasySetup> createState() => _EasySetupState();
}

class _EasySetupState extends State<EasySetup> {
  @override
  Widget build(BuildContext context) {
    final blocked = app.store.blockedDevices();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _task(
        Icons.rocket_launch_rounded,
        NP.accent,
        'Make a device faster',
        'Give a phone, PC or console priority',
        () => _pickDevice('Which device should go first?', (d) => _openDevice(d)),
      ),
      _task(
        Icons.block_rounded,
        NP.bad,
        'Block a device',
        'Kick someone off your Wi-Fi',
        () => _pickDevice('Which device do you want to block?', (d) => _openDevice(d)),
      ),
      _task(
        Icons.password_rounded,
        NP.accent2,
        'Change Wi-Fi password',
        'Set a new password for your Wi-Fi',
        _changeWifiPassword,
      ),
      _task(
        Icons.show_chart_rounded,
        NP.upload,
        'Turn on live traffic',
        'Lets NetPilot show your internet speed',
        () => openRouterPage(context, 'Turn on live traffic', '/',
            hint:
                'In the router menu tap Access Management, then SNMP. Set SNMP to Activated, Get Community to "public", and tap SAVE. Then come back and pull down on the Home screen.'),
      ),
      _task(
        Icons.admin_panel_settings_rounded,
        NP.warn,
        'Change router login password',
        'Stop others from changing your settings',
        () => openRouterPage(context, 'Router password', '/',
            hint:
                'In the router menu tap Maintenance, then Administration. Type a new password twice and tap SAVE. Then put the same password in NetPilot Settings.'),
      ),
      if (blocked.isNotEmpty) ...[
        const SectionTitle('Blocked devices'),
        NPCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (final e in blocked.entries)
              ListTile(
                leading: const IconBadge(Icons.block_rounded, color: NP.bad, size: 38),
                title: Text(e.value, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(e.key, style: const TextStyle(color: NP.muted, fontSize: 12, fontFamily: 'monospace')),
                trailing: TextButton(onPressed: () => _unblock(e.key, e.value), child: const Text('Unblock')),
              ),
          ]),
        ),
      ],
    ]);
  }

  Widget _task(IconData icon, Color color, String title, String sub, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: NPCard(
          onTap: onTap,
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            IconBadge(icon, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 2),
                Text(sub, style: const TextStyle(color: NP.muted, fontSize: 12)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: NP.muted),
          ]),
        ),
      );

  Future<void> _openDevice(NetDevice d) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => DeviceDetail(device: d)));
    if (mounted) setState(() {});
  }

  Future<void> _pickDevice(String question, void Function(NetDevice) then) async {
    if (app.devices.isEmpty) await app.refreshDevices();
    if (!mounted) return;
    final picked = await showModalBottomSheet<NetDevice>(
      context: context,
      backgroundColor: NP.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(question, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          ),
          if (app.devices.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No devices found yet. Check Settings and try again.', style: TextStyle(color: NP.muted)),
            ),
          Flexible(
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
              for (final d in app.devices)
                ListTile(
                  leading: IconBadge(d.icon, color: d.online == true ? NP.accent : NP.muted, size: 40),
                  title: Text(d.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(d.ip, style: const TextStyle(color: NP.muted)),
                  onTap: () => Navigator.pop(ctx, d),
                ),
            ]),
          ),
        ]),
      ),
    );
    if (picked != null) then(picked);
  }

  Future<void> _unblock(String mac, String name) async {
    final d = NetDevice(mac: mac, ip: '', hostname: name);
    final saved = await runFillJob(
      context,
      FillJob.block(
        device: d,
        block: false,
        path: app.store.pathFor('wireless', '/basic/home_wireless.htm'),
        onSaved: () => app.store.setBlocked(mac, false, name),
      ),
    );
    if (saved && mounted) setState(() {});
  }

  Future<void> _changeWifiPassword() async {
    final c = TextEditingController();
    String? error;
    final pass = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: NP.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('New Wi-Fi password', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text(
              'Use 8 to 63 characters. After saving, every device, including this phone, has to reconnect with the new password.',
              style: TextStyle(color: NP.muted, fontSize: 14, height: 1.45),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: c,
              autofocus: true,
              decoration: InputDecoration(labelText: 'New password', errorText: error),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () {
                final v = c.text;
                if (v.length < 8 || v.length > 63) {
                  setSheet(() => error = 'Needs 8 to 63 characters');
                  return;
                }
                if (v.codeUnits.any((u) => u < 32 || u > 126)) {
                  setSheet(() => error = 'Use English letters, numbers and symbols only');
                  return;
                }
                Navigator.pop(ctx, v);
              },
              child: const Text('Continue'),
            ),
          ]),
        ),
      ),
    );
    if (pass == null || !mounted) return;
    await runFillJob(
      context,
      FillJob.wifiPassword(password: pass, path: app.store.pathFor('wireless', '/basic/home_wireless.htm')),
    );
  }
}
