#include "flutter_window.h"

#include <appmodel.h>
#include <shellapi.h>
#include <softpub.h>
#include <wintrust.h>

#include <optional>
#include <string>
#include <variant>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {

bool VerifyAuthenticodeSignature(const std::wstring& path) {
  if (path.empty()) {
    return false;
  }
  const DWORD attributes = GetFileAttributesW(path.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES ||
      (attributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    return false;
  }
  WINTRUST_FILE_INFO file_info{};
  file_info.cbStruct = sizeof(WINTRUST_FILE_INFO);
  file_info.pcwszFilePath = path.c_str();

  WINTRUST_DATA trust_data{};
  trust_data.cbStruct = sizeof(WINTRUST_DATA);
  trust_data.dwUIChoice = WTD_UI_NONE;
  trust_data.fdwRevocationChecks = WTD_REVOKE_NONE;
  trust_data.dwUnionChoice = WTD_CHOICE_FILE;
  trust_data.pFile = &file_info;
  trust_data.dwStateAction = WTD_STATEACTION_VERIFY;
  trust_data.dwProvFlags = WTD_CACHE_ONLY_URL_RETRIEVAL;

  GUID action = WINTRUST_ACTION_GENERIC_VERIFY_V2;
  const LONG status = WinVerifyTrust(nullptr, &action, &trust_data);
  trust_data.dwStateAction = WTD_STATEACTION_CLOSE;
  WinVerifyTrust(nullptr, &action, &trust_data);
  return status == ERROR_SUCCESS;
}

std::string GetPackageFullNameUtf8() {
  UINT32 length = 0;
  LONG result = GetCurrentPackageFullName(&length, nullptr);
  if (result != ERROR_INSUFFICIENT_BUFFER || length == 0) {
    return std::string();
  }
  std::wstring package_full_name(length, L'\0');
  result = GetCurrentPackageFullName(&length, package_full_name.data());
  if (result != ERROR_SUCCESS) {
    return std::string();
  }
  package_full_name.resize(wcsnlen(package_full_name.c_str(), length));
  return Utf8FromUtf16(package_full_name.c_str());
}

bool OpenExternalUrl(const std::wstring& url) {
  if (url.empty()) {
    return false;
  }
  if (_wcsnicmp(url.c_str(), L"https://", 8) != 0 &&
      _wcsnicmp(url.c_str(), L"http://", 7) != 0) {
    return false;
  }
  const HINSTANCE result = ShellExecuteW(nullptr, L"open", url.c_str(),
                                         nullptr, nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(result) > 32;
}

}  // namespace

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
  platform_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.latch.latch/windows_platform",
          &flutter::StandardMethodCodec::GetInstance());
  platform_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        const auto* argument = std::get_if<std::string>(call.arguments());
        if (argument == nullptr) {
          result->Error("INVALID_ARGUMENT", "Expected a string argument");
          return;
        }
        const std::wstring value = Utf16FromUtf8(*argument);
        if (call.method_name() == "verifyAuthenticode") {
          result->Success(
              flutter::EncodableValue(VerifyAuthenticodeSignature(value)));
        } else if (call.method_name() == "openUrl") {
          result->Success(flutter::EncodableValue(OpenExternalUrl(value)));
        } else if (call.method_name() == "getPackageFullName") {
          result->Success(flutter::EncodableValue(GetPackageFullNameUtf8()));
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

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
  if (platform_channel_) {
    platform_channel_->SetMethodCallHandler(nullptr);
    platform_channel_ = nullptr;
  }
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
