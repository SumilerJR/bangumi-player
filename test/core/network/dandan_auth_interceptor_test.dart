import 'dart:convert';

import 'package:bangumi_player/core/network/dandan_auth_interceptor.dart';
import 'package:bangumi_player/core/network/dio_client.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturingHandler extends RequestInterceptorHandler {
  RequestOptions? captured;

  @override
  void next(RequestOptions requestOptions) {
    captured = requestOptions;
  }
}

void main() {
  group('DandanAuthSigner', () {
    test('computes Base64(SHA256(AppId + Timestamp + Path + AppSecret))', () {
      const appId = 'myAppId';
      const timestamp = '1700000000';
      const path = '/api/v2/match';
      const appSecret = 'superSecretKey';

      final expected = base64Encode(
        sha256.convert(utf8.encode('$appId$timestamp$path$appSecret')).bytes,
      );

      final actual = DandanAuthSigner.computeSignature(
        appId: appId,
        timestamp: timestamp,
        path: path,
        appSecret: appSecret,
      );

      expect(actual, equals(expected));
    });

    test('strips query string from path before signing', () {
      final sigA = DandanAuthSigner.computeSignature(
        appId: 'app',
        timestamp: '1700000000',
        path: '/api/v2/comment/12345?withRelated=true&chConvert=1',
        appSecret: 'secret',
      );
      final sigB = DandanAuthSigner.computeSignature(
        appId: 'app',
        timestamp: '1700000000',
        path: '/api/v2/comment/12345',
        appSecret: 'secret',
      );

      expect(sigA, equals(sigB));
    });
  });

  group('DandanAuthInterceptor', () {
    test('injects X-AppId, X-Timestamp and X-Signature in direct mode', () async {
      final interceptor = DandanAuthInterceptor(
        configLoader: () async => const DandanAuthConfig(
          appId: 'test_id',
          appSecret: 'test_secret',
        ),
        timestampProvider: () => 1700000123,
      );

      final options = RequestOptions(
        baseUrl: 'https://api.dandanplay.net',
        path: '/api/v2/comment/999',
        queryParameters: const {'withRelated': true},
      );
      final handler = _CapturingHandler();

      await interceptor.onRequest(options, handler);

      final headers = handler.captured!.headers;
      expect(headers['X-AppId'], equals('test_id'));
      expect(headers['X-Timestamp'], equals('1700000123'));
      expect(
        headers['X-Signature'],
        equals(
          DandanAuthSigner.computeSignature(
            appId: 'test_id',
            timestamp: '1700000123',
            path: '/api/v2/comment/999',
            appSecret: 'test_secret',
          ),
        ),
      );
    });

    test('skips signature headers when using custom proxy with skip enabled', () async {
      final interceptor = DandanAuthInterceptor(
        configLoader: () async => const DandanAuthConfig(
          appId: 'test_id',
          appSecret: 'test_secret',
          customProxyUrl: 'https://proxy.example.com',
          skipSignatureWhenUsingProxy: true,
        ),
        timestampProvider: () => 1700000123,
      );

      final options = RequestOptions(
        baseUrl: 'https://proxy.example.com',
        path: '/api/v2/match',
      );
      final handler = _CapturingHandler();

      await interceptor.onRequest(options, handler);

      final headers = handler.captured!.headers;
      expect(headers.containsKey('X-AppId'), isFalse);
      expect(headers.containsKey('X-Timestamp'), isFalse);
      expect(headers.containsKey('X-Signature'), isFalse);
    });

    test('normalizes danmu_api token subpath URLs and configuration flags', () {
      expect(const DandanAuthConfig().isConfigured, isFalse);
      expect(
        const DandanAuthConfig(
          customProxyUrl: 'https://demo.vercel.app/myToken/',
        ).isConfigured,
        isTrue,
      );
      expect(
        DioClientFactory.normalizeDandanBaseUrl(
          'https://demo.vercel.app/myToken/api/v2/',
        ),
        equals('https://demo.vercel.app/myToken'),
      );
      expect(
        DandanAuthSigner.normalizePath('/myToken/api/v2/comment/10001?format=json'),
        equals('/api/v2/comment/10001'),
      );
    });
  });
}
