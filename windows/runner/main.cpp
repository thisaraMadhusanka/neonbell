#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <iostream>

#include "flutter_window.h"
#include "app_identity.h"
#include "utils.h"
#include "runtime_initialization.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach the debug console when available.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM and WinRT for desktop plugins and SMTC.
  const RuntimeInitialization runtime;
  if (FAILED(runtime.result())) {
    std::cerr << "Windows Runtime initialization failed: 0x" << std::hex
              << static_cast<unsigned long>(runtime.result()) << std::dec << '\n';
  }
  ConfigureAppIdentity();

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  // Default size like the reference screenshot; user can scale up.
  // Size/origin are logical px (Create DPI-scales them), so centre
  // using the system DPI.
  const double scale = GetDpiForSystem() / 96.0;
  const int screen_w = static_cast<int>(GetSystemMetrics(SM_CXSCREEN) / scale);
  const int screen_h = static_cast<int>(GetSystemMetrics(SM_CYSCREEN) / scale);
  Win32Window::Size size(1100, 700);
  Win32Window::Point origin((screen_w - size.width) / 2 > 0
                                ? (screen_w - size.width) / 2
                                : 10,
                            (screen_h - size.height) / 2 > 0
                                ? (screen_h - size.height) / 2
                                : 10);
  if (!window.Create(L"NEONBELL", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  return EXIT_SUCCESS;
}
