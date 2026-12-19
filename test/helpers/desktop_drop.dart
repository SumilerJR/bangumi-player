// 原生拖放通过 FFI 连接桌面窗口，组件测试使用插件专门提供的测试传输层。
// ignore: implementation_imports
import 'package:desktop_drop/src/native_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void setUpDesktopDropForTests() {
  setUpAll(() {
    NativeTransport.debugOverride = NativeTransport.testing()
      ..invokeHandler = (call) async => {
        'view': (call.arguments as Map)['view'],
        'generation': 1,
      };
  });
  tearDownAll(() => NativeTransport.debugOverride = null);
}
