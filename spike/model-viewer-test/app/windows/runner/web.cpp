#include <windows.h>
#include <wrl.h>
#include <WebView2.h>
#include <filesystem>
#include <fstream>
#include <string>

using namespace Microsoft::WRL;
namespace path = std::filesystem;
static ComPtr<ICoreWebView2Environment12> env;
static ComPtr<ICoreWebView2Controller> controller;
static ComPtr<ICoreWebView2_22> page;
static path::path root;
static HWND window;

// A missing veto, filter or shared buffer stops the process. Do not navigate
// with partial settings or allow exceptions across COM callbacks.
static void check(HRESULT hr) {
  if (FAILED(hr)) {
    fprintf(stderr, "WebView2 error %08lx\n", hr);
    fflush(stderr);
    ExitProcess(4);
  }
}
static std::wstring read(const path::path& file) {
  std::ifstream in(file, std::ios::binary);
  std::string bytes((std::istreambuf_iterator<char>(in)), {});
  int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, bytes.c_str(), -1, nullptr, 0);
  if (!count || bytes.empty()) check(E_FAIL);
  std::wstring value(count, 0);
  MultiByteToWideChar(CP_UTF8, 0, bytes.c_str(), -1, value.data(), count);
  value.pop_back();
  return value;
}
static void transfer(const path::path& file, LPCWSTR metadata) {
  std::ifstream in(file, std::ios::binary | std::ios::ate);
  auto n = static_cast<std::streamoff>(in.tellg());
  if (n <= 0) check(E_FAIL);
  ComPtr<ICoreWebView2SharedBuffer> buffer;
  check(env->CreateSharedBuffer(n, &buffer));
  BYTE* bytes;
  check(buffer->get_Buffer(&bytes));
  if (!in.seekg(0).read(reinterpret_cast<char*>(bytes), n)) check(E_FAIL);
  check(page->PostSharedBufferToScript(buffer.Get(), COREWEBVIEW2_SHARED_BUFFER_ACCESS_READ_ONLY, metadata));
  check(buffer->Close());
}
static void CALLBACK request(HWND, UINT, UINT_PTR, DWORD) {
  if (!path::exists(L"request.json")) return;
  auto q = read(L"request.json");
  DeleteFile(L"request.json");
  if (q.find(L"\"op\":\"open\"") != std::wstring::npos)
    transfer(read(L"selected.txt"), q.c_str());
  else check(page->PostWebMessageAsJson(q.c_str()));
}
static HRESULT receive(ICoreWebView2*, ICoreWebView2WebMessageReceivedEventArgs* args) {
  LPWSTR raw = nullptr;
  check(args->get_WebMessageAsJson(&raw));
  if (!wcscmp(raw, L"\"ready\"")) {
    transfer(root / L"data/flutter_assets/studio.exr", LR"({"op":"light"})");
    SetTimer(window, 1, 25, request);
  } else if (!wcscmp(raw, L"\"quit\"")) {
    PostMessage(window, WM_CLOSE, 0, 0);
  } else {
    int n = WideCharToMultiByte(CP_UTF8, 0, raw, -1, nullptr, 0, nullptr, nullptr);
    std::string json(n, 0);
    WideCharToMultiByte(CP_UTF8, 0, raw, -1, json.data(), n, nullptr, nullptr);
    std::ofstream("reply.tmp", std::ios::binary).write(json.data(), n-1);
    if (!MoveFile(L"reply.tmp", L"reply.json")) check(E_FAIL);
  }
  CoTaskMemFree(raw);
  return S_OK;
}
static HRESULT block(ICoreWebView2*, ICoreWebView2WebResourceRequestedEventArgs* args) {
  ComPtr<ICoreWebView2WebResourceRequest> req;
  check(args->get_Request(&req));
  LPWSTR uri;
  check(req->get_Uri(&uri));
  bool blob = wcsncmp(uri, L"blob:", 5) == 0;
  CoTaskMemFree(uri);
  if (blob) return S_OK;
  ComPtr<ICoreWebView2WebResourceResponse> response;
  check(env->CreateWebResourceResponse(nullptr, 403, L"Forbidden", L"", &response));
  check(args->put_Response(response.Get()));
  return S_OK;
}
static HRESULT deny(ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) {
  check(args->put_Cancel(TRUE));
  LPWSTR uri;
  check(args->get_Uri(&uri));
  if (!wcscmp(uri, L"https://navigation.invalid/")) std::ofstream("navigation.denied") << "Denied navigation probe";
  CoTaskMemFree(uri);
  return S_OK;
}
static HRESULT setup(HRESULT hr, ICoreWebView2Controller* host) {
  check(hr);
  controller = host;
  ComPtr<ICoreWebView2> base;
  check(host->get_CoreWebView2(&base));
  check(base.As(&page));
  check(host->put_Bounds(RECT{0,0,1280,720}));
  ComPtr<ICoreWebView2Settings> settings;
  check(page->get_Settings(&settings));
  check(settings->put_AreDevToolsEnabled(FALSE));
  check(settings->put_AreDefaultContextMenusEnabled(FALSE));
  check(settings->put_AreHostObjectsAllowed(FALSE));
  EventRegistrationToken token{};
  check(page->add_NavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>(
    [](ICoreWebView2* sender, ICoreWebView2NavigationStartingEventArgs* args)->HRESULT {
      static bool first = true;
      if (!first) return deny(sender, args);
      first = false;
      return S_OK;
    }).Get(), &token));
  check(page->add_FrameNavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>(deny).Get(), &token));
  check(page->add_NewWindowRequested(Callback<ICoreWebView2NewWindowRequestedEventHandler>(
    [](ICoreWebView2*, ICoreWebView2NewWindowRequestedEventArgs* a){return a->put_Handled(TRUE);}).Get(), &token));
  check(page->add_WebResourceRequested(Callback<ICoreWebView2WebResourceRequestedEventHandler>(block).Get(), &token));
  check(page->AddWebResourceRequestedFilterWithRequestSourceKinds(L"*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL,
      COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL));
  check(page->add_WebMessageReceived(Callback<ICoreWebView2WebMessageReceivedEventHandler>(receive).Get(), &token));
  check(page->NavigateToString(read(root / L"viewer.html").c_str()));
  return S_OK;
}
void startWeb(HWND w, const path::path& home) {
  window = w;
  root = home;
  check(CreateCoreWebView2EnvironmentWithOptions(nullptr, path::absolute(L"profile").c_str(), nullptr,
    Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
      [](HRESULT hr, ICoreWebView2Environment* value)->HRESULT {
        check(hr);
        check(value->QueryInterface(IID_PPV_ARGS(&env)));
        LPWSTR version;
        check(env->get_BrowserVersionString(&version));
        fprintf(stderr, "WebView2 %ls\n", version);
        CoTaskMemFree(version);
        check(env->CreateCoreWebView2Controller(window,
          Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(setup).Get()));
        return S_OK;
      }).Get()));
}
void stopWeb() {
  if (controller) controller->Close();
  page.Reset();controller.Reset();env.Reset();
}
