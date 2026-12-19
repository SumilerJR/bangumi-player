import 'package:bangumi_player/core/network/system_proxy_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('解析 macOS scutil --proxy 输出并正确路由外站与免代理域名', () {
    const sampleScutil = '''
<dictionary> {
  ExceptionsList : <array> {
    0 : *.jd.com
    1 : *.qq.com
    2 : localhost
    3 : 127.*
    4 : [::1]
    5 : *.local
    6 : 192.168.*
  }
  HTTPEnable : 1
  HTTPPort : 7890
  HTTPProxy : 127.0.0.1
  HTTPSEnable : 1
  HTTPSPort : 7890
  HTTPSProxy : 127.0.0.1
}
''';

    final snap = SystemProxySnapshot.parseMacOsScutilOutput(sampleScutil);
    expect(snap.hasProxy, isTrue);
    expect(snap.httpProxy, equals('127.0.0.1:7890'));
    expect(snap.httpsProxy, equals('127.0.0.1:7890'));

    expect(
      snap.resolvePacForUri(
        Uri.parse('https://bangumi-danmu-api.vercel.app/tok/api/v2/match'),
      ),
      equals('PROXY 127.0.0.1:7890; DIRECT'),
    );
    expect(
      snap.resolvePacForUri(Uri.parse('https://api.bgm.tv/v0/me')),
      equals('PROXY 127.0.0.1:7890; DIRECT'),
    );
    expect(
      snap.resolvePacForUri(Uri.parse('http://127.0.0.1:9321/api/v2/match')),
      equals('DIRECT'),
    );
    expect(
      snap.resolvePacForUri(Uri.parse('http://192.168.1.10:9321')),
      equals('DIRECT'),
    );
    expect(
      snap.resolvePacForUri(Uri.parse('https://v.qq.com/x/cover/123.html')),
      equals('DIRECT'),
    );
  });

  test('解析 Windows 注册表代理配置', () {
    const regOutput = r'''
HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings
    ProxyEnable    REG_DWORD    0x1
    ProxyServer    REG_SZ    127.0.0.1:7897
    ProxyOverride    REG_SZ    localhost;127.*;<local>
''';

    final snap = SystemProxySnapshot.parseWindowsRegistryOutput(regOutput);
    expect(snap.hasProxy, isTrue);
    expect(
      snap.resolvePacForUri(Uri.parse('https://lain.bgm.tv/pic/cover/c/1.jpg')),
      equals('PROXY 127.0.0.1:7897; DIRECT'),
    );
    expect(
      snap.resolvePacForUri(Uri.parse('http://localhost:8080')),
      equals('DIRECT'),
    );
  });
}
