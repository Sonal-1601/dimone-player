import 'package:flutter_test/flutter_test.dart';
import 'package:vcore/vcore.dart';
import 'package:vcore/vcore_platform_interface.dart';
import 'package:vcore/vcore_method_channel.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockVcorePlatform
    with MockPlatformInterfaceMixin
    implements VcorePlatform {

  @override
  Future<String?> getPlatformVersion() => Future.value('42');
}

void main() {
  final VcorePlatform initialPlatform = VcorePlatform.instance;

  test('$MethodChannelVcore is the default instance', () {
    expect(initialPlatform, isInstanceOf<MethodChannelVcore>());
  });

  test('getPlatformVersion', () async {
    Vcore vcorePlugin = Vcore();
    MockVcorePlatform fakePlatform = MockVcorePlatform();
    VcorePlatform.instance = fakePlatform;

    expect(await vcorePlugin.getPlatformVersion(), '42');
  });
}
