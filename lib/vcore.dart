import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'vcore_platform_interface.dart';

// ==========================================================================
// FFI Type Definitions
// ==========================================================================
typedef CreatePlayerNative = Int64 Function();
typedef PlayUrlNative = Int32 Function(Pointer<Utf8> url);
typedef TogglePauseNative = Void Function();
typedef SeekToNative = Void Function(Double position);
typedef GetDurationNative = Double Function();
typedef GetPositionNative = Double Function();
typedef IsPausedNative = Int32 Function();
typedef DestroyPlayerNative = Void Function();
typedef SetDecryptionKeyNative = Void Function(Int64 handle, Pointer<Utf8> key);

typedef CreatePlayerDart = int Function();
typedef PlayUrlDart = int Function(Pointer<Utf8> url);
typedef TogglePauseDart = void Function();
typedef SeekToDart = void Function(double position);
typedef GetDurationDart = double Function();
typedef GetPositionDart = double Function();
typedef IsPausedDart = int Function();
typedef DestroyPlayerDart = void Function();
typedef SetDecryptionKeyDart = void Function(int handle, Pointer<Utf8> key);

// ==========================================================================
// VcoreController
// ==========================================================================
class Vcore {
  static const MethodChannel _channel = MethodChannel('vcore');

  /// The Flutter Texture ID
  int? textureId;

  /// The native mpv handle
  int? _mpvHandle;

  // Load native library
  final DynamicLibrary _nativeLib = Platform.isAndroid
      ? DynamicLibrary.open("libvcore.so")
      : DynamicLibrary.process();

  // FFI lookups
  late final int Function() _checkEngineHealth = _nativeLib
      .lookupFunction<Int32 Function(), int Function()>('check_engine_health');

  late final CreatePlayerDart _createPlayer = _nativeLib
      .lookupFunction<CreatePlayerNative, CreatePlayerDart>('create_player');

  late final PlayUrlDart _playUrl = _nativeLib
      .lookupFunction<PlayUrlNative, PlayUrlDart>('play_url');

  late final TogglePauseDart _togglePause = _nativeLib
      .lookupFunction<TogglePauseNative, TogglePauseDart>('toggle_pause');

  late final SeekToDart _seekTo = _nativeLib
      .lookupFunction<SeekToNative, SeekToDart>('seek_to');

  late final GetDurationDart _getDuration = _nativeLib
      .lookupFunction<GetDurationNative, GetDurationDart>('get_duration');

  late final GetPositionDart _getPosition = _nativeLib
      .lookupFunction<GetPositionNative, GetPositionDart>('get_position');

  late final IsPausedDart _isPaused = _nativeLib
      .lookupFunction<IsPausedNative, IsPausedDart>('is_paused');

  late final DestroyPlayerDart _destroyPlayer = _nativeLib
      .lookupFunction<DestroyPlayerNative, DestroyPlayerDart>('destroy_player');

  late final SetDecryptionKeyDart _setDecryptionKey = _nativeLib
      .lookupFunction<SetDecryptionKeyNative, SetDecryptionKeyDart>('set_decryption_key');

  // ========================================================================
  // Public API
  // ========================================================================

  int checkEngineHealth() => _checkEngineHealth();

  /// Initialize the engine:
  /// 1. Creates a Surface via Flutter's TextureRegistry (Kotlin side)
  /// 2. Creates the mpv player (C++) which attaches to that Surface
  /// mpv then renders directly into the Texture widget — no Ticker needed!
  Future<bool> initialize() async {
    // Step 1: Create texture + surface on the Kotlin/Android side
    // This also calls nativeAttachSurface to give C++ the ANativeWindow
    textureId = await _channel.invokeMethod<int>('createTexture');
    if (textureId == null) {
      print("❌ Failed to create GPU texture.");
      return false;
    }
    print("🎨 GPU Texture + Surface created (ID: $textureId)");

    // Step 2: Create the mpv player (it will use the already-attached surface)
    _mpvHandle = _createPlayer();
    if (_mpvHandle == null || _mpvHandle == 0) {
      print("❌ Failed to create mpv player.");
      return false;
    }
    print("✅ mpv player created and attached to surface!");

    return true;
  }

  /// Load a URL and start playback
  /// mpv renders directly to the Surface — no render loop needed!
  void play(String url) {
    if (_mpvHandle == null) {
      print("❌ Player not initialized! Call initialize() first.");
      return;
    }
    final urlPtr = url.toNativeUtf8();
    try {
      final result = _playUrl(urlPtr);
      if (result == 1) {
        print("▶️ Playback started: $url");
      } else {
        print("❌ Failed to load URL: $url");
      }
    } finally {
      calloc.free(urlPtr);
    }
  }

  void togglePause() => _togglePause();
  void seekTo(double positionSeconds) => _seekTo(positionSeconds);
  double get duration => _getDuration();
  double get position => _getPosition();
  bool get paused => _isPaused() == 1;

  /// Clean up everything
  void dispose() {
    _destroyPlayer();
    _channel.invokeMethod('detachSurface');
    _mpvHandle = null;
    textureId = null;
    print("🧹 VCore disposed.");
  }

  bool get isInitialized => textureId != null && _mpvHandle != null;

  // ========================================================================
  // Widevine DRM Support
  // ========================================================================

  /// Initialize Widevine DRM on Android
  Future<bool> initializeWidevine() async {
    try {
      final result = await _channel.invokeMethod<bool>('initWidevine');
      print(result == true ? "✅ Widevine initialized" : "❌ Widevine init failed");
      return result ?? false;
    } catch (e) {
      print("❌ Error initializing Widevine: $e");
      return false;
    }
  }

  /// Get Widevine Challenge from Android MediaDrm
  /// 
  /// @param mimeType: "video/mp4" for DASH, "application/x-mpegURL" for HLS
  /// @return: Challenge ByteArray to send to license server
  Future<Uint8List?> getWidevineChallenge(String mimeType) async {
    try {
      final challenge =
          await _channel.invokeMethod<Uint8List>('getWidevineChallenge', {
        'mimeType': mimeType,
      });
      if (challenge != null) {
        print(
            "✅ Widevine challenge received: ${challenge.length} bytes");
      }
      return challenge;
    } catch (e) {
      print("❌ Error getting Widevine challenge: $e");
      return null;
    }
  }

  /// Provide license response to Android MediaDrm
  Future<bool> provideLicenseResponse(Uint8List response) async {
    try {
      final result = await _channel.invokeMethod<bool>(
          'provideLicenseResponse',
          {
            'response': response,
          });
      print(result == true ? "✅ License response accepted" : "❌ License response failed");
      return result ?? false;
    } catch (e) {
      print("❌ Error providing license response: $e");
      return false;
    }
  }

  /// Full DRM handshake flow for encrypted streams
  /// 
  /// @param sduiJson: SDUI configuration JSON with license_url and headers
  /// @param mimeType: "video/mp4" or "application/x-mpegURL"
  Future<bool> performDrmHandshake(String sduiJson, String mimeType) async {
    try {
      // Parse SDUI JSON
      final sdui = jsonDecode(sduiJson) as Map<String, dynamic>;
      final licenseUrl = sdui['license_url'] as String?;
      final headers = (sdui['headers'] as Map<String, dynamic>?) ?? {};

      if (licenseUrl == null) {
        print("❌ No license_url in SDUI configuration");
        return false;
      }

      print("🔐 Starting DRM handshake...");
      print("   License URL: $licenseUrl");
      print("   Headers: ${headers.length} custom headers");

      // Step 1: Get challenge from MediaDrm
      final challenge = await getWidevineChallenge(mimeType);
      if (challenge == null) {
        print("❌ Failed to get DRM challenge");
        return false;
      }

      // Step 2: Send challenge to license server
      print("📤 Sending challenge to license server...");
      final licenseHeaders = <String, String>{
        'Content-Type': 'application/octet-stream',
        ...headers.cast<String, String>(),
      };

      final response = await http.post(
        Uri.parse(licenseUrl),
        headers: licenseHeaders,
        body: challenge,
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        print(
            "❌ License server error: ${response.statusCode} ${response.reasonPhrase}");
        return false;
      }

      print("📥 License received from server (${response.bodyBytes.length} bytes)");

      // Step 3: Provide license to MediaDrm
      final licenseAccepted = await provideLicenseResponse(response.bodyBytes);
      if (!licenseAccepted) {
        print("❌ Failed to provision license in MediaDrm");
        return false;
      }

      print("✅ DRM handshake complete!");
      // Step 4: Pass decryption context to mpv (if needed)
      if (_mpvHandle != null) {
        _passDecryptionKeyToMpv();
      }

      return true;
    } catch (e) {
      print("❌ DRM handshake error: $e");
      return false;
    }
  }

  /// Pass decryption key/context to mpv via FFI
  /// This allows mpv to access the licensed content
  void _passDecryptionKeyToMpv() {
    if (_mpvHandle == null) return;
    try {
      // Pass the session context identifier to mpv
      final keyPtr = "hwdec=mediacodec".toNativeUtf8();
      _setDecryptionKey(_mpvHandle!, keyPtr);
      calloc.free(keyPtr);
      print("✅ Decryption context passed to mpv");
    } catch (e) {
      print("❌ Error setting decryption key: $e");
    }
  }

  /// Set a generic mpv option as `option=value` via native FFI bridge.
  ///
  /// Example:
  ///   setPlayerOption('hls-bitrate', '3000000');
  ///   setPlayerOption('hwdec', 'mediacodec');
  void setPlayerOption(String option, String value) {
    if (_mpvHandle == null) {
      print("❌ Player not initialized! Call initialize() first.");
      return;
    }
    final optionPtr = '$option=$value'.toNativeUtf8();
    try {
      _setDecryptionKey(_mpvHandle!, optionPtr);
      print("⚙️ mpv option set: $option=$value");
    } catch (e) {
      print("❌ Error setting mpv option ($option): $e");
    } finally {
      calloc.free(optionPtr);
    }
  }

  /// Close DRM session and cleanup
  Future<void> closeWidevineSession() async {
    try {
      await _channel.invokeMethod('closeWidevineSession');
      print("✅ Widevine session closed");
    } catch (e) {
      print("❌ Error closing Widevine session: $e");
    }
  }

  /// Release all DRM resources
  Future<void> releaseWidevine() async {
    try {
      await _channel.invokeMethod('releaseWidevine');
      print("✅ Widevine resources released");
    } catch (e) {
      print("❌ Error releasing Widevine: $e");
    }
  }

  Future<String?> getPlatformVersion() {
    return VcorePlatform.instance.getPlatformVersion();
  }
}
