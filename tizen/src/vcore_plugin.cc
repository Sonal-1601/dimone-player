#include "vcore_plugin.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_manager.h>
#include <flutter/standard_method_codec.h>
#include <flutter/texture_registrar.h>

#include <memory>
#include <string>

// Extern functions from vcore_engine.cpp
extern "C" {
    void set_frame_available_callback(void (*callback)());
    const uint8_t* get_current_frame_pixels();
}

class VcorePlugin : public flutter::Plugin {
 public:
  static VcorePlugin* instance;
  static void RegisterWithRegistrar(flutter::PluginRegistrar *registrar) {
    auto channel =
        std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            registrar->messenger(), "vcore",
            &flutter::StandardMethodCodec::GetInstance());

    auto plugin = std::make_unique<VcorePlugin>(registrar->texture_registrar());

    channel->SetMethodCallHandler(
        [plugin_pointer = plugin.get()](const auto &call, auto result) {
          plugin_pointer->HandleMethodCall(call, std::move(result));
        });

    instance = plugin.get();
    registrar->AddPlugin(std::move(plugin));
  }

  VcorePlugin(flutter::TextureRegistrar *texture_registrar)
      : texture_registrar_(texture_registrar), texture_(nullptr), texture_id_(-1) {}

  virtual ~VcorePlugin() {
      if (texture_id_ != -1) {
          texture_registrar_->UnregisterTexture(texture_id_);
      }
      instance = nullptr;
  }

  void OnFrameAvailable() {
      if (texture_id_ != -1) {
          texture_registrar_->MarkTextureFrameAvailable(texture_id_);
      }
  }

 private:
  void HandleMethodCall(const flutter::MethodCall<flutter::EncodableValue> &call,
                        std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    if (call.method_name() == "getPlatformVersion") {
      result->Success(flutter::EncodableValue("Tizen"));
    } else if (call.method_name() == "createTexture") {
      if (texture_id_ == -1) {
          texture_ = std::make_unique<flutter::TextureVariant>(
              flutter::PixelBufferTexture([this](size_t width, size_t height) -> const FlutterDesktopPixelBuffer* {
                  return this->CopyPixelBuffer(width, height);
              }));
          texture_id_ = texture_registrar_->RegisterTexture(texture_.get());
          
          set_frame_available_callback([]() {
              if (VcorePlugin::instance) {
                  VcorePlugin::instance->OnFrameAvailable();
              }
          });
      }
      result->Success(flutter::EncodableValue(texture_id_));
    } else if (call.method_name() == "detachSurface") {
      if (texture_id_ != -1) {
          texture_registrar_->UnregisterTexture(texture_id_);
          texture_id_ = -1;
          texture_.reset();
      }
      set_frame_available_callback(nullptr);
      result->Success();
    } else {
      result->NotImplemented();
    }
  }

  const FlutterDesktopPixelBuffer* CopyPixelBuffer(size_t width, size_t height) {
      pixel_buffer_.buffer = get_current_frame_pixels();
      pixel_buffer_.width = 1920;
      pixel_buffer_.height = 1080;
      // libmpv renders bottom-up when reading from glReadPixels unless FBO layout is flipped.
      // EGL contexts usually render bottom-up.
      return &pixel_buffer_;
  }

  flutter::TextureRegistrar *texture_registrar_;
  std::unique_ptr<flutter::TextureVariant> texture_;
  int64_t texture_id_;
  FlutterDesktopPixelBuffer pixel_buffer_ = {};
};

VcorePlugin* VcorePlugin::instance = nullptr;

void VcorePluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  VcorePlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrar>(registrar));
}
