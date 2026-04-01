package com.vivaan.vcore

import android.view.Surface
import androidx.annotation.NonNull
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.view.TextureRegistry
import com.alexmercerind.mediakitandroidhelper.MediaKitAndroidHelper

/** VcorePlugin */
class VcorePlugin : FlutterPlugin, MethodCallHandler {
  private lateinit var channel: MethodChannel
  private var textures: TextureRegistry? = null
  private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
  private var surface: Surface? = null
  private var widevineManager: WidevineManager? = null

  // Load our native library
  companion object {
    init {
      System.loadLibrary("vcore")
    }
  }

  // JNI declarations — these call into our C++ code
  private external fun nativeInitJVM()
  private external fun nativeAttachSurface(surface: Surface): Long
  private external fun nativeDetachSurface()

  override fun onAttachedToEngine(
          @NonNull flutterPluginBinding: FlutterPlugin.FlutterPluginBinding
  ) {
    channel = MethodChannel(flutterPluginBinding.binaryMessenger, "vcore")
    channel.setMethodCallHandler(this)
    textures = flutterPluginBinding.textureRegistry
    
    // Explicitly pass the JVM to our C++ engine on startup!
    nativeInitJVM()

    // Pass the Android Application Context directly to media_kit's native helper library!
    // THEIR custom libmpv.so fork uses this EXACT context internally to fetch the Java VM automatically.
    // If not called, libmpv crashes internally with "No Java virtual machine has been registered"
    val appContext = flutterPluginBinding.applicationContext
    MediaKitAndroidHelper.setApplicationContextNative(appContext)
  }

  override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: Result) {
    when (call.method) {
      "createTexture" -> {
        val registry = textures
        if (registry != null) {
          textureEntry = registry.createSurfaceTexture()
          val surfaceTexture = textureEntry!!.surfaceTexture()
          surfaceTexture.setDefaultBufferSize(1920, 1080)
          surface = Surface(surfaceTexture)
          val nativeWindow = nativeAttachSurface(surface!!)
          result.success(textureEntry!!.id())
        } else {
          result.error("NO_REGISTRY", "TextureRegistry is null", null)
        }
      }
      "detachSurface" -> {
        nativeDetachSurface()
        surface?.release()
        surface = null
        textureEntry?.release()
        textureEntry = null
        result.success(null)
      }
      // ===== DRM Methods =====
      "initWidevine" -> {
        val success = try {
          if (widevineManager == null) {
            widevineManager = WidevineManager()
          }
          widevineManager?.initialize() ?: false
        } catch (e: Exception) {
          false
        }
        result.success(success)
      }
      "getWidevineChallenge" -> {
        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
        val challenge = widevineManager?.getWidevineChallenge(mimeType)
        if (challenge != null) {
          result.success(challenge)
        } else {
          result.error("DRM_ERROR", "Failed to get Widevine challenge", null)
        }
      }
      "provideLicenseResponse" -> {
        val response = call.argument<ByteArray>("response")
        if (response != null) {
          val success = widevineManager?.provideLicenseResponse(response) ?: false
          result.success(success)
        } else {
          result.error("DRM_ERROR", "No license response provided", null)
        }
      }
      "closeWidevineSession" -> {
        widevineManager?.closeSession()
        result.success(null)
      }
      "releaseWidevine" -> {
        widevineManager?.release()
        widevineManager = null
        result.success(null)
      }
      else -> result.notImplemented()
    }
  }

  override fun onDetachedFromEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
    channel.setMethodCallHandler(null)
    nativeDetachSurface()
    surface?.release()
    surface = null
    textureEntry?.release()
    textureEntry = null
    textures = null
    widevineManager?.release()
    widevineManager = null
  }
}
