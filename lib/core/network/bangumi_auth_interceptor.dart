import 'package:dio/dio.dart';

import '../constants/app_constants.dart';

typedef BangumiTokenLoader = Future<String> Function();

/// Dio interceptor injecting Bangumi Open API v0 Bearer token and compliant UA.
class BangumiAuthInterceptor extends Interceptor {
  BangumiAuthInterceptor({required this.tokenLoader});

  final BangumiTokenLoader tokenLoader;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    options.headers['User-Agent'] = AppConstants.bangumiUserAgent;
    options.headers['Accept'] = 'application/json';

    final token = (await tokenLoader()).trim();
    if (token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }
}
