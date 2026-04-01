package com.vivaan.vcore

import android.media.MediaDrm
import android.util.Base64
import android.util.Log
import org.json.JSONObject

/**
 * WidevineManager handles Widevine L1/L3 DRM for encrypted streams.
 * Uses Android MediaDrm API for Samsung M31 hardware compatibility.
 */
class WidevineManager {
    private var mediaDrm: MediaDrm? = null
    private var sessionId: ByteArray? = null

    companion object {
        private const val TAG = "WidevineManager"
        // Widevine UUID: EDEF8BA9-79D6-4ACE-A3C8-27DCD51D21ED
        private val WIDEVINE_UUID = java.util.UUID.fromString("edef8ba9-79d6-4ace-a3c8-27dcd51d21ed")

        private const val MIME_TYPE_DASH = "video/mp4"
        private const val MIME_TYPE_HLS = "application/x-mpegURL"
    }

    /**
     * Initialize Widevine MediaDrm context.
     * Must be called before requesting challenges.
     */
    fun initialize(): Boolean {
        return try {
            mediaDrm = MediaDrm(WIDEVINE_UUID)
            Log.i(TAG, "✅ MediaDrm initialized with Widevine UUID")
            true
        } catch (e: Exception) {
            Log.e(TAG, "❌ Failed to initialize MediaDrm: ${e.message}")
            false
        }
    }

    /**
     * Get Widevine Challenge (KeyRequest)
     *
     * @param mimeType: "video/mp4" for DASH or "application/x-mpegURL" for HLS
     * @return ByteArray challenge to send to license server, or null on error
     */
    fun getWidevineChallenge(mimeType: String): ByteArray? {
        return try {
            val drm = mediaDrm ?: throw Exception("MediaDrm not initialized")

            // Create new DRM session
            sessionId = drm.openSession()
            Log.i(TAG, "✅ DRM session opened: ${Base64.encodeToString(sessionId, Base64.NO_WRAP)}")

            val initData = ByteArray(0) // Will be filled by MediaDrm internally
            
            // Generate key request (the challenge)
            val keyRequest = drm.getKeyRequest(
                sessionId!!,
                initData,
                mimeType,
                MediaDrm.KEY_TYPE_STREAMING,
                null // optionalParameters
            )

            Log.i(TAG, "✅ KeyRequest generated: ${keyRequest.data.size} bytes")
            keyRequest.data
        } catch (e: Exception) {
            Log.e(TAG, "❌ Failed to get Widevine challenge: ${e.message}")
            null
        }
    }

    /**
     * Provide License Response to MediaDrm.
     * Decrypts and stores the persistent license for playback.
     *
     * @param licenseResponse: ByteArray response from license server (encrypted license)
     * @return true if successfully provisioned, false otherwise
     */
    fun provideLicenseResponse(licenseResponse: ByteArray): Boolean {
        return try {
            val drm = mediaDrm ?: throw Exception("MediaDrm not initialized")
            val session = sessionId ?: throw Exception("No active DRM session")

            // Provide the license response to the session
            drm.provideKeyResponse(session, licenseResponse)
            Log.i(TAG, "✅ License response processed successfully")
            true
        } catch (e: Exception) {
            Log.e(TAG, "❌ Failed to provide license response: ${e.message}")
            false
        }
    }

    /**
     * Get the current session ID (for reference in C++ layer).
     * This is used by mpv to reference the DRM context.
     */
    fun getSessionId(): ByteArray? = sessionId

    /**
     * Close the DRM session and release resources.
     */
    fun closeSession() {
        try {
            val drm = mediaDrm
            val session = sessionId
            if (drm != null && session != null) {
                drm.closeSession(session)
                sessionId = null
                Log.i(TAG, "✅ DRM session closed")
            }
        } catch (e: Exception) {
            Log.e(TAG, "❌ Error closing DRM session: ${e.message}")
        }
    }

    /**
     * Release all resources and cleanup.
     */
    fun release() {
        closeSession()
        try {
            mediaDrm?.release()
            mediaDrm = null
            Log.i(TAG, "✅ MediaDrm released")
        } catch (e: Exception) {
            Log.e(TAG, "❌ Error releasing MediaDrm: ${e.message}")
        }
    }
}
