cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# C++/WinRT needs exceptions, which the standard settings turn off.
add_library(media_snapshot STATIC "media_snapshot.cpp")
target_compile_features(media_snapshot PRIVATE cxx_std_20)
target_compile_options(media_snapshot PRIVATE /EHsc)
target_compile_definitions(media_snapshot PRIVATE "NOMINMAX")
target_link_libraries(media_snapshot PRIVATE "windowsapp.lib")

# Thumbnails and folders for the video player; needs C++/WinRT helpers too.
add_library(player_bridge STATIC "player_bridge.cpp")
target_compile_features(player_bridge PRIVATE cxx_std_20)
target_compile_options(player_bridge PRIVATE /EHsc)
target_compile_definitions(player_bridge PRIVATE "NOMINMAX")
target_link_libraries(player_bridge PRIVATE "windowsapp.lib" "shell32.lib" "ole32.lib" "gdi32.lib" "windowscodecs.lib")

# Tradutor de legendas; o app o carrega pelo nome.
add_library(netme_translator SHARED "${CMAKE_SOURCE_DIR}/../native/translator/translator.cpp")
target_compile_features(netme_translator PRIVATE cxx_std_17)
target_compile_options(netme_translator PRIVATE /EHsc /fp:fast /utf-8 "$<$<NOT:$<CONFIG:Debug>>:/O2>")
add_dependencies(${BINARY_NAME} netme_translator)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib" media_snapshot player_bridge)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
