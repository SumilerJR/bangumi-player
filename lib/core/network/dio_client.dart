import 'package:dio/dio.dart';

import '../constants/app_constants.dart';
import 'bangumi_auth_interceptor.dart';
import 'dandan_auth_interceptor.dart';

class DioClientFactory {
  const DioClientFactory._();

  /// 规范化自定义弹幕服务根地址：去除末尾斜杠及用户可能误填的 `/api/v2` 后缀，
  /// 保留 `danmu_api` 所需的 `/<token>` 子路径前缀。
  static String normalizeDandanBaseUrl(String rawProxyUrl) {
    var url = rawProxyUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    if (url.toLowerCase().endsWith('/api/v2')) {
      url = url.substring(0, url.length - '/api/v2'.length);
    }
    return url;
  }

  static Dio createDandanClient({
    required DandanAuthConfigLoader configLoader,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.dandanDefaultBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );

    // Dynamically switch baseUrl when user configures a custom reverse proxy.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final config = await configLoader();
          final normalized = normalizeDandanBaseUrl(config.customProxyUrl);
          if (normalized.isNotEmpty) {
            options.baseUrl = normalized;
          } else {
            options.baseUrl = AppConstants.dandanDefaultBaseUrl;
          }
          handler.next(options);
        },
      ),
    );

    dio.interceptors.add(DandanAuthInterceptor(configLoader: configLoader));
    return dio;
  }

  static Dio createBangumiClient({
    required BangumiTokenLoader tokenLoader,
    String baseUrl = AppConstants.bangumiBaseUrl,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'User-Agent': AppConstants.bangumiUserAgent,
        },
      ),
    );

    dio.interceptors.add(BangumiAuthInterceptor(tokenLoader: tokenLoader));
    return dio;
  }
}
