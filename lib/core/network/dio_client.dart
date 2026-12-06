import 'package:dio/dio.dart';

import '../constants/app_constants.dart';
import 'dandan_auth_interceptor.dart';

class DioClientFactory {
  const DioClientFactory._();

  static Dio createDandanClient({
    required DandanAuthConfigLoader configLoader,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.dandanDefaultBaseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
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
          final proxy = config.customProxyUrl.trim();
          if (proxy.isNotEmpty) {
            options.baseUrl = proxy.endsWith('/')
                ? proxy.substring(0, proxy.length - 1)
                : proxy;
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
}
