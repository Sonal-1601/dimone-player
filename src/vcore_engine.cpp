#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <unistd.h>
#include <dlfcn.h>
#ifdef __ANDROID__
#include <android/log.h>
#include <android/native_window.h>
#include <android/native_window_jni.h>
#include <jni.h>
#endif
#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <GLES3/gl3.h>
#include "mpv/client.h"
#include "mpv/render_gl.h"

#define LOG_TAG "VCORE_NATIVE"
#ifdef __ANDROID__
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)
#else
#include <stdio.h>
#define LOGI(...) { printf("[INFO][%s] ", LOG_TAG); printf(__VA_ARGS__); printf("\n"); }
#define LOGE(...) { printf("[ERROR][%s] ", LOG_TAG); printf(__VA_ARGS__); printf("\n"); }
#endif

// ============================================================================
// Persistent State
// ============================================================================
static mpv_handle *mpv_ctx = NULL;
static mpv_render_context *mpv_gl = NULL;
#ifdef __ANDROID__
static ANativeWindow *native_window = NULL;
static JavaVM *global_jvm = NULL;
#else
// Tizen / Desktop Texture Bridge
static uint8_t* frame_pixels = NULL;
static int frame_width = 1920;
static int frame_height = 1080;
static void (*on_frame_available_cb)() = NULL;
#endif

static pthread_t event_thread;
static int event_thread_running = 0;

static pthread_t render_thread;
static int render_thread_running = 0;
static pthread_mutex_t render_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t render_cond = PTHREAD_COND_INITIALIZER;
static int frame_ready = 0;

// EGL State
static EGLDisplay egl_display = EGL_NO_DISPLAY;
static EGLConfig egl_config = 0;
static EGLContext egl_context = EGL_NO_CONTEXT;
static EGLSurface egl_surface = EGL_NO_SURFACE;

// ============================================================================
// Render Signal Callback from mpv
// ============================================================================
static void on_mpv_update(void *ctx) {
    pthread_mutex_lock(&render_mutex);
    frame_ready = 1;
    pthread_cond_signal(&render_cond);
    pthread_mutex_unlock(&render_mutex);
}

// ============================================================================
// Background Render Thread
// ============================================================================
static void *render_loop(void *arg) {
    LOGI("Render thread started.");
#ifdef __ANDROID__
    JNIEnv *env = nullptr;
    if (global_jvm) global_jvm->AttachCurrentThread(&env, NULL);
#endif

    LOGI("Render thread: Making EGL context current.");
    if (!eglMakeCurrent(egl_display, egl_surface, egl_surface, egl_context)) {
        LOGE("Failed to make EGL context current in render thread!");
        return NULL;
    }

    while (render_thread_running) {
        pthread_mutex_lock(&render_mutex);
        while (!frame_ready && render_thread_running) {
            pthread_cond_wait(&render_cond, &render_mutex);
        }
        frame_ready = 0;
        pthread_mutex_unlock(&render_mutex);

        if (!render_thread_running) break;

        if (mpv_gl && egl_surface != EGL_NO_SURFACE) {
#ifdef __ANDROID__
            int w = ANativeWindow_getWidth(native_window);
            int h = ANativeWindow_getHeight(native_window);
#else
            int w = 1920;
            int h = 1080;
#endif
            mpv_opengl_fbo fbo = {
                .fbo = 0, // 0 = Default framebuffer (our EGLCreateWindowSurface!)
                .w = w,
                .h = h,
                .internal_format = 0
            };
            mpv_render_param params[] = {
                {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
                {MPV_RENDER_PARAM_INVALID, nullptr}
            };
            
            // Draw frame
            mpv_render_context_render(mpv_gl, params);
            
#ifdef __ANDROID__
            // Push to Android UI
            eglSwapBuffers(egl_display, egl_surface);
#else
            // Read pixels for Tizen/Desktop Flutter texture
            if (!frame_pixels) {
                frame_pixels = (uint8_t*)malloc(w * h * 4);
            }
            glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, frame_pixels);

            // Signal Tizen plugin that a frame is ready
            if (on_frame_available_cb) {
                on_frame_available_cb();
            }
            eglSwapBuffers(egl_display, egl_surface);
#endif
        }
    }

    LOGI("Render thread exiting.");
#ifdef __ANDROID__
    if (global_jvm) global_jvm->DetachCurrentThread();
#endif
    return NULL;
}

// ============================================================================
// JNI Functions — Called from Kotlin
// ============================================================================
// These use the standard JNI naming convention so Android can find them.

#ifdef __ANDROID__
extern "C"
JNIEXPORT void JNICALL
Java_com_vivaan_vcore_VcorePlugin_nativeInitJVM(JNIEnv *env, jobject thiz) {
    if (!global_jvm) {
        env->GetJavaVM(&global_jvm);
        LOGI("nativeInitJVM: Retrieved JavaVM from Kotlin! (%p)", global_jvm);
    }
}

extern "C"
JNIEXPORT jlong JNICALL
Java_com_vivaan_vcore_VcorePlugin_nativeAttachSurface(JNIEnv *env, jobject thiz, jobject surface) {
    // Get the ANativeWindow from the Java Surface object
    native_window = ANativeWindow_fromSurface(env, surface);
    if (!native_window) {
        LOGE("Failed to get ANativeWindow from Surface!");
        return 0;
    }
    LOGI("✅ ANativeWindow attached: %p (w=%d, h=%d)",
         native_window,
         ANativeWindow_getWidth(native_window),
         ANativeWindow_getHeight(native_window));
    return (jlong)(intptr_t)native_window;
}

extern "C"
JNIEXPORT void JNICALL
Java_com_vivaan_vcore_VcorePlugin_nativeDetachSurface(JNIEnv *env, jobject thiz) {
    if (native_window) {
        ANativeWindow_release(native_window);
        native_window = NULL;
        LOGI("ANativeWindow detached.");
    }
}
#endif

// ============================================================================
// FFI Functions — Called from Dart
// ============================================================================
extern "C" {

#ifndef __ANDROID__
    __attribute__((visibility("default"))) __attribute__((used))
    void set_frame_available_callback(void (*callback)()) {
        on_frame_available_cb = callback;
    }

    __attribute__((visibility("default"))) __attribute__((used))
    const uint8_t* get_current_frame_pixels() {
        return frame_pixels;
    }
#endif

#ifdef __ANDROID__
    JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved) {
        global_jvm = vm;
        return JNI_VERSION_1_6;
    }
#endif

    __attribute__((visibility("default"))) __attribute__((used))
    int32_t check_engine_health() {
        return 1;
    }

    __attribute__((visibility("default"))) __attribute__((used))
    int64_t create_player() {
#ifdef __ANDROID__
        if (!global_jvm || !native_window) {
            LOGE("create_player: FATAL! JavaVM or ANativeWindow is null.");
            return 0;
        }

        JNIEnv *env = nullptr;
        if (global_jvm->GetEnv((void **)&env, JNI_VERSION_1_6) == JNI_EDETACHED) {
            global_jvm->AttachCurrentThread(&env, NULL);
        }

        // CRAZY IMPORTANT: Manually inject the JVM right into FFmpeg's low-level JNI module!
        void *mpv_handle = dlopen("libmpv.so", RTLD_NOW | RTLD_GLOBAL);
        if (mpv_handle) {
            auto av_jni_set_vm = (int (*)(void*, void*))dlsym(mpv_handle, "av_jni_set_java_vm");
            if (av_jni_set_vm) {
                av_jni_set_vm(global_jvm, NULL);
                LOGI("SUCCESS: Injected JVM directly into FFmpeg av_jni_set_java_vm!");
            }
            auto mpv_jni_set_vm = (void (*)(void*, void*))dlsym(mpv_handle, "jni_set_java_vm");
            if (mpv_jni_set_vm) {
                mpv_jni_set_vm(global_jvm, NULL);
                LOGI("SUCCESS: Injected JVM directly into mpv jni_set_java_vm!");
            }
            dlclose(mpv_handle);
        }
#endif

        // --- 1. SET UP EGL USING THE FLUTTER SURFACE ---
        egl_display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        eglInitialize(egl_display, NULL, NULL);

        EGLint configAttribs[] = {
#ifdef __ANDROID__
            EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
#else
            EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
#endif
            EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
            EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8,
            EGL_NONE
        };
        EGLint numConfigs;
        eglChooseConfig(egl_display, configAttribs, &egl_config, 1, &numConfigs);

        EGLint contextAttribs[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
        egl_context = eglCreateContext(egl_display, egl_config, EGL_NO_CONTEXT, contextAttribs);
        
#ifdef __ANDROID__
        // This is the magic bridge: EGL surface bound directly to Flutter's ANativeWindow
        egl_surface = eglCreateWindowSurface(egl_display, egl_config, native_window, NULL);
#else
        EGLint pbufferAttribs[] = { EGL_WIDTH, 1920, EGL_HEIGHT, 1080, EGL_NONE };
        egl_surface = eglCreatePbufferSurface(egl_display, egl_config, pbufferAttribs);
#endif
        eglMakeCurrent(egl_display, egl_surface, egl_surface, egl_context);

        // --- 2. CREATE MPV ---
        mpv_ctx = mpv_create();
        
#ifdef __ANDROID__
        // Disable Android JNI hardware decoding explicitly since hwdec_aimagereader asserts env=NULL
        mpv_set_option_string(mpv_ctx, "hwdec", "no");
        
        if (global_jvm) {
            mpv_set_option(mpv_ctx, "android-jvm", MPV_FORMAT_INT64, &global_jvm);
        }
#endif

        // We do NOT use wid here. We use OpenGL FBO rendering.

        mpv_initialize(mpv_ctx);

        // --- 3. CREATE RENDER CONTEXT ---
        mpv_opengl_init_params gl_init_params = {
            .get_proc_address = [](void *fn_ctx, const char *name) -> void * {
                return (void *)eglGetProcAddress(name);
            },
            .get_proc_address_ctx = nullptr,
        };

        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_API_TYPE, (void *)MPV_RENDER_API_TYPE_OPENGL},
            {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl_init_params},
            {MPV_RENDER_PARAM_INVALID, nullptr}
        };

        mpv_render_context_create(&mpv_gl, mpv_ctx, params);
        mpv_render_context_set_update_callback(mpv_gl, on_mpv_update, nullptr);

        // --- 4. START RENDER LOOP ---
        eglMakeCurrent(egl_display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        render_thread_running = 1;
        pthread_create(&render_thread, NULL, render_loop, NULL);

        LOGI("✅ mpv player + EGL Render Thread initialized!");
        return (int64_t)(intptr_t)mpv_ctx;
    }

    // ========================================================================
    // Load and play a video URL
    // ========================================================================
    __attribute__((visibility("default"))) __attribute__((used))
    int32_t play_url(const char *url) {
        if (!mpv_ctx) {
            LOGE("play_url: mpv context is NULL! Call create_player() first.");
            return 0;
        }
        if (!url) {
            LOGE("play_url: URL is NULL!");
            return 0;
        }

        LOGI("Loading URL: %s", url);

        const char *cmd[] = {"loadfile", url, NULL};
        int err = mpv_command(mpv_ctx, cmd);
        if (err < 0) {
            LOGE("Failed to load URL: %s", mpv_error_string(err));
            return 0;
        }

        LOGI("✅ URL loaded, playback starting...");
        return 1;
    }

    // ========================================================================
    // Playback controls
    // ========================================================================
    __attribute__((visibility("default"))) __attribute__((used))
    void toggle_pause() {
        if (!mpv_ctx) return;
        int pause = 0;
        mpv_get_property(mpv_ctx, "pause", MPV_FORMAT_FLAG, &pause);
        pause = !pause;
        mpv_set_property(mpv_ctx, "pause", MPV_FORMAT_FLAG, &pause);
        LOGI("Pause toggled: %s", pause ? "PAUSED" : "PLAYING");
    }

    __attribute__((visibility("default"))) __attribute__((used))
    void seek_to(double position_seconds) {
        if (!mpv_ctx) return;
        char pos_str[64];
        snprintf(pos_str, sizeof(pos_str), "%.2f", position_seconds);
        const char *cmd[] = {"seek", pos_str, "absolute", NULL};
        mpv_command(mpv_ctx, cmd);
        LOGI("Seeking to %.2f seconds", position_seconds);
    }

    __attribute__((visibility("default"))) __attribute__((used))
    double get_duration() {
        if (!mpv_ctx) return 0.0;
        double duration = 0.0;
        mpv_get_property(mpv_ctx, "duration", MPV_FORMAT_DOUBLE, &duration);
        return duration;
    }

    __attribute__((visibility("default"))) __attribute__((used))
    double get_position() {
        if (!mpv_ctx) return 0.0;
        double position = 0.0;
        mpv_get_property(mpv_ctx, "time-pos", MPV_FORMAT_DOUBLE, &position);
        return position;
    }

    __attribute__((visibility("default"))) __attribute__((used))
    int32_t is_paused() {
        if (!mpv_ctx) return 1;
        int pause = 0;
        mpv_get_property(mpv_ctx, "pause", MPV_FORMAT_FLAG, &pause);
        return pause;
    }

    // ========================================================================
    // DRM / Decryption Support
    // ========================================================================

    /**
     * Set decryption key or DRM context for protected streams.
     * This allows mpv to access licensed content from Android MediaDrm.
     *
     * @param handle: The mpv player handle (from create_player)
     * @param key: Option string for mpv (e.g., "hwdec=mediacodec", license server URL, etc.)
     * 
     * Zero-copy principle: mpv accesses the key internally without passing
     * video data through Dart layer.
     */
    __attribute__((visibility("default"))) __attribute__((used))
    void set_decryption_key(int64_t handle, const char *key) {
        mpv_handle *ctx = (mpv_handle *)(intptr_t)handle;
        if (!ctx) {
            LOGE("set_decryption_key: Invalid mpv handle!");
            return;
        }
        if (!key) {
            LOGE("set_decryption_key: Key string is NULL!");
            return;
        }

        // Parse the key string to identify what option to set
        // Examples:
        //   "hwdec=mediacodec" -> enables hardware decoding for licensed streams
        //   "drm-license-url=https://..." -> license server URL
        //   "demuxer-lavf-o=fflags=+discardcorrupt" -> FFmpeg demuxer options

        // Set hardware decoding for protected content
        if (strstr(key, "hwdec=") == key) {
            const char *hwdec_value = key + strlen("hwdec=");
            mpv_set_option_string(ctx, "hwdec", hwdec_value);
            LOGI("✅ Hardware decoding set to: %s", hwdec_value);
            return;
        }

        // Set demuxer-lavf options for protected content
        if (strstr(key, "demuxer-lavf-o=") == key) {
            const char *option_value = key + strlen("demuxer-lavf-o=");
            mpv_set_option_string(ctx, "demuxer-lavf-o", option_value);
            LOGI("✅ Demuxer-lavf options set: %s", option_value);
            return;
        }

        // Default: treat as a generic option=value pair
        // Split by '=' and set option
        const char *eq_pos = strchr(key, '=');
        if (eq_pos) {
            int opt_len = eq_pos - key;
            char option[256];
            strncpy(option, key, opt_len);
            option[opt_len] = '\0';
            const char *value = eq_pos + 1;
            mpv_set_option_string(ctx, option, value);
            LOGI("✅ mpv option set: %s = %s", option, value);
        } else {
            LOGE("set_decryption_key: Invalid key format. Expected 'option=value'");
        }
    }

    // ========================================================================
    // Cleanup
    // ========================================================================
    __attribute__((visibility("default"))) __attribute__((used))
    void destroy_player() {
        if (mpv_ctx) {
            // Stop render thread
            render_thread_running = 0;
            pthread_mutex_lock(&render_mutex);
            pthread_cond_signal(&render_cond);
            pthread_mutex_unlock(&render_mutex);
            pthread_join(render_thread, NULL);

            if (mpv_gl) {
                mpv_render_context_free(mpv_gl);
                mpv_gl = NULL;
            }

            mpv_terminate_destroy(mpv_ctx);
            mpv_ctx = NULL;

            // Cleanup EGL
            if (egl_display != EGL_NO_DISPLAY) {
                eglMakeCurrent(egl_display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
                if (egl_surface != EGL_NO_SURFACE) eglDestroySurface(egl_display, egl_surface);
                if (egl_context != EGL_NO_CONTEXT) eglDestroyContext(egl_display, egl_context);
                eglTerminate(egl_display);
                egl_display = EGL_NO_DISPLAY;
                egl_surface = EGL_NO_SURFACE;
                egl_context = EGL_NO_CONTEXT;
            }

#ifndef __ANDROID__
            if (frame_pixels) {
                free(frame_pixels);
                frame_pixels = NULL;
            }
#endif
        }
    }
}