cmake_minimum_required(VERSION 3.10)
project(vcore_plugin CXX C)

set(PLUGIN_NAME "vcore_plugin")

add_library(${PLUGIN_NAME} SHARED
  "src/vcore_plugin.cc"
  "../src/vcore_engine.cpp"
)

set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON
  C_STANDARD 99
  POSITION_INDEPENDENT_CODE ON
)

target_compile_definitions(${PLUGIN_NAME} PRIVATE
  FLUTTER_PLUGIN_IMPL
)

# Include directories
target_include_directories(${PLUGIN_NAME} PRIVATE
  "../src"
)

# Tizen libraries
find_package(PkgConfig REQUIRED)
pkg_check_modules(egl egl REQUIRED)
pkg_check_modules(gl gl REQUIRED)
pkg_check_modules(mpv mpv REQUIRED)

target_link_libraries(${PLUGIN_NAME} PRIVATE
  ${egl_LIBRARIES}
  ${gl_LIBRARIES}
  ${mpv_LIBRARIES}
)

target_include_directories(${PLUGIN_NAME} PRIVATE
  ${egl_INCLUDE_DIRS}
  ${gl_INCLUDE_DIRS}
  ${mpv_INCLUDE_DIRS}
)
