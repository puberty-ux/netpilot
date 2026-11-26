import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../main.dart';
import '../theme.dart';

void openRouterPage(BuildContext context, String title, String path, {String? hint}) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => RouterPage(title: title, path: path, hint: hint),
  ));
}

/// The router's own web interface inside the app, already logged in.
class RouterPage extends StatefulWidget {
  final String title;
  final String path;
  final String? hint;
  const RouterPage({super.key, required this.title, required this.path, this.hint});

  @override
  State<RouterPage> createState() => _RouterPageState();
}

class _RouterPageState extends State<RouterPage> {
  late final WebViewController _c;
  int _progress = 0;
  bool _showHint = true;
  bool _fellBack = false;
  String? _fallbackNote;

  @override
  void initState() {
    super.initState();
    final s = app.settings;
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onHttpAuthRequest: (req) {
          req.onProceed(WebViewCredential(user: s.username, password: s.password));
        },
        onPageFinished: (_) => _checkForbidden(),
      ));
    _load(widget.path);
  }

  Map<String, String> get _headers {
    final s = app.settings;
    return {
      'Authorization': 'Basic ${base64Encode(utf8.encode('${s.username}:${s.password}'))}',
      // The router only serves inner pages when they look like they came from its own menu.
      'Referer': 'http://${s.host}/',
    };
  }

  void _load(String path) {
    _c.loadRequest(Uri.parse('http://${app.settings.host}$path'), headers: _headers);
  }

  /// If the firmware still refuses the page, open the router's main menu instead.
  Future<void> _checkForbidden() async {
    if (_fellBack || widget.path == '/') return;
    try {
      final r = await _c.runJavaScriptReturningResult(
          "(document.title + ' ' + (document.body ? document.body.innerText.substring(0, 300) : ''))");
      final text = r.toString().toLowerCase();
      if (text.contains('403 forbidden') || text.contains('404 not found') || text.contains('error message: 403')) {
        _fellBack = true;
        if (!mounted) return;
        setState(() => _fallbackNote =
            'This page can\'t be opened directly on your firmware, so the router menu is shown. Find "${widget.title}" in its menu (QoS is under Advanced Setup).');
        _load('/');
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18), onPressed: () => _c.goBack()),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: () => _c.reload()),
        ],
        bottom: _progress < 100
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _progress / 100, minHeight: 3, color: NP.accent),
              )
            : null,
      ),
      body: Column(children: [
        if (_fallbackNote != null)
          Material(
            color: NP.accent2.withValues(alpha: 0.18),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(children: [
                const Icon(Icons.info_outline_rounded, color: NP.accent2, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(_fallbackNote!, style: const TextStyle(fontSize: 13, height: 1.35))),
              ]),
            ),
          ),
        if (widget.hint != null && _showHint)
          Material(
            color: NP.surface2,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
              child: Row(children: [
                const Icon(Icons.lightbulb_outline_rounded, color: NP.warn, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(widget.hint!, style: const TextStyle(fontSize: 13, height: 1.35))),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _showHint = false),
                ),
              ]),
            ),
          ),
        Expanded(child: WebViewWidget(controller: _c)),
      ]),
    );
  }
}
