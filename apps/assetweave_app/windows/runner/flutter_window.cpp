#include "flutter_window.h"

#include <dxgi1_4.h>
#include <psapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <wrl/client.h>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  if (::GetEnvironmentVariableW(L"ASSETWEAVE_MODEL_PROOF", nullptr, 0)) {
    auto* engine = flutter_controller_->engine();
    flutter::MethodChannel<> channel(
        engine->messenger(), "assetweave/smoke",
        &flutter::StandardMethodCodec::GetInstance());
    channel.SetMethodCallHandler([engine](const auto& call, auto result) {
      Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
      Microsoft::WRL::ComPtr<IDXGIAdapter1> details;
      DXGI_ADAPTER_DESC1 desc{};
      if (!engine->GetGraphicsAdapter(adapter.GetAddressOf()) ||
          FAILED(adapter.As(&details)) || FAILED(details->GetDesc1(&desc))) {
        result->Error("adapter", "Cannot identify the rendering device.");
        return;
      }
      const bool software = (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) != 0;
      if (call.method_name() == "device") {
        using Value = flutter::EncodableValue;
        flutter::EncodableMap device{
            {Value("name"), Value(Utf8FromUtf16(desc.Description))},
            {Value("vendor"), Value(static_cast<int64_t>(desc.VendorId))},
            {Value("device"), Value(static_cast<int64_t>(desc.DeviceId))},
            {Value("dedicatedBytes"),
             Value(static_cast<int64_t>(desc.DedicatedVideoMemory))},
            {Value("softwareFlag"), Value(software)},
            {Value("priorityClass"),
             Value(static_cast<int64_t>(GetPriorityClass(GetCurrentProcess())))}};
        result->Success(Value(device));
        return;
      }
      if (call.method_name() == "memory") {
        flutter::EncodableMap sample;
        PROCESS_MEMORY_COUNTERS_EX memory{};
        if (GetProcessMemoryInfo(GetCurrentProcess(),
                                 reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&memory),
                                 sizeof(memory))) {
          sample[flutter::EncodableValue("private")] =
              flutter::EncodableValue(static_cast<int64_t>(memory.PrivateUsage));
          sample[flutter::EncodableValue("peakPrivate")] =
              flutter::EncodableValue(static_cast<int64_t>(memory.PeakPagefileUsage));
        }
        Microsoft::WRL::ComPtr<IDXGIAdapter3> device;
        if (!software && SUCCEEDED(adapter.As(&device))) {
          for (auto group : {DXGI_MEMORY_SEGMENT_GROUP_LOCAL,
                             DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL}) {
            DXGI_QUERY_VIDEO_MEMORY_INFO info{};
            if (SUCCEEDED(device->QueryVideoMemoryInfo(0, group, &info))) {
              const auto name = group == DXGI_MEMORY_SEGMENT_GROUP_LOCAL
                                    ? "localGpu" : "nonLocalGpu";
              sample[flutter::EncodableValue(name)] =
                  flutter::EncodableValue(static_cast<int64_t>(info.CurrentUsage));
            }
          }
        }
        result->Success(flutter::EncodableValue(sample));
        return;
      }
      result->NotImplemented();
    });
  }
  const HWND view = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(view);
  capture_channel_ = AttachCaptureChannel(GetHandle(), view,
                                          flutter_controller_->engine()->messenger());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  capture_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
