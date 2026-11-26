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
      ))
      ..loadRequest(
        Uri.parse('http://${s.host}${widget.path}'),
        headers: {
          'Authorization': 'Basic ${base64Encode(utf8.encode('${s.username}:${s.password}'))}',
        },
      );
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
