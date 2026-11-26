import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../services/settings_store.dart';
import '../services/snmp.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'easy_setup.dart';
import 'router_page.dart';

class ControlScreen extends StatefulWidget {
  const ControlScreen({super.key});
  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> {
  late List<QuickLink> _links = app.store.links();

  Future<void> _editLink([int? index]) async {
    final existing = index == null ? null : _links[index];
    final t = TextEditingController(text: existing?.title ?? '');
    final p = TextEditingController(text: existing?.path ?? '/');
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NP.surface,
        title: Text(index == null ? 'Add router page' : 'Edit router page'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: t, decoration: const InputDecoration(labelText: 'Name')),
          const SizedBox(height: 10),
          TextField(controller: p, decoration: const InputDecoration(labelText: 'Path, e.g. /advanced/adv_qos.htm')),
        ]),
        actions: [
          if (index != null)
            TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: const Text('Delete', style: TextStyle(color: NP.bad))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Save')),
        ],
      ),
    );
    if (res == null) return;
    setState(() {
      if (res == 'delete' && index != null) {
        _links.removeAt(index);
      } else if (res == 'save' && t.text.trim().isNotEmpty) {
        var path = p.text.trim();
        if (!path.startsWith('/')) path = '/$path';
        final l = QuickLink(t.text.trim(), path);
        if (index == null) {
          _links.add(l);
        } else {
          _links[index] = l;
        }
      }
    });
    await app.store.saveLinks(_links);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Control')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text(
              'Pick what you want to do. NetPilot fills in the router settings for you, and you just tap Save.',
              style: TextStyle(color: NP.muted, fontSize: 14, height: 1.4),
            ),
          ),
          const EasySetup(),
          const SectionTitle('Advanced'),
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text('Router pages and SNMP tools', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('For people who know their router', style: TextStyle(color: NP.muted, fontSize: 12)),
            children: [
          SectionTitle('Router pages',
              trailing: IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_rounded, color: NP.accent),
                  onPressed: () => _editLink())),
          NPCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (var i = 0; i < _links.length; i++)
                ListTile(
                  leading: IconBadge(_iconFor(_links[i].title), color: NP.accent2, size: 38),
                  title: Text(_links[i].title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(_links[i].path, style: const TextStyle(color: NP.muted, fontSize: 12)),
                  trailing: const Icon(Icons.chevron_right_rounded, color: NP.muted),
                  onTap: () => openRouterPage(context, _links[i].title, _links[i].path),
                  onLongPress: () => _editLink(i),
                ),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text('Long-press a page to edit it. If one is missing on your firmware, open Router home and navigate from there.',
                style: TextStyle(color: NP.muted, fontSize: 12)),
          ),
          const SectionTitle('SNMP explorer'),
          const _SnmpExplorer(),
            ],
          ),
        ],
      ),
    );
  }

  IconData _iconFor(String t) {
    final s = t.toLowerCase();
    if (s.contains('qos')) return Icons.speed_rounded;
    if (s.contains('wireless') || s.contains('wi-fi')) return Icons.wifi_rounded;
    if (s.contains('lan') || s.contains('dhcp')) return Icons.lan_rounded;
    if (s.contains('snmp') || s.contains('access')) return Icons.admin_panel_settings_rounded;
    return Icons.public_rounded;
  }
}

class _SnmpExplorer extends StatefulWidget {
  const _SnmpExplorer();
  @override
  State<_SnmpExplorer> createState() => _SnmpExplorerState();
}

class _SnmpExplorerState extends State<_SnmpExplorer> {
  final _oid = TextEditingController(text: '1.3.6.1.2.1.1');
  List<SnmpVarBind> _rows = [];
  String? _error;
  bool _busy = false;

  static const presets = {
    'System': '1.3.6.1.2.1.1',
    'Interfaces': '1.3.6.1.2.1.2.2.1.2',
    'Traffic in': '1.3.6.1.2.1.2.2.1.10',
    'ARP table': '1.3.6.1.2.1.4.22.1.2',
  };

  Future<void> _run(bool walk) async {
    setState(() {
      _busy = true;
      _error = null;
      _rows = [];
    });
    try {
      final c = app.snmp;
      final oid = _oid.text.trim();
      final res = walk ? await c.walk(oid, max: 200) : [await c.get(oid)];
      setState(() => _rows = res);
      if (res.isEmpty) setState(() => _error = 'No values under this OID');
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return NPCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Community "${app.settings.snmpCommunity}" · v${app.settings.snmpVersion == 1 ? '1' : '2c'}',
            style: const TextStyle(color: NP.muted, fontSize: 12)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in presets.entries)
            ActionChip(
              label: Text(e.key),
              backgroundColor: NP.surface2,
              side: BorderSide.none,
              onPressed: () {
                _oid.text = e.value;
                _run(true);
              },
            ),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _oid,
          keyboardType: TextInputType.number,
          style: const TextStyle(fontFamily: 'monospace'),
          decoration: const InputDecoration(labelText: 'OID'),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton(onPressed: _busy ? null : () => _run(false), child: const Text('Get')),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(onPressed: _busy ? null : () => _run(true), child: const Text('Walk')),
          ),
        ]),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 14), child: LinearProgressIndicator()),
        if (_error != null) ...[
          const SizedBox(height: 12),
          InfoNote(_error!, icon: Icons.error_outline_rounded, color: NP.bad),
        ],
        if (_rows.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final r in _rows)
            InkWell(
              onLongPress: () => Clipboard.setData(ClipboardData(text: '${r.oid} = ${r.value.asString}')),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: NP.line))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.oid, style: const TextStyle(color: NP.muted, fontSize: 11, fontFamily: 'monospace')),
                  const SizedBox(height: 2),
                  Text(r.value.asString, style: const TextStyle(fontSize: 13)),
                ]),
              ),
            ),
        ],
      ]),
    );
  }
}
