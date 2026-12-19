import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

class DandanAuthConfig {
  const DandanAuthConfig({
    this.appId = '',
    this.appSecret = '',
    this.customProxyUrl = '',
    this.skipSignatureWhenUsingProxy = true,
  });

  final String appId;
  final String appSecret;
  final String customProxyUrl;
  final bool skipSignatureWhenUsingProxy;

  bool get hasCustomProxy => customProxyUrl.trim().isNotEmpty;

  /// 是否已配置可用的远程弹幕源（自定义代理/自建 danmu_api，或官方 AppId+AppSecret）。
  bool get isConfigured =>
      hasCustomProxy ||
      (appId.trim().isNotEmpty && appSecret.trim().isNotEmpty);

  bool get shouldSign {
    if (hasCustomProxy && skipSignatureWhenUsingProxy) {
      return false;
    }
    return appId.trim().isNotEmpty && appSecret.trim().isNotEmpty;
  }
}

/// Computes DanDanPlay Open API v2 request signatures:
/// `Base64(SHA256(AppId + Timestamp + Path + AppSecret))`
/// where `Path` contains only the URI path (no query string).
class DandanAuthSigner {
  const DandanAuthSigner._();

  static String normalizePath(String rawPath) {
    final withoutQuery = rawPath.split('?').first.trim();
    if (withoutQuery.isEmpty) {
      return '/';
    }
    // 兼容带 /<token> 子路径的反向代理，签名固定从 /api/ 开始截取标准接口路径。
    final apiIndex = withoutQuery.indexOf('/api/');
    if (apiIndex > 0) {
      return withoutQuery.substring(apiIndex);
    }
    return withoutQuery.startsWith('/') ? withoutQuery : '/$withoutQuery';
  }

  static String computeSignature({
    required String appId,
    required String timestamp,
    required String path,
    required String appSecret,
  }) {
    final normalizedPath = normalizePath(path);
    final payload = '$appId$timestamp$normalizedPath$appSecret';
    final digest = sha256.convert(utf8.encode(payload));
    return base64Encode(digest.bytes);
  }
}

typedef DandanAuthConfigLoader = Future<DandanAuthConfig> Function();
typedef UnixTimestampProvider = int Function();

/// Dio interceptor injecting DanDanPlay v2 authentication headers.
class DandanAuthInterceptor extends Interceptor {
  DandanAuthInterceptor({
    required this.configLoader,
    UnixTimestampProvider? timestampProvider,
  }) : _timestampProvider = timestampProvider ?? _defaultTimestamp;

  final DandanAuthConfigLoader configLoader;
  final UnixTimestampProvider _timestampProvider;

  static int _defaultTimestamp() =>
      DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final config = await configLoader();
    if (config.shouldSign) {
      final timestamp = _timestampProvider().toString();
      final signature = DandanAuthSigner.computeSignature(
        appId: config.appId.trim(),
        timestamp: timestamp,
        path: options.uri.path,
        appSecret: config.appSecret.trim(),
      );
      options.headers['X-AppId'] = config.appId.trim();
      options.headers['X-Timestamp'] = timestamp;
      options.headers['X-Signature'] = signature;
    }
    handler.next(options);
  }
}
