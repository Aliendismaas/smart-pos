#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // One Trezora at a time: two would overwrite each other's data. Opening
  // it again brings the first one to the front. A debug or profile build
  // with TREZORA_DATA (tests) has other data, so it may run beside it.
#ifdef TREZORA_TEST_BUILD
  const bool other_data =
      ::GetEnvironmentVariableW(L"TREZORA_DATA", nullptr, 0) > 0;
#else
  const bool other_data = false;
#endif
  HANDLE only_one = nullptr;
  if (!other_data) {
    only_one = ::CreateMutexW(nullptr, FALSE, L"Local\\TrezoraIsOpen");
    if (only_one != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
      HWND open = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Trezora");
      if (open != nullptr) {
        if (::IsIconic(open)) {
          ::ShowWindow(open, SW_RESTORE);
        }
        ::SetForegroundWindow(open);
      }
      return EXIT_SUCCESS;
    }
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  // In the middle of the screen, and never bigger than it.
  RECT area;
  ::SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
  const double scale = ::GetDpiForSystem() / 96.0;
  const int screen_w = static_cast<int>((area.right - area.left) / scale);
  const int screen_h = static_cast<int>((area.bottom - area.top) / scale);
  const int width = screen_w < 1360 ? screen_w : 1360;
  const int height = screen_h < 820 ? screen_h : 820;
  Win32Window::Point origin((screen_w - width) / 2, (screen_h - height) / 2);
  Win32Window::Size size(width, height);
  if (!window.Create(L"Trezora", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (only_one != nullptr) {
    ::CloseHandle(only_one);
  }
  return EXIT_SUCCESS;
}
