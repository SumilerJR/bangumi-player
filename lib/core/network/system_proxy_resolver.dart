import 'dart:async';
import 'dart:io';

/// 解析桌面系统级 HTTP/HTTPS 代理配置（macOS `scutil --proxy`、Windows 注册表及环境变量），
/// 解决 Flutter/Dart `HttpClient` 默认直连、不继承桌面系统代理导致访问 Bangumi 与 Vercel 超时的问题。
class SystemProxySnapshot {
  const SystemProxySnapshot({
    this.httpProxy,
    this.httpsProxy,
    this.bypassPatterns = const [],
  });

  static const empty = SystemProxySnapshot();

  /// 形如 `127.0.0.1:7890`
  final String? httpProxy;

  /// 形如 `127.0.0.1:7890`
  final String? httpsProxy;

  /// 免代理域名/网段通配规则，如 `localhost`、`127.*`、`192.168.*`、`*.qq.com`
  final List<String> bypassPatterns;

  bool get hasProxy =>
      (httpProxy != null && httpProxy!.isNotEmpty) ||
      (httpsProxy != null && httpsProxy!.isNotEmpty);

  String resolvePacForUri(Uri uri) {
    if (!hasProxy) return 'DIRECT';
    final host = uri.host.trim().toLowerCase();
    if (host.isEmpty || shouldBypass(host)) {
      return 'DIRECT';
    }

    final scheme = uri.scheme.toLowerCase();
    final target = scheme == 'https'
        ? (httpsProxy ?? httpProxy)
        : (httpProxy ?? httpsProxy);
    if (target == null || target.isEmpty) {
      return 'DIRECT';
    }
    // 末尾附加 DIRECT 兜底：若用户关闭了本地代理软件但系统开关未及时复位，仍可回退直连。
    return 'PROXY $target; DIRECT';
  }

  bool shouldBypass(String rawHost) {
    final host = rawHost.replaceAll('[', '').replaceAll(']', '').toLowerCase();
    if (host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host.endsWith('.local')) {
      return true;
    }
    // 默认排除局域网私有 IPv4 网段，避免影响本地 NAS 或本机调试服务。
    if (host.startsWith('127.') ||
        host.startsWith('10.') ||
        host.startsWith('192.168.')) {
      return true;
    }
    final parts172 = host.split('.');
    if (parts172.length == 4 && parts172[0] == '172') {
      final second = int.tryParse(parts172[1]);
      if (second != null && second >= 16 && second <= 31) {
        return true;
      }
    }

    for (final rawPattern in bypassPatterns) {
      final pattern = rawPattern
          .trim()
          .toLowerCase()
          .replaceAll('[', '')
          .replaceAll(']', '');
      if (pattern.isEmpty || pattern == '<local>') continue;
      if (host == pattern) return true;
      if (pattern.startsWith('*.')) {
        final suffix = pattern.substring(1); // `.example.com`
        final root = pattern.substring(2); // `example.com`
        if (host == root || host.endsWith(suffix)) return true;
      } else if (pattern.endsWith('.*')) {
        final prefix = pattern.substring(0, pattern.length - 1); // `192.168.`
        if (host.startsWith(prefix)) return true;
      } else if (pattern.startsWith('.')) {
        if (host == pattern.substring(1) || host.endsWith(pattern)) return true;
      }
    }
    return false;
  }

  /// 解析 macOS `/usr/sbin/scutil --proxy` 标准输出。
  static SystemProxySnapshot parseMacOsScutilOutput(String output) {
    var httpEnable = false;
    String? httpHost;
    String? httpPort;

    var httpsEnable = false;
    String? httpsHost;
    String? httpsPort;

    final exceptions = <String>[];
    var inExceptionsArray = false;

    final arrayItemRegex = RegExp(r'^\s*\d+\s*:\s*(.+?)\s*$');
    final kvRegex = RegExp(r'^\s*([A-Za-z0-9_]+)\s*:\s*(.+?)\s*$');

    for (final line in output.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      if (inExceptionsArray) {
        if (trimmed == '}') {
          inExceptionsArray = false;
          continue;
        }
        final itemMatch = arrayItemRegex.firstMatch(line);
        if (itemMatch != null) {
          exceptions.add(itemMatch.group(1)!);
        }
        continue;
      }

      if (trimmed.startsWith('ExceptionsList') && trimmed.contains('<array>')) {
        inExceptionsArray = true;
        continue;
      }

      final kv = kvRegex.firstMatch(line);
      if (kv == null) continue;
      final key = kv.group(1)!;
      final val = kv.group(2)!;

      switch (key) {
        case 'HTTPEnable':
          httpEnable = val == '1';
        case 'HTTPProxy':
          httpHost = val;
        case 'HTTPPort':
          httpPort = val;
        case 'HTTPSEnable':
          httpsEnable = val == '1';
        case 'HTTPSProxy':
          httpsHost = val;
        case 'HTTPSPort':
          httpsPort = val;
      }
    }

    final http = (httpEnable &&
            httpHost != null &&
            httpHost.isNotEmpty &&
            httpPort != null &&
            httpPort.isNotEmpty)
        ? '$httpHost:$httpPort'
        : null;
    final https = (httpsEnable &&
            httpsHost != null &&
            httpsHost.isNotEmpty &&
            httpsPort != null &&
            httpsPort.isNotEmpty)
        ? '$httpsHost:$httpsPort'
        : null;

    return SystemProxySnapshot(
      httpProxy: http,
      httpsProxy: https,
      bypassPatterns: exceptions,
    );
  }

  /// 解析 Windows `reg query "...\Internet Settings"` 输出。
  static SystemProxySnapshot parseWindowsRegistryOutput(String output) {
    var enabled = false;
    String? proxyServer;
    String? proxyOverride;

    for (final rawLine in output.split('\n')) {
      final line = rawLine.trim();
      if (line.startsWith('ProxyEnable')) {
        enabled = line.endsWith('0x1') || line.endsWith('1');
      } else if (line.startsWith('ProxyServer')) {
        final parts = line.split(RegExp(r'\s+REG_SZ\s+'));
        if (parts.length >= 2) proxyServer = parts[1].trim();
      } else if (line.startsWith('ProxyOverride')) {
        final parts = line.split(RegExp(r'\s+REG_SZ\s+'));
        if (parts.length >= 2) proxyOverride = parts[1].trim();
      }
    }

    if (!enabled || proxyServer == null || proxyServer.isEmpty) {
      return SystemProxySnapshot.empty;
    }

    String? http;
    String? https;
    if (proxyServer.contains('=')) {
      for (final seg in proxyServer.split(';')) {
        final kv = seg.split('=');
        if (kv.length != 2) continue;
        final k = kv[0].trim().toLowerCase();
        final v = _extractHostPort(kv[1].trim());
        if (k == 'http') http = v;
        if (k == 'https') https = v;
      }
    } else {
      final single = _extractHostPort(proxyServer);
      http = single;
      https = single;
    }

    final bypass = (proxyOverride ?? '')
        .split(';')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return SystemProxySnapshot(
      httpProxy: http,
      httpsProxy: https,
      bypassPatterns: bypass,
    );
  }

  static SystemProxySnapshot parseEnvironment(Map<String, String> env) {
    final http = _extractHostPort(env['HTTP_PROXY'] ?? env['http_proxy']);
    final https = _extractHostPort(env['HTTPS_PROXY'] ?? env['https_proxy']);
    final rawNoProxy = env['NO_PROXY'] ?? env['no_proxy'] ?? '';
    final bypass = rawNoProxy
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return SystemProxySnapshot(
      httpProxy: http,
      httpsProxy: https,
      bypassPatterns: bypass,
    );
  }

  static String? _extractHostPort(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.contains('://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null && uri.host.isNotEmpty && uri.hasPort) {
        return '${uri.host}:${uri.port}';
      }
      return null;
    }
    if (trimmed.contains(':')) {
      return trimmed.split('/').first;
    }
    return null;
  }
}

class SystemProxyResolver {
  SystemProxyResolver._();

  static final SystemProxyResolver instance = SystemProxyResolver._();

  SystemProxySnapshot _snapshot = SystemProxySnapshot.empty;
  DateTime _lastRefreshed = DateTime.fromMillisecondsSinceEpoch(0);
  bool _refreshing = false;

  SystemProxySnapshot get current => _snapshot;

  static Future<void> installGlobalOverrides() async {
    await instance.refresh();
    HttpOverrides.global = _SystemProxyHttpOverrides(instance);
  }

  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      SystemProxySnapshot detected = SystemProxySnapshot.empty;
      if (Platform.isMacOS) {
        final res = await Process.run('/usr/sbin/scutil', const ['--proxy'])
            .timeout(const Duration(seconds: 2));
        if (res.exitCode == 0 && res.stdout is String) {
          detected = SystemProxySnapshot.parseMacOsScutilOutput(
            res.stdout as String,
          );
        }
      } else if (Platform.isWindows) {
        final res = await Process.run('reg', const [
          'query',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        ]).timeout(const Duration(seconds: 2));
        if (res.exitCode == 0 && res.stdout is String) {
          detected = SystemProxySnapshot.parseWindowsRegistryOutput(
            res.stdout as String,
          );
        }
      }

      if (!detected.hasProxy) {
        detected = SystemProxySnapshot.parseEnvironment(Platform.environment);
      }
      _snapshot = detected;
      _lastRefreshed = DateTime.now();
    } catch (_) {
      // 探测失败时回退环境变量或直连，不阻塞应用运行。
      _snapshot = SystemProxySnapshot.parseEnvironment(Platform.environment);
      _lastRefreshed = DateTime.now();
    } finally {
      _refreshing = false;
    }
  }

  String resolvePacForUri(Uri uri) {
    // 后台每 20 秒低开销热刷新一次，支持用户中途开关代理软件无需重启播放器。
    if (!_refreshing &&
        DateTime.now().difference(_lastRefreshed) >
            const Duration(seconds: 20)) {
      unawaited(refresh());
    }
    return _snapshot.resolvePacForUri(uri);
  }
}

class _SystemProxyHttpOverrides extends HttpOverrides {
  _SystemProxyHttpOverrides(this._resolver);

  final SystemProxyResolver _resolver;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = _resolver.resolvePacForUri;
    return client;
  }
}
