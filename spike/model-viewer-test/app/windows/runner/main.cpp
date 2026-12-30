#include <windows.h>
#include <dxgi.h>
#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <wrl.h>
#include <filesystem>
#include <cstdio>

void startWeb(HWND window, const std::filesystem::path& home);
void stopWeb();

static HWND child;
static LRESULT CALLBACK process(HWND w, UINT msg, WPARAM a, LPARAM b) {
  if (msg == WM_ACTIVATE && child) {
    if (LOWORD(a) != WA_INACTIVE) SetFocus(child);
    return 0;
  }
  if (msg == WM_DESTROY) {
    PostQuitMessage(0);
    return 0;
  }
  return DefWindowProc(w, msg, a, b);
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR args, int) {
  SetErrorMode(SEM_NOGPFAULTERRORBOX | SEM_FAILCRITICALERRORS);
  if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return 1;
  wchar_t file[32768];
  GetModuleFileName(nullptr, file, ARRAYSIZE(file));
  auto home = std::filesystem::path(file).parent_path();
  WNDCLASS wc{};
  wc.hInstance = instance;
  wc.lpfnWndProc = process;
  wc.lpszClassName = L"ViewerTest";
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  RegisterClass(&wc);
  DWORD style = WS_CAPTION | WS_SYSMENU | WS_CLIPCHILDREN;
  RECT r{0, 0, 1280, 720};
  AdjustWindowRectExForDpi(&r, style, FALSE, 0, GetDpiForSystem());
  const bool web = wcscmp(args, L"--web") == 0;
  HWND w = CreateWindowEx(WS_EX_TOPMOST, wc.lpszClassName, web ? L"three.js" : L"flutter_scene",
      style, CW_USEDEFAULT, CW_USEDEFAULT, r.right-r.left, r.bottom-r.top,
      nullptr, nullptr, instance, nullptr);
  if (!w) return 2;
  std::unique_ptr<flutter::FlutterViewController> view;
  if (web) {
    startWeb(w, home);
  } else {
    flutter::DartProject project((home / L"data").wstring());
    project.set_enable_flutter_gpu(true);
    view = std::make_unique<flutter::FlutterViewController>(1280, 720, project);
    if (!view->engine() || !view->view()) return 3;
    child = view->view()->GetNativeWindow();
    SetParent(child, w);
    MoveWindow(child, 0, 0, 1280, 720, TRUE);
    SetFocus(child);
    Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
    DXGI_ADAPTER_DESC desc{};
    if (view->engine()->GetGraphicsAdapter(&adapter) && SUCCEEDED(adapter->GetDesc(&desc)))
      fprintf(stderr, "Adapter: %ls\n", desc.Description);
    else fprintf(stderr, "Adapter: unknown\n");
    view->ForceRedraw();
  }
  ShowWindow(w, SW_SHOW);
  MSG msg{};
  while (GetMessage(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessage(&msg);
  }
  if (web) stopWeb();
  view.reset();
  CoUninitialize();
  return static_cast<int>(msg.wParam);
}
