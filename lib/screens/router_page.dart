import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../main.dart';
import '../services/router_fill.dart';
import '../theme.dart';

void openRouterPage(BuildContext context, String title, String path, {String? hint}) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => RouterPage(title: title, path: path, hint: hint),
  ));
}

/// Opens a router page, fills it in automatically and lets the user save it.
/// Returns true when the user saved.
Future<bool> runFillJob(BuildContext context, FillJob job) async {
  final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => RouterPage(title: job.title, path: job.path, job: job),
  ));
  return saved == true;
}

enum _JobState { opening, filling, ready, saving, saved, failed }

/// The router's own web interface inside the app, already logged in.
class RouterPage extends StatefulWidget {
  final String title;
  final String path;
  final String? hint;
  final FillJob? job;
  const RouterPage({super.key, required this.title, required this.path, this.hint, this.job});

  @override
  State<RouterPage> createState() => _RouterPageState();
}

class _RouterPageState extends State<RouterPage> {
  late final WebViewController _c;
  int _progress = 0;
  bool _showHint = true;
  bool _navigated = false;
  bool _fellBack = false;
  String? _fallbackNote;

  // auto-fill state
  _JobState _state = _JobState.opening;
  int _fillRuns = 0;
  List<String> _filled = [];
  List<String> _missing = [];
  String? _problem;
  bool _canSave = false;
  bool _showPage = false;

  bool get _hasJob => widget.job != null;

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
        onPageFinished: (_) => _onPageFinished(),
      ));
    // Open the router's home first, then move to the page from inside it, so the
    // router sees a normal visit from its own menu (it refuses direct links).
    _load('/');
  }

  Map<String, String> get _headers {
    final s = app.settings;
    return {
      'Authorization': 'Basic ${base64Encode(utf8.encode('${s.username}:${s.password}'))}',
      'Referer': 'http://${s.host}/',
    };
  }

  void _load(String path) {
    _c.loadRequest(Uri.parse('http://${app.settings.host}$path'), headers: _headers);
  }

  Future<String> _pageText() async {
    try {
      final r = await _c.runJavaScriptReturningResult(
          "(document.title + ' ' + (document.body ? document.body.innerText.substring(0, 300) : ''))");
      return r.toString().toLowerCase();
    } catch (_) {
      return '';
    }
  }

  Future<void> _onPageFinished() async {
    if (!mounted) return;
    final target = widget.path;
    if (target != '/' && !_navigated) {
      _navigated = true;
      await Future.delayed(const Duration(milliseconds: 600));
      await _c.runJavaScript("window.location.href = '${target.replaceAll("'", "")}';");
      return;
    }
    if (target != '/' && !_fellBack) {
      final text = await _pageText();
      if (text.contains('403 forbidden') || text.contains('404 not found') || text.contains('error message: 403')) {
        _fellBack = true;
        if (!mounted) return;
        setState(() {
          _fallbackNote =
              'Your router wouldn\'t open this page directly, so its main menu is shown. QoS is under Advanced Setup, Wi-Fi under Interface Setup → Wireless.';
          if (_hasJob) {
            _state = _JobState.failed;
            _problem = 'The router refused to open its settings page, so nothing was changed. You can still do it by hand from the menu below.';
            _showPage = true;
          }
        });
        _load('/');
        return;
      }
    }
    if (!_hasJob) return;
    if (_state == _JobState.saving) {
      await _finishSave();
      return;
    }
    if (_state == _JobState.saved || _state == _JobState.failed) return;
    await _fill();
  }

  Future<void> _fill() async {
    final job = widget.job!;
    if (_fillRuns >= 5) {
      setState(() {
        _state = _JobState.failed;
        _problem = 'The router page kept reloading, so NetPilot stopped. Check the page and save it by hand.';
        _showPage = true;
      });
      return;
    }
    _fillRuns++;
    setState(() => _state = _JobState.filling);
    await Future.delayed(const Duration(milliseconds: 500));
    Map<String, dynamic> report;
    try {
      final raw = await _c.runJavaScriptReturningResult(job.script);
      var v = raw is String ? raw : raw.toString();
      dynamic decoded = jsonDecode(v);
      if (decoded is String) decoded = jsonDecode(decoded);
      report = Map<String, dynamic>.from(decoded as Map);
    } catch (e) {
      setState(() {
        _state = _JobState.failed;
        _problem = 'NetPilot couldn\'t read this router page. You can change it by hand below.';
        _showPage = true;
      });
      return;
    }
    if (report['reload'] == true) return; // page reloads; we fill again on the next load
    if (!mounted) return;
    setState(() {
      _filled = List<String>.from(report['filled'] as List);
      _missing = List<String>.from(report['missing'] as List);
      _canSave = report['save'] == true;
      final err = report['error'];
      if (err == 'allowlist') {
        _state = _JobState.failed;
        _problem =
            'Your Wi-Fi filter is set to "Allow only these devices". Adding a block here could lock everyone else out, so NetPilot didn\'t change it.';
        _showPage = true;
      } else if (err == 'full') {
        _state = _JobState.failed;
        _problem = 'The router\'s block list is full. Remove an old entry first.';
        _showPage = true;
      } else if (_filled.isEmpty) {
        _state = _JobState.failed;
        _problem = 'NetPilot couldn\'t find the right boxes on this router page. You can change it by hand below.';
        _showPage = true;
      } else {
        _state = _JobState.ready;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _state = _JobState.saving);
    try {
      await _c.runJavaScript('window.__npSave && window.__npSave();');
    } catch (_) {}
    // Some pages save without reloading.
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted && _state == _JobState.saving) _finishSave();
    });
  }

  Future<void> _finishSave() async {
    if (_state != _JobState.saving) return;
    setState(() => _state = _JobState.saved);
    await widget.job?.onSaved?.call();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_state == _JobState.saved);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          actions: [
            if (!_hasJob || _showPage) ...[
              IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18), onPressed: () => _c.goBack()),
              IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: () => _c.reload()),
            ],
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(value: _progress / 100, minHeight: 3, color: NP.accent),
                )
              : null,
        ),
        body: Column(children: [
          if (_fallbackNote != null && !_hasJob) _banner(_fallbackNote!, Icons.info_outline_rounded, NP.accent2),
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
          Expanded(
            child: Stack(children: [
              Positioned.fill(child: WebViewWidget(controller: _c)),
              if (_hasJob && !_showPage) Positioned.fill(child: _jobPanel()),
            ]),
          ),
          if (_hasJob && _showPage) _bottomBar(),
        ]),
      ),
    );
  }

  Widget _banner(String text, IconData icon, Color color) => Material(
        color: color.withValues(alpha: 0.18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13, height: 1.35))),
          ]),
        ),
      );

  /// Friendly full-screen card shown over the router page while NetPilot works.
  Widget _jobPanel() {
    final job = widget.job!;
    final busy = _state == _JobState.opening || _state == _JobState.filling || _state == _JobState.saving;
    return Container(
      color: NP.bg,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        children: [
          Center(
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: _stateColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(24),
              ),
              child: busy
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: CircularProgressIndicator(strokeWidth: 3, color: _stateColor),
                    )
                  : Icon(_stateIcon, color: _stateColor, size: 40),
            ),
          ),
          const SizedBox(height: 18),
          Text(_stateTitle,
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(_stateSubtitle,
              textAlign: TextAlign.center, style: const TextStyle(color: NP.muted, fontSize: 14, height: 1.4)),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: NP.surface, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('WHAT WILL CHANGE',
                  style: TextStyle(color: NP.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1)),
              const SizedBox(height: 10),
              for (final line in job.summary)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(line, style: const TextStyle(fontSize: 14, height: 1.4)),
                ),
              if (_filled.isNotEmpty || _missing.isNotEmpty) const Divider(height: 20),
              for (final f in _filled) _check(f, true),
              for (final m in _missing) _check(m, false),
            ]),
          ),
          if (_missing.isNotEmpty && _state == _JobState.ready) ...[
            const SizedBox(height: 12),
            const Text(
              'Some boxes weren\'t found on your router page. Tap "Check the page" to see it and fill those in yourself.',
              style: TextStyle(color: NP.warn, fontSize: 13, height: 1.4),
            ),
          ],
          const SizedBox(height: 22),
          if (_state == _JobState.ready) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: _canSave ? _save : () => setState(() => _showPage = true),
              icon: const Icon(Icons.check_rounded),
              label: Text(_canSave ? 'Save on router' : 'Open page to save'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => setState(() => _showPage = true),
              child: const Text('Check the page first'),
            ),
          ],
          if (_state == _JobState.saved)
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Done'),
            ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    return Material(
      color: NP.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(_problem!, style: const TextStyle(fontSize: 13, height: 1.4, color: NP.warn)),
              ),
            Row(children: [
              if (_state == _JobState.ready && _canSave)
                Expanded(
                  child: FilledButton(onPressed: _save, child: const Text('Save on router')),
                ),
              if (_state == _JobState.ready && _canSave) const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(_state == _JobState.saved),
                  child: Text(_state == _JobState.saved ? 'Done' : 'Close'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _check(String text, bool ok) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.help_outline_rounded, size: 18, color: ok ? NP.good : NP.warn),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ]),
      );

  Color get _stateColor => switch (_state) {
        _JobState.saved => NP.good,
        _JobState.failed => NP.warn,
        _ => NP.accent,
      };

  IconData get _stateIcon => switch (_state) {
        _JobState.saved => Icons.check_rounded,
        _JobState.failed => Icons.priority_high_rounded,
        _ => Icons.tune_rounded,
      };

  String get _stateTitle => switch (_state) {
        _JobState.opening => 'Opening your router…',
        _JobState.filling => 'Filling in the settings…',
        _JobState.ready => 'Ready to save',
        _JobState.saving => 'Saving…',
        _JobState.saved => 'Done!',
        _JobState.failed => 'Needs a hand',
      };

  String get _stateSubtitle => switch (_state) {
        _JobState.opening || _JobState.filling => 'NetPilot is doing the router part for you.',
        _JobState.ready => 'Everything is filled in. Tap Save to apply it on the router.',
        _JobState.saving => 'Sending the change to your router.',
        _JobState.saved => 'Your router has the new setting.',
        _JobState.failed => _problem ?? 'Something went wrong.',
      };
}
