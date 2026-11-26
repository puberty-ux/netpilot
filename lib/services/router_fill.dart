import 'dart:convert';

import '../models.dart';

/// Plain-language priority levels mapped to the router's QoS queues.
enum Priority { top, high, normal, low }

extension PriorityText on Priority {
  String get title => switch (this) {
        Priority.top => 'Top priority',
        Priority.high => 'High',
        Priority.normal => 'Normal',
        Priority.low => 'Low',
      };

  String get explain => switch (this) {
        Priority.top => 'Games and video calls stay smooth, even when others are downloading.',
        Priority.high => 'Goes before most other devices when the internet is busy.',
        Priority.normal => 'Same as everyone else. This is how the router works by default.',
        Priority.low => 'Waits for everyone else. Good for a device that hogs the internet.',
      };

  /// Regex for the router's "Queue #" option (Low / Medium / High / Highest).
  String get queue => switch (this) {
        Priority.top => r'^highest$',
        Priority.high => r'^high$',
        Priority.normal => r'^medium$',
        Priority.low => r'^low$',
      };
}

/// One automatic fill of a router settings page.
class FillJob {
  final String title; // shown in the app bar
  final String path; // router page to open
  final List<String> summary; // plain-language lines shown to the user
  final Map<String, dynamic> spec; // instructions for the in-page filler
  final Future<void> Function()? onSaved;

  FillJob({
    required this.title,
    required this.path,
    required this.summary,
    required this.spec,
    this.onSaved,
  });

  String get script => fillerJs.replaceFirst('__SPEC__', jsonEncode(spec));

  // ------------------------------------------------------------- QoS
  static FillJob priority({
    required NetDevice device,
    required Priority level,
    required int ruleIndex,
    required String path,
    Future<void> Function()? onSaved,
  }) {
    final ops = <Map<String, dynamic>>[
      {'name': 'Turn QoS on', 'kind': 'radio', 'label': r'^qos$', 'value': r'^activated$'},
      {'name': 'Use rule #$ruleIndex', 'kind': 'select', 'label': r'^rule index', 'value': '^$ruleIndex\$', 'reload': true},
    ];
    if (level == Priority.normal) {
      ops.add({'name': 'Switch this rule off', 'kind': 'radio', 'label': r'^active$', 'value': r'^deactivated$'});
    } else {
      ops.addAll([
        {'name': 'Switch this rule on', 'kind': 'radio', 'label': r'^active$', 'value': r'^activated$'},
        {'name': 'Device address ${device.ip}', 'kind': 'text', 'section': 'source', 'label': r'^ip( address)?$', 'value': device.ip},
        {'name': 'Only this one device', 'kind': 'text', 'section': 'source', 'label': r'^(sub(net)? )?mask$', 'value': '255.255.255.255'},
        {'name': 'Priority: ${level.title}', 'kind': 'select', 'section': 'action', 'label': r'^queue', 'value': level.queue},
      ]);
    }
    return FillJob(
      title: 'Priority for ${device.displayName}',
      path: path,
      summary: [
        level == Priority.normal
            ? '${device.displayName} goes back to normal priority.'
            : '${device.displayName} gets "${level.title}" priority.',
        'Uses rule #$ruleIndex on the router.',
      ],
      spec: {
        'sections': [
          {'name': 'destination', 're': r'^destination'},
          {'name': 'source', 're': r'^source'},
          {'name': 'action', 're': r'^action$'},
        ],
        'ops': ops,
      },
      onSaved: onSaved,
    );
  }

  // ------------------------------------------------------------- MAC filter
  static FillJob block({
    required NetDevice device,
    required bool block,
    required String path,
    Future<void> Function()? onSaved,
  }) {
    return FillJob(
      title: block ? 'Block ${device.displayName}' : 'Unblock ${device.displayName}',
      path: path,
      summary: [
        block
            ? '${device.displayName} will not be able to join your Wi-Fi.'
            : '${device.displayName} will be allowed on your Wi-Fi again.',
        'Uses the router\'s Wi-Fi MAC filter with ${device.mac}.',
      ],
      spec: {
        'sections': [
          {'name': 'macfilter', 're': r'mac address filter', 'text': true},
        ],
        'ops': [
          if (block) {'name': 'Turn the Wi-Fi filter on', 'kind': 'radio', 'section': 'macfilter', 'label': r'^active$', 'value': r'^activated$'},
          {'name': block ? 'Add ${device.mac} to the block list' : 'Remove ${device.mac} from the block list', 'kind': block ? 'macAdd' : 'macRemove', 'section': 'macfilter', 'mac': device.mac},
        ],
      },
      onSaved: onSaved,
    );
  }

  // ------------------------------------------------------------- Wi-Fi password
  static FillJob wifiPassword({required String password, required String path}) {
    return FillJob(
      title: 'New Wi-Fi password',
      path: path,
      summary: [
        'Your Wi-Fi password becomes "$password".',
        'Every phone and laptop must reconnect with the new password, including this one.',
      ],
      spec: {
        'sections': <Map<String, dynamic>>[],
        'ops': [
          {'name': 'New Wi-Fi password', 'kind': 'text', 'label': r'^(pre-?shared key|wpa.?psk|passphrase)', 'value': password},
        ],
      },
    );
  }
}

/// Runs inside the router page. Finds form rows by their visible labels,
/// fills them, marks the Save button and returns a JSON report.
const fillerJs = r'''
(function(spec){
  var out = {filled: [], missing: [], reload: false, save: false, error: null};
  function collect(w, a){ try { a.push(w.document); for (var i = 0; i < w.frames.length; i++) collect(w.frames[i], a); } catch (e) {} return a; }
  var docs = collect(window, []);
  function norm(t){ return (t || '').replace(/ /g, ' ').replace(/\s+/g, ' ').trim().toLowerCase(); }
  function fire(el, type){ try { var e = el.ownerDocument.createEvent('HTMLEvents'); e.initEvent(type, true, true); el.dispatchEvent(e); } catch (x) {} }
  var rows = [];
  docs.forEach(function(d){ var trs = d.getElementsByTagName('tr'); for (var i = 0; i < trs.length; i++) { if (trs[i].getElementsByTagName('tr').length === 0) rows.push(trs[i]); } });
  function controls(tr){ return tr.querySelectorAll('input,select,textarea'); }
  function labelOf(tr){
    var cells = tr.children;
    for (var i = 0; i < cells.length; i++) {
      if (cells[i].querySelector('input,select,textarea')) break;
      var t = norm(cells[i].textContent).replace(/[:：]+$/, '').trim();
      if (t && t !== ':') return t;
    }
    return '';
  }
  var sec = '';
  var info = rows.map(function(tr){
    var m = {tr: tr, lab: labelOf(tr), txt: norm(tr.textContent), has: controls(tr).length > 0};
    (spec.sections || []).forEach(function(s){
      var re = new RegExp(s.re, 'i');
      if (s.text ? re.test(m.txt) : re.test(m.lab)) sec = s.name;
    });
    m.sec = sec;
    return m;
  });
  function findRows(op){
    var re = new RegExp(op.label, 'i'), res = [];
    info.forEach(function(m){
      if (!m.has) return;
      if (op.section && m.sec !== op.section) return;
      var lab = m.lab.replace(/^(destination|source)\s*/, '');
      if (re.test(lab)) res.push(m.tr);
    });
    return res;
  }
  function textAfter(input){
    var n = input.nextSibling, t = '';
    while (n && t.length < 40) {
      if (n.nodeType === 1 && /^(INPUT|SELECT)$/.test(n.tagName)) break;
      t += n.textContent || '';
      n = n.nextSibling;
    }
    if (!norm(t) && input.id) { var l = input.ownerDocument.querySelector('label[for="' + input.id + '"]'); if (l) t = l.textContent; }
    return norm(t);
  }
  function textInputs(tr){ return Array.prototype.filter.call(tr.querySelectorAll('input'), function(i){ return /^(text|password|)$/i.test(i.type || ''); }); }

  for (var k = 0; k < spec.ops.length; k++) {
    var op = spec.ops[k];
    try {
      if (op.kind === 'radio') {
        var done = false, rs = findRows(op);
        for (var r = 0; r < rs.length && !done; r++) {
          var radios = rs[r].querySelectorAll('input[type=radio]');
          for (var j = 0; j < radios.length; j++) {
            if (new RegExp(op.value, 'i').test(textAfter(radios[j]))) { if (!radios[j].checked) radios[j].click(); done = true; break; }
          }
        }
        (done ? out.filled : out.missing).push(op.name);
      } else if (op.kind === 'select') {
        var sel = null, rs2 = findRows(op);
        for (var r2 = 0; r2 < rs2.length && !sel; r2++) sel = rs2[r2].querySelector('select');
        if (!sel) { out.missing.push(op.name); continue; }
        var idx = -1, vre = new RegExp(op.value, 'i');
        for (var o = 0; o < sel.options.length; o++) { if (vre.test(norm(sel.options[o].text)) || vre.test(norm(sel.options[o].value))) { idx = o; break; } }
        if (idx < 0) { out.missing.push(op.name); continue; }
        if (sel.selectedIndex !== idx) {
          sel.selectedIndex = idx; fire(sel, 'change');
          if (op.reload) { out.reload = true; return JSON.stringify(out); }
        }
        out.filled.push(op.name);
      } else if (op.kind === 'text') {
        var inp = null, rs3 = findRows(op);
        for (var r3 = 0; r3 < rs3.length && !inp; r3++) inp = textInputs(rs3[r3])[0] || null;
        if (!inp) { out.missing.push(op.name); continue; }
        if (inp.disabled) inp.disabled = false;
        inp.value = op.value; fire(inp, 'input'); fire(inp, 'change'); fire(inp, 'blur');
        out.filled.push(op.name);
      } else if (op.kind === 'macAdd' || op.kind === 'macRemove') {
        var macs = [];
        findRows({label: '^mac( address)?\\s*#?\\s*\\d+', section: op.section}).forEach(function(tr){ macs = macs.concat(textInputs(tr)); });
        if (!macs.length) { out.missing.push(op.name); continue; }
        var want = op.mac.toLowerCase().replace(/[^0-9a-f]/g, '');
        function same(i){ return i.value.toLowerCase().replace(/[^0-9a-f]/g, '') === want; }
        var hit = macs.filter(same);
        if (op.kind === 'macRemove') {
          hit.forEach(function(i){ i.value = ''; fire(i, 'change'); });
          out.filled.push(op.name);
          continue;
        }
        var act = null, ar = findRows({label: '^action', section: op.section});
        for (var a = 0; a < ar.length && !act; a++) act = ar[a].querySelector('select');
        var used = macs.filter(function(i){ return norm(i.value) && !/^0{2}([:-]?0{2}){5}$/.test(norm(i.value)); });
        if (act && /allow/i.test(act.options[act.selectedIndex].text) && used.length && !hit.length) { out.error = 'allowlist'; return JSON.stringify(out); }
        if (act) { for (var q = 0; q < act.options.length; q++) { if (/deny/i.test(act.options[q].text)) { if (act.selectedIndex !== q) { act.selectedIndex = q; fire(act, 'change'); } break; } } }
        if (!hit.length) {
          var free = macs.filter(function(i){ return used.indexOf(i) < 0; })[0];
          if (!free) { out.error = 'full'; return JSON.stringify(out); }
          if (free.disabled) free.disabled = false;
          free.value = op.mac; fire(free, 'change');
        }
        out.filled.push(op.name);
      }
    } catch (e) { out.missing.push(op.name); }
  }

  var btn = null;
  docs.forEach(function(d){
    if (btn) return;
    var bs = d.querySelectorAll('input[type=button],input[type=submit],button');
    for (var i = 0; i < bs.length; i++) { var t = norm(bs[i].value || bs[i].textContent); if (/^save$|^apply$|^save\/apply$/.test(t)) { btn = bs[i]; break; } }
  });
  if (btn) {
    btn.style.outline = '4px solid #2DD4BF'; btn.style.outlineOffset = '3px';
    try { btn.scrollIntoView({block: 'center'}); } catch (e) {}
    window.__npSave = function(){ btn.click(); return 'ok'; };
    out.save = true;
  }
  return JSON.stringify(out);
})(__SPEC__)
''';
