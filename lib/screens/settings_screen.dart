import 'dart:io';

import 'package:flutter/material.dart';

import '../main.dart';
import '../models.dart';
import '../services/router_web.dart';
import '../services/snmp.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SettingsScreen extends StatefulWidget {
  final bool firstRun;
  const SettingsScreen({super.key, this.firstRun = false});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final RouterSettings s = app.settings;
  late final _host = TextEditingController(text: s.host);
  late final _user = TextEditingController(text: s.username);
  late final _pass = TextEditingController(text: s.password);
  late final _comm = TextEditingController(text: s.snmpCommunity);
  late final _telPort = TextEditingController(text: '${s.telnetPort}');
  late final _telPass = TextEditingController(text: s.telnetPassword);
  late int _ver = s.snmpVersion;
  bool _showPass = false;
  bool _testing = false;
  List<(String, bool, String)> _results = [];

  RouterSettings _collect() => RouterSettings(
        host: _host.text.trim().isEmpty ? '192.168.1.1' : _host.text.trim(),
        username: _user.text,
        password: _pass.text,
        snmpCommunity: _comm.text.trim().isEmpty ? 'public' : _comm.text.trim(),
        snmpVersion: _ver,
        telnetPort: int.tryParse(_telPort.text) ?? 23,
        telnetPassword: _telPass.text,
      );

  Future<void> _test() async {
    final ns = _collect();
    setState(() {
      _testing = true;
      _results = [];
    });
    final web = await RouterWeb(ns).check();
    String snmpMsg;
    bool snmpOk;
    try {
      final v = await SnmpClient(host: ns.host, community: ns.snmpCommunity, version: ns.snmpVersion)
          .get(Oids.sysDescr);
      snmpOk = true;
      snmpMsg = v.value.asString;
    } catch (e) {
      snmpOk = false;
      snmpMsg = 'Off or wrong community';
    }
    bool telOk;
    try {
      final so = await Socket.connect(ns.host, ns.telnetPort, timeout: const Duration(seconds: 3));
      so.destroy();
      telOk = true;
    } catch (_) {
      telOk = false;
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _results = [
        ('Web login', web == null, web ?? 'Logged in'),
        ('SNMP', snmpOk, snmpMsg),
        ('Telnet', telOk, telOk ? 'Port ${ns.telnetPort} open' : 'Closed or disabled'),
      ];
    });
  }

  Future<void> _save() async {
    final ns = _collect();
    if (widget.firstRun) {
      await app.store.save(ns);
      app.settings = ns;
      await app.store.markSetupDone();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const Shell()));
    } else {
      app.applySettings(ns);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.firstRun,
        title: Text(widget.firstRun ? 'Welcome' : 'Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          if (widget.firstRun) ...[
            const Row(children: [
              IconBadge(Icons.router_rounded, size: 56),
              SizedBox(width: 14),
              Expanded(
                child: Text('Connect NetPilot to your router. The defaults match the sticker on a TP-Link TD-W8961N.',
                    style: TextStyle(fontSize: 14, height: 1.4)),
              ),
            ]),
            const SizedBox(height: 8),
          ],
          const SectionTitle('Router'),
          TextField(controller: _host, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Router address', prefixIcon: Icon(Icons.lan_rounded))),
          const SizedBox(height: 10),
          TextField(controller: _user, decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_rounded))),
          const SizedBox(height: 10),
          TextField(
            controller: _pass,
            obscureText: !_showPass,
            decoration: InputDecoration(
              labelText: 'Password',
              prefixIcon: const Icon(Icons.key_rounded),
              suffixIcon: IconButton(
                icon: Icon(_showPass ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                onPressed: () => setState(() => _showPass = !_showPass),
              ),
            ),
          ),
          const SectionTitle('SNMP'),
          TextField(controller: _comm, decoration: const InputDecoration(labelText: 'Community (read)', prefixIcon: Icon(Icons.groups_rounded))),
          const SizedBox(height: 10),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text('v1')),
              ButtonSegment(value: 2, label: Text('v2c')),
            ],
            selected: {_ver},
            onSelectionChanged: (v) => setState(() => _ver = v.first),
          ),
          const SectionTitle('Telnet'),
          TextField(controller: _telPort, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port', prefixIcon: Icon(Icons.numbers_rounded))),
          const SizedBox(height: 10),
          TextField(
            controller: _telPass,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Telnet password (blank = same as above)', prefixIcon: Icon(Icons.terminal_rounded)),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: _testing ? null : _test,
            icon: _testing
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.wifi_tethering_rounded),
            label: Text(_testing ? 'Testing…' : 'Test connection'),
          ),
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 12),
            NPCard(
              child: Column(children: [
                for (final r in _results)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Icon(r.$2 ? Icons.check_circle_rounded : Icons.cancel_rounded, color: r.$2 ? NP.good : NP.bad, size: 20),
                      const SizedBox(width: 10),
                      SizedBox(width: 80, child: Text(r.$1, style: const TextStyle(fontWeight: FontWeight.w700))),
                      Expanded(child: Text(r.$3, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: NP.muted, fontSize: 13))),
                    ]),
                  ),
              ]),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _save,
            child: Text(widget.firstRun ? 'Start' : 'Save'),
          ),
          const SizedBox(height: 16),
          const InfoNote(
            'Settings are stored only on this phone. NetPilot talks to the router directly over your Wi-Fi and sends nothing to the internet.',
            icon: Icons.lock_outline_rounded,
          ),
        ],
      ),
    );
  }
}
