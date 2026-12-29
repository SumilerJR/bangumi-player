import 'package:bangumi_player/core/constants/app_constants.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    AppConstants.resetVersionForTesting(compiledVersionOverride: '');
  });
  tearDown(AppConstants.resetVersionForTesting);

  test('编译期版本去除首尾空白后优先使用，跳过平台读取', () async {
    AppConstants.resetVersionForTesting(
      compiledVersionOverride: '  9.8.7-rc.1+42  ',
    );
    var calls = 0;
    await AppConstants.ensureVersionInitialized(
      versionLoader: () async {
        calls++;
        return '1.2.3';
      },
    );

    expect(calls, 0);
    expect(AppConstants.hasResolvedVersion, isTrue);
    expect(AppConstants.appVersion, '9.8.7-rc.1+42');
    expect(AppConstants.bangumiUserAgent, contains('/9.8.7-rc.1+42 '));
  });

  for (final compiled in [
    '   ',
    '非法版本',
    '1.2',
    '1.2.3+',
    '1.2.3-rc.01',
    '99999999999999999999.2.3',
  ]) {
    test('无效的 APP_VERSION「$compiled」回退到平台版本', () async {
      AppConstants.resetVersionForTesting(compiledVersionOverride: compiled);
      expect(AppConstants.hasResolvedVersion, isFalse);
      await AppConstants.ensureVersionInitialized(
        versionLoader: () async => '9.8.7',
      );

      expect(AppConstants.hasResolvedVersion, isTrue);
      expect(AppConstants.appVersion, '9.8.7');
    });
  }

  test('平台版本去除首尾空白后同步到 User-Agent', () async {
    await AppConstants.ensureVersionInitialized(
      versionLoader: () async => '  9.8.7  ',
    );

    expect(AppConstants.hasResolvedVersion, isTrue);
    expect(AppConstants.appVersion, '9.8.7');
    expect(AppConstants.bangumiUserAgent, contains('/9.8.7 '));
  });

  for (final value in ['   ', '无效版本']) {
    test('平台版本「$value」无效时仅请求头使用兜底版本', () async {
      await AppConstants.ensureVersionInitialized(
        versionLoader: () async => value,
      );

      expect(AppConstants.hasResolvedVersion, isFalse);
      expect(AppConstants.bangumiUserAgent, contains('/0.0.0 '));
    });
  }

  test('读取异常时版本未知，重试时可以识别真实的 0.0.0', () async {
    await AppConstants.ensureVersionInitialized(
      versionLoader: () async => throw StateError('平台包元数据读取失败'),
    );

    expect(AppConstants.hasResolvedVersion, isFalse);
    expect(AppConstants.appVersion, '0.0.0');
    expect(AppConstants.bangumiUserAgent, contains('/0.0.0 '));

    await AppConstants.ensureVersionInitialized(
      versionLoader: () async => '0.0.0',
    );
    expect(AppConstants.hasResolvedVersion, isTrue);
    expect(AppConstants.appVersion, '0.0.0');
  });
}
