import 'dart:async';

import 'package:flutter/material.dart';

import '../main.dart';
import '../services/telnet.dart';
import '../theme.dart';

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key});
  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  TelnetClient? _client;
  StreamSubscription<String>? _outSub;
  StreamSubscription<bool>? _stateSub;
  final _buffer = StringBuffer();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _connected = false;
  bool _connecting = false;
  late List<String> _commands = app.store.commands();

  static final _dangerous = RegExp(r'reboot|restore|default|erase|reset|upgrade', caseSensitive: false);

  Future<void> _connect() async {
    setState(() => _connecting = true);
    final s = app.settings;
    final c = TelnetClient(
      host: s.host,
      port: s.telnetPort,
      username: s.username,
      password: s.effectiveTelnetPassword,
    );
    _outSub = c.output.listen((t) {
      _buffer.write(t);
      if (_buffer.length > 60000) {
        final keep = _buffer.toString().substring(_buffer.length - 40000);
        _buffer
          ..clear()
          ..write(keep);
      }
      if (!mounted) return;
      setState(() {});
      _scrollDown();
    });
    _stateSub = c.connectedChanges.listen((v) {
      if (mounted) setState(() => _connected = v);
    });
    try {
      _buffer.write('Connecting to ${s.host}:${s.telnetPort}…\n');
      await c.connect();
      _client = c;
    } catch (e) {
      _buffer.write('Could not connect: $e\nIs telnet enabled on the router (Access Management → ACL → Telnet)?\n');
      await _outSub?.cancel();
      await _stateSub?.cancel();
      c.dispose();
    }
    if (mounted) setState(() => _connecting = false);
  }

  Future<void> _disconnect() async {
    await _outSub?.cancel();
    await _stateSub?.cancel();
    _client?.dispose();
    _client = null;
    _buffer.write('\n[disconnected]\n');
    if (mounted) setState(() => _connected = false);
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send(String cmd) async {
    if (_client == null || !_connected) return;
    if (_dangerous.hasMatch(cmd)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: NP.surface,
          title: const Text('Are you sure?'),
          content: Text('"$cmd" can restart or reset your router. Everyone will lose internet for a minute or two.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: NP.bad),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Run it'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    _client!.send(cmd);
    _input.clear();
  }

  Future<void> _editCommands() async {
    final c = TextEditingController(text: _commands.join('\n'));
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NP.surface,
        title: const Text('Quick commands'),
        content: TextField(
          controller: c,
          maxLines: 8,
          style: const TextStyle(fontFamily: 'monospace'),
          decoration: const InputDecoration(hintText: 'One command per line'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    if (res == null) return;
    final list = res.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    setState(() => _commands = list);
    await app.store.saveCommands(list);
  }

  @override
  void dispose() {
    _outSub?.cancel();
    _stateSub?.cancel();
    _client?.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Terminal'),
        actions: [
          IconButton(tooltip: 'Edit quick commands', icon: const Icon(Icons.edit_note_rounded), onPressed: _editCommands),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.cleaning_services_rounded),
            onPressed: () => setState(() => _buffer.clear()),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Row(children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(shape: BoxShape.circle, color: _connected ? NP.good : NP.muted),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _connected ? 'Connected to ${app.settings.host}' : 'Telnet · ${app.settings.host}:${app.settings.telnetPort}',
                style: const TextStyle(color: NP.muted),
              ),
            ),
            if (_connected)
              OutlinedButton(onPressed: _disconnect, child: const Text('Disconnect'))
            else
              FilledButton.icon(
                onPressed: _connecting ? null : _connect,
                icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                label: Text(_connecting ? 'Connecting…' : 'Connect'),
              ),
          ]),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF05080F),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NP.line),
            ),
            child: _buffer.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Connect to open the router\'s command line.\nType ? to list the commands your firmware supports.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: NP.muted, height: 1.4),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(
                      _buffer.toString(),
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 12.5, color: Color(0xFF9EF0C8), height: 1.35),
                    ),
                  ),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            children: [
              for (final c in _commands)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    label: Text(c, style: TextStyle(fontFamily: 'monospace', color: _dangerous.hasMatch(c) ? NP.bad : NP.text)),
                    backgroundColor: NP.surface,
                    side: BorderSide.none,
                    onPressed: _connected ? () => _send(c) : null,
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  enabled: _connected,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(hintText: 'Type a command', prefixText: '> '),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _connected ? () => _send(_input.text) : null,
                icon: const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
