import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'vcore_method_channel.dart';

abstract class VcorePlatform extends PlatformInterface {
  /// Constructs a VcorePlatform.
  VcorePlatform() : super(token: _token);

  static final Object _token = Object();

  static VcorePlatform _instance = MethodChannelVcore();

  /// The default instance of [VcorePlatform] to use.
  ///
  /// Defaults to [MethodChannelVcore].
  static VcorePlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [VcorePlatform] when
  /// they register themselves.
  static set instance(VcorePlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
