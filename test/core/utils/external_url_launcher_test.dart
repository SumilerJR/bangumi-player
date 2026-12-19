import 'dart:io';

import 'package:bangumi_player/core/utils/external_url_launcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('在 macOS 与 Windows 上正确唤起系统浏览器打开 Bangumi 令牌页，并拒绝非 HTTP(S) 链接', () async {
    final calls = <({String exe, List<String> args})>[];
    Future<ProcessResult> fakeRunner(String exe, List<String> args) async {
      calls.add((exe: exe, args: args));
      return ProcessResult(1, 0, '', '');
    }

    final macOk = await ExternalUrlLauncher.openUrl(
      ExternalUrlLauncher.bangumiAccessTokenUrl,
      platformOverride: 'macos',
      processRunner: fakeRunner,
    );
    expect(macOk, isTrue);
    expect(calls.last.exe, '/usr/bin/open');
    expect(calls.last.args, ['https://next.bgm.tv/demo/access-token']);

    final winOk = await ExternalUrlLauncher.openUrl(
      ExternalUrlLauncher.bangumiHomeUrl,
      platformOverride: 'windows',
      processRunner: fakeRunner,
    );
    expect(winOk, isTrue);
    expect(calls.last.exe, 'rundll32');
    expect(
      calls.last.args,
      ['url.dll,FileProtocolHandler', 'https://bgm.tv'],
    );

    final rejected = await ExternalUrlLauncher.openUrl(
      'file:///etc/passwd',
      platformOverride: 'macos',
      processRunner: fakeRunner,
    );
    expect(rejected, isFalse);
    expect(calls.length, 2);
  });
}
