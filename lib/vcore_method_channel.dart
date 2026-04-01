import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'vcore_platform_interface.dart';

/// An implementation of [VcorePlatform] that uses method channels.
class MethodChannelVcore extends VcorePlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('vcore');

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }
}
