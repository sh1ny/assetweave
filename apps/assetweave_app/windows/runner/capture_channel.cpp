#include "capture_channel.h"

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <ole2.h>
#include <shlobj.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <cstdint>
#include <cwchar>
#include <optional>
#include <string>
#include <vector>

#include "utils.h"

namespace {
using Value = flutter::EncodableValue;
using List = flutter::EncodableList;
using Map = flutter::EncodableMap;
using Microsoft::WRL::ComPtr;

struct Files {
  List files;
  List skipped;

  void Add(const std::wstring& path) {
    const auto offset = path.find_last_of(L"\\/");
    const auto leaf = path.substr(offset == std::wstring::npos ? 0 : offset + 1);
    const auto name = Utf8FromUtf16(leaf.c_str());
    if (name.empty()) return;

    const auto dot = leaf.find_last_of(L'.');
    const auto ext = dot == std::wstring::npos ? L"" : leaf.c_str() + dot;
    if (_wcsicmp(ext, L".lnk") == 0 || _wcsicmp(ext, L".url") == 0) {
      skipped.emplace_back(name);
      return;
    }
    WIN32_FILE_ATTRIBUTE_DATA info{};
    bool known = false;
    if (path.size() >= 3 && path[1] == L':' && path[2] == L'\\' &&
        GetDriveTypeW(path.substr(0, 3).c_str()) != DRIVE_REMOTE) {
      const auto probe = L"\\\\?\\" + path;
      known = GetFileAttributesExW(probe.c_str(), GetFileExInfoStandard, &info) != 0;
    }
    if (known && (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) {
      skipped.emplace_back(name);
      return;
    }
    const auto encoded = Utf8FromUtf16(path.c_str());
    if (encoded.empty()) {
      skipped.emplace_back(name);
      return;
    }
    const int64_t size = (static_cast<int64_t>(info.nFileSizeHigh) << 32) |
                         info.nFileSizeLow;
    files.emplace_back(Map{{Value("name"), Value(name)},
                           {Value("path"), Value(encoded)},
                           {Value("size"), known ? Value(size) : Value()}});
  }

  Map Take() {
    return {{Value("files"), Value(std::move(files))},
            {Value("skipped"), Value(std::move(skipped))}};
  }
};

struct Region {
  std::string id;
  double left, top, right, bottom;
  bool accepted;

  bool Contains(double x, double y) const {
    return x >= left && y >= top && x < right && y < bottom;
  }
};

FORMATETC FileDropFormat() {
  return {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
}

std::optional<Files> FromDrop(IDataObject* data) {
  auto format = FileDropFormat();
  STGMEDIUM medium{};
  if (FAILED(data->GetData(&format, &medium))) return std::nullopt;
  const auto drop = reinterpret_cast<HDROP>(medium.hGlobal);
  Files result;
  const auto count = DragQueryFileW(drop, 0xffffffff, nullptr, 0);
  for (UINT index = 0; index < count; ++index) {
    const auto length = DragQueryFileW(drop, index, nullptr, 0);
    if (length == 0) continue;
    std::wstring path(length + 1, L'\0');
    const auto copied = DragQueryFileW(drop, index, path.data(), length + 1);
    if (copied != length) continue;
    path.resize(copied);
    result.Add(path);
  }
  ReleaseStgMedium(&medium);
  return result;
}

HRESULT PickFiles(HWND owner, const std::string& kind, Files& chosen) {
  ComPtr<IFileOpenDialog> dialog;
  HRESULT hr = CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(dialog.GetAddressOf()));
  if (FAILED(hr)) return hr;
  FILEOPENDIALOGOPTIONS options;
  if (FAILED(hr = dialog->GetOptions(&options))) return hr;
  const auto capture_options = FOS_ALLOWMULTISELECT | FOS_FORCEFILESYSTEM |
      FOS_FILEMUSTEXIST | FOS_PATHMUSTEXIST | FOS_NODEREFERENCELINKS |
      FOS_DONTADDTORECENT | FOS_NOCHANGEDIR;
  if (FAILED(hr = dialog->SetOptions(options | capture_options))) return hr;
  const COMDLG_FILTERSPEC all = {L"All files (*.*)", L"*.*"};
  const COMDLG_FILTERSPEC images[] = {{L"Image files (*.png;*.gif)", L"*.png;*.gif"}, all};
  const COMDLG_FILTERSPEC png = {L"PNG files (*.png)", L"*.png"};
  const COMDLG_FILTERSPEC gif = {L"GIF files (*.gif)", L"*.gif"};
  hr = kind == "detect" ? dialog->SetFileTypes(2, images)
       : dialog->SetFileTypes(1, kind == "png" ? &png : kind == "gif" ? &gif : &all);
  if (FAILED(hr)) return hr;
  if (FAILED(hr = dialog->Show(owner))) return hr;
  ComPtr<IShellItemArray> rows;
  if (FAILED(hr = dialog->GetResults(rows.GetAddressOf()))) return hr;
  DWORD count;
  if (FAILED(hr = rows->GetCount(&count))) return hr;
  for (DWORD i = 0; i < count; ++i) {
    ComPtr<IShellItem> item;
    if (FAILED(hr = rows->GetItemAt(i, item.GetAddressOf()))) return hr;
    PWSTR path = nullptr;
    if (FAILED(hr = item->GetDisplayName(SIGDN_FILESYSPATH, &path))) return hr;
    const std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> owned(path, CoTaskMemFree);
    chosen.Add(owned.get());
  }
  return S_OK;
}
}  // namespace

class CaptureChannel final : public IDropTarget {
 public:
  CaptureChannel(HWND owner, HWND view, flutter::BinaryMessenger* messenger)
      : owner_(owner), view_(view),
        channel_(messenger, "assetweave/capture", &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler([this](const auto& call, auto result) {
      if (call.method_name() == "pick") {
        Files chosen;
        const auto hr = PickFiles(owner_, std::get<std::string>(*call.arguments()), chosen);
        if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
          result->Success();
        } else if (SUCCEEDED(hr)) {
          result->Success(Value(chosen.Take()));
        } else {
          result->Error("file-picker", "AssetWeave could not open the file picker.");
        }
      } else if (call.method_name() == "regions") {
        SetRegions(std::get<Map>(*call.arguments()));
        result->Success();
      } else {
        result->NotImplemented();
      }
    });
    registered_ = SUCCEEDED(RegisterDragDrop(view_, this));
  }

  void Detach() {
    if (registered_) RevokeDragDrop(view_);
    channel_.SetMethodCallHandler(nullptr);
    Release();
  }

  STDMETHODIMP QueryInterface(REFIID iid, void** out) override {
    if (iid == IID_IUnknown || iid == IID_IDropTarget) {
      *out = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  STDMETHODIMP_(ULONG) AddRef() override { return ++refs_; }
  STDMETHODIMP_(ULONG) Release() override {
    const auto remaining = --refs_;
    if (!remaining) delete this;
    return remaining;
  }

  STDMETHODIMP DragEnter(IDataObject* data, DWORD keys, POINTL point,
                         DWORD* effect) override {
    auto format = FileDropFormat();
    dragging_files_ = data && data->QueryGetData(&format) == S_OK;
    return DragOver(keys, point, effect);
  }

  STDMETHODIMP DragOver(DWORD, POINTL point, DWORD* effect) override {
    const auto region = dragging_files_ ? At(point) : nullptr;
    Hover(region);
    *effect = CanCopy(region, *effect) ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }

  STDMETHODIMP DragLeave() override {
    dragging_files_ = false;
    Hover(nullptr);
    return S_OK;
  }

  STDMETHODIMP Drop(IDataObject* data, DWORD, POINTL point, DWORD* effect) override {
    const auto allowed = *effect;
    *effect = DROPEFFECT_NONE;
    const auto region = At(point);
    DragLeave();
    if (!data || !CanCopy(region, allowed)) return S_OK;
    // GetData can dispatch another message and replace regions_.
    const auto zone = region->id;
    auto selection = FromDrop(data);
    if (!selection) return S_OK;
    if (!selection->files.empty()) *effect = DROPEFFECT_COPY;
    auto message = selection->Take();
    message.emplace(Value("zone"), Value(zone));
    channel_.InvokeMethod("drop", std::make_unique<Value>(std::move(message)));
    return S_OK;
  }

 private:
  bool CanCopy(const Region* region, DWORD effects) const {
    return !blocked_ && region && region->accepted && (effects & DROPEFFECT_COPY);
  }

  void SetRegions(const Map& data) {
    blocked_ = std::get<bool>(data.at(Value("blocked")));
    const auto& rows = std::get<List>(data.at(Value("regions")));
    regions_.clear();
    regions_.reserve(rows.size());
    for (const auto& row : rows) {
      const auto& fields = std::get<Map>(row);
      regions_.push_back({std::get<std::string>(fields.at(Value("id"))),
                          std::get<double>(fields.at(Value("left"))),
                          std::get<double>(fields.at(Value("top"))),
                          std::get<double>(fields.at(Value("right"))),
                          std::get<double>(fields.at(Value("bottom"))),
                          std::get<bool>(fields.at(Value("accept")))});
    }
  }

  const Region* At(POINTL cursor) const {
    const auto dpi = GetDpiForWindow(view_);
    POINT point{cursor.x, cursor.y};
    if (!dpi || !ScreenToClient(view_, &point)) return nullptr;
    const double scale = 96.0 / dpi;
    const double x = point.x * scale;
    const double y = point.y * scale;
    for (const auto& region : regions_) {
      if (region.Contains(x, y)) return &region;
    }
    return nullptr;
  }

  void Hover(const Region* region) {
    if (region && hovered_ == region->id) return;
    if (!region && hovered_.empty()) return;
    if (region) {
      hovered_ = region->id;
      channel_.InvokeMethod("hover", std::make_unique<Value>(hovered_));
    } else {
      hovered_.clear();
      channel_.InvokeMethod("hover", nullptr);
    }
  }

  const HWND owner_;
  const HWND view_;
  flutter::MethodChannel<Value> channel_;
  std::vector<Region> regions_;
  std::string hovered_;
  ULONG refs_ = 1;
  bool blocked_ = false;
  bool dragging_files_ = false;
  bool registered_ = false;
};

void DeleteCaptureChannel::operator()(CaptureChannel* channel) const {
  channel->Detach();
}

OwnedCaptureChannel AttachCaptureChannel(HWND owner, HWND view,
                                        flutter::BinaryMessenger* messenger) {
  return OwnedCaptureChannel(new CaptureChannel(owner, view, messenger));
}
