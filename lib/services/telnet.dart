import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Small telnet client with option negotiation and auto-login.
class TelnetClient {
  final String host;
  final int port;
  final String username;
  final String password;

  Socket? _socket;
  final _out = StreamController<String>.broadcast();
  final _state = StreamController<bool>.broadcast();
  String _tail = '';
  bool _sentUser = false;
  int _sentPass = 0;

  TelnetClient({
    required this.host,
    this.port = 23,
    required this.username,
    required this.password,
  });

  Stream<String> get output => _out.stream;
  Stream<bool> get connectedChanges => _state.stream;
  bool get isConnected => _socket != null;

  Future<void> connect() async {
    _sentUser = false;
    _sentPass = 0;
    _tail = '';
    final s = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
    _socket = s;
    _state.add(true);
    s.listen(_onData, onDone: _closed, onError: (_) => _closed(), cancelOnError: true);
  }

  void _closed() {
    if (_socket == null) return;
    _socket = null;
    if (_disposed) return;
    _out.add('\n[connection closed]\n');
    _state.add(false);
  }

  bool _disposed = false;

  Future<void> disconnect() async {
    final s = _socket;
    _socket = null;
    if (!_disposed) _state.add(false);
    s?.destroy();
  }

  void send(String line) {
    final s = _socket;
    if (s == null) return;
    s.add(latin1.encode('$line\r\n'));
  }

  void _onData(List<int> data) {
    final text = <int>[];
    final reply = <int>[];
    var i = 0;
    while (i < data.length) {
      final b = data[i];
      if (b == 255 && i + 1 < data.length) {
        final cmd = data[i + 1];
        if (cmd == 255) {
          text.add(255);
          i += 2;
          continue;
        }
        if ((cmd == 251 || cmd == 252 || cmd == 253 || cmd == 254) && i + 2 < data.length) {
          final opt = data[i + 2];
          if (cmd == 253) reply.addAll([255, 252, opt]); // DO -> WONT
          if (cmd == 251) {
            // WILL: accept echo + suppress-go-ahead, refuse the rest
            reply.addAll([255, (opt == 1 || opt == 3) ? 253 : 254, opt]);
          }
          i += 3;
          continue;
        }
        if (cmd == 250) {
          // subnegotiation: skip to IAC SE
          var j = i + 2;
          while (j + 1 < data.length && !(data[j] == 255 && data[j + 1] == 240)) {
            j++;
          }
          i = j + 2;
          continue;
        }
        i += 2;
        continue;
      }
      if (b != 0) text.add(b);
      i++;
    }
    if (reply.isNotEmpty) _socket?.add(reply);
    if (text.isEmpty) return;
    final str = latin1.decode(text).replaceAll('\r\n', '\n').replaceAll('\r', '');
    if (_disposed) return;
    _out.add(str);
    _autoLogin(str);
  }

  void _autoLogin(String chunk) {
    _tail = (_tail + chunk);
    if (_tail.length > 200) _tail = _tail.substring(_tail.length - 200);
    final t = _tail.toLowerCase().trimRight();
    if (!_sentUser && (t.endsWith('login:') || t.endsWith('username:') || t.endsWith('user name:'))) {
      _sentUser = true;
      _tail = '';
      send(username);
    } else if (_sentPass < 2 && t.endsWith('password:')) {
      _sentPass++;
      _tail = '';
      send(password);
    }
  }

  void dispose() {
    _disposed = true;
    disconnect();
    _out.close();
    _state.close();
  }
}
