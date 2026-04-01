import 'package:flutter/material.dart';
import 'package:vcore/vcore.dart';
import 'dart:convert';

/// Example: Playing Widevine-protected video from Bunny CDN with SDUI configuration
class DrmPlaybackExample extends StatefulWidget {
  @override
  State<DrmPlaybackExample> createState() => _DrmPlaybackExampleState();
}

class _DrmPlaybackExampleState extends State<DrmPlaybackExample> {
  late Vcore _vcore;
  bool _isInitialized = false;
  bool _isDrmHandshaking = false;
  String _statusMessage = "Initializing...";

  @override
  void initState() {
    super.initState();
    _vcore = Vcore();
    _initializePlayer();
  }

  /// Step 1: Initialize the player and texture
  Future<void> _initializePlayer() async {
    try {
      final success = await _vcore.initialize();
      if (success) {
        setState(() {
          _isInitialized = true;
          _statusMessage = "✅ Player initialized";
        });
      } else {
        setState(() => _statusMessage = "❌ Player initialization failed");
      }
    } catch (e) {
      setState(() => _statusMessage = "❌ Error: $e");
    }
  }

  /// Step 2: Example SDUI JSON from Postman Mock Server
  String _getSduiConfiguration() {
    return jsonEncode({
      "video_url": "https://vz-49879572-351.b-cdn.net/d9df4166-ef8f-4bf1-997d-f1cb527cc2dc/playlist.m3u8",
      "license_url": "https://drm-server.example.com/widevine/license",
      "mime_type": "application/x-mpegURL", // HLS stream
      "headers": {
        "Authorization": "Bearer YOUR_TOKEN_HERE",
        "User-Agent": "vcore/1.0",
        "X-Custom-Header": "custom-value",
      }
    });
  }

  /// Step 3: Full DRM handshake flow
  Future<void> _playProtectedVideo() async {
    if (!_isInitialized) {
      setState(() => _statusMessage = "❌ Player not initialized");
      return;
    }

    setState(() {
      _isDrmHandshaking = true;
      _statusMessage = "🔐 Starting DRM handshake...";
    });

    try {
      final sduiJson = _getSduiConfiguration();
      final parsed = jsonDecode(sduiJson) as Map<String, dynamic>;

      // Step 3a: Initialize Widevine on Android
      setState(() => _statusMessage = "📱 Initializing Widevine...");
      final widevineReady = await _vcore.initializeWidevine();
      if (!widevineReady) {
        throw Exception("Failed to initialize Widevine");
      }

      // Step 3b: Perform the full handshake (challenge → license server → provisioning)
      setState(() => _statusMessage = "🔄 Performing DRM handshake...");
      final success =
          await _vcore.performDrmHandshake(sduiJson, parsed['mime_type']);

      if (!success) {
        throw Exception("DRM handshake failed");
      }

      // Step 3c: Play the encrypted video
      setState(() => _statusMessage = "▶️ Starting playback...");
      _vcore.play(parsed['video_url']);

      setState(() {
        _isDrmHandshaking = false;
        _statusMessage = "✅ Playing protected content";
      });
    } catch (e) {
      setState(() {
        _isDrmHandshaking = false;
        _statusMessage = "❌ Error: $e";
      });
    }
  }

  /// Cleanup
  @override
  void dispose() {
    _vcore.releaseWidevine();
    _vcore.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Widevine DRM Playback")),
      body: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Video Player Texture
          if (_isInitialized && _vcore.textureId != null)
            Expanded(
              child: Center(
                child: Texture(textureId: _vcore.textureId!),
              ),
            ),

          // Status Message
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              _statusMessage,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),

          // Control Buttons
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                ElevatedButton(
                  onPressed: _isDrmHandshaking ? null : _playProtectedVideo,
                  child: const Text("Play Protected Video"),
                ),
                const SizedBox(height: 8),
                if (_isInitialized) ...[
                  ElevatedButton(
                    onPressed: () => _vcore.togglePause(),
                    child: Text(_vcore.paused ? "Resume" : "Pause"),
                  ),
                  const SizedBox(height: 8),
                  Slider(
                    value: _vcore.position,
                    max: _vcore.duration,
                    onChanged: (value) {
                      _vcore.seekTo(value);
                    },
                  ),
                  Text(
                    "${_vcore.position.toStringAsFixed(2)} / ${_vcore.duration.toStringAsFixed(2)}s",
                  ),
                ]
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// USAGE GUIDE
// ============================================================================
/*
 
## Widevine DRM Implementation Guide

### Architecture Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                    Dart / Flutter Layer                          │
│                                                                   │
│  Vcore.performDrmHandshake() → MethodChannel calls               │
│  getWidevineChallenge() ────→ HTTP License Request               │
│  provideLicenseResponse() ──→ Process encrypted license           │
└─────────────────────────────────────────────────────────────────┘
                            ↓↑
          (MethodChannel: getWidevineChallenge)
                            ↓↑
┌─────────────────────────────────────────────────────────────────┐
│              Kotlin / Android Layer (MediaDrm)                   │
│                                                                   │
│  VcorePlugin.onMethodCall()                                      │
│  ├─ initWidevine() ────────→ MediaDrm(WIDEVINE_UUID)            │
│  ├─ getWidevineChallenge() → MediaDrm.getKeyRequest()           │
│  ├─ provideLicenseResponse() → MediaDrm.provideKeyResponse()    │
│  └─ releaseWidevine() ────→ cleanup                              │
│                                                                   │
│  WidevineManager (handles MediaDrm lifecycle)                    │
└─────────────────────────────────────────────────────────────────┘
                            ↓↑
          (FFI: set_decryption_key via libvcore.so)
                            ↓↑
┌─────────────────────────────────────────────────────────────────┐
│              C++ / NDK Layer (mpv Integration)                   │
│                                                                   │
│  set_decryption_key(handle, key)                                │
│  ├─ hwdec=mediacodec → Enable hardware video decoding           │
│  ├─ demuxer-lavf-o → FFmpeg demuxer options                     │
│  └─ Zero-copy: mpv accesses licensed content directly           │
│                                                                   │
│  play_url() ──→ mpv renders to EGL surface (no Dart copying)    │
└─────────────────────────────────────────────────────────────────┘
```

### Step-by-Step Flow

1. **Initialize Player:**
   ```dart
   var vcore = Vcore();
   await vcore.initialize(); // Creates texture + EGL surface
   ```

2. **Initialize Widevine (Android Only):**
   ```dart
   await vcore.initializeWidevine(); // Calls MediaDrm initialization
   ```

3. **Perform DRM Handshake (Automatic):**
   ```dart
   String sduiJson = jsonEncode({
     "license_url": "https://license-server.com/license",
     "headers": {
       "Authorization": "Bearer TOKEN",
     }
   });

   await vcore.performDrmHandshake(sduiJson, "video/mp4");
   // This automatically:
   // a) Sends challenge to license server
   // b) Receives encrypted license
   // c) Provisions license in MediaDrm
   // d) Passes hwdec context to mpv
   ```

4. **Play Protected Video:**
   ```dart
   vcore.play("https://bunnycdn.com/encrypted-stream.mp4");
   // mpv decodes using hardware acceleration from licensed content
   ```

### SDUI Configuration Format

```json
{
  "video_url": "https://bunnycdn.com/path/to/video.mp4",
  "license_url": "https://drm-server.com/widevine/license",
  "mime_type": "video/mp4",  // or "application/x-mpegURL"
  "headers": {
    "Authorization": "Bearer your_token",
    "User-Agent": "CustomPlayer/1.0",
    "Accept": "application/octet-stream"
  }
}
```

### Samsung M31 Hardware Compatibility

- **Widevine Level:** L1/L3 (depending on device security)
- **Hardware Decoding:** mediacodec (via hwdec=mediacodec)
- **Zero-Copy Rendering:** Video data stays in native buffer (EGL surface)
- **Memory Management:** LRU cache in use (see vcore_engine.cpp)

### Error Handling

```dart
try {
  final success = await vcore.performDrmHandshake(sduiJson, "video/mp4");
  if (!success) {
    print("❌ DRM handshake failed");
    // Possible reasons:
    // - License server unreachable
    // - Invalid SDUI configuration
    // - Device doesn't support Widevine
    // - License expired
  }
} catch (e) {
  print("Error: $e");
}
```

### Cleanup

```dart
await vcore.closeWidevineSession();  // Close DRM session
await vcore.releaseWidevine();        // Release MediaDrm resources
vcore.dispose();                      // Cleanup player & threads
```

### Debugging

The implementation uses Android logcat logging:
```bash
adb logcat | grep "WidevineManager\|VcorePlugin\|VCORE_NATIVE"
```

Expected logs for successful handshake:
```
I WidevineManager: ✅ MediaDrm initialized with Widevine UUID
I WidevineManager: ✅ DRM session opened: ...
I WidevineManager: ✅ KeyRequest generated: 256 bytes
I VcorePlugin: 📤 Sending challenge to license server...
I VcorePlugin: 📥 License received from server (1024 bytes)
I VcorePlugin: ✅ License response processed successfully
I VCORE_NATIVE: ✅ Hardware decoding set to: mediacodec
```

*/
