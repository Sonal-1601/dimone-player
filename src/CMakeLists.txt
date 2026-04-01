# ============================================================================
# VCore Engine - Production-Grade CMakeLists.txt
# ============================================================================

cmake_minimum_required(VERSION 3.10)

project(vcore_library VERSION 0.0.1 LANGUAGES CXX)

# ============================================================================
# Step 1: Our native library
# ============================================================================
add_library(vcore SHARED
  vcore_engine.cpp
)

# ============================================================================
# Step 2: Import pre-built libmpv
# ============================================================================
add_library(mpv SHARED IMPORTED)
set_target_properties(mpv PROPERTIES
  IMPORTED_LOCATION ${CMAKE_CURRENT_SOURCE_DIR}/../android/libs/${ANDROID_ABI}/libmpv.so
)

# ============================================================================
# Step 3: Import pre-built mediakitandroidhelper
# ============================================================================
add_library(mediakitandroidhelper SHARED IMPORTED)
set_target_properties(mediakitandroidhelper PROPERTIES
  IMPORTED_LOCATION ${CMAKE_CURRENT_SOURCE_DIR}/../android/libs/${ANDROID_ABI}/libmediakitandroidhelper.so
)

# ============================================================================
# Step 4: Header include path
# ============================================================================
target_include_directories(vcore PRIVATE
  ${CMAKE_CURRENT_SOURCE_DIR}/include
)

# ============================================================================
# Step 5: Link libraries
# ============================================================================
#   - mpv:                     The video engine
#   - mediakitandroidhelper:   Android media helper
#   - log:                     Logcat logging
#   - android:                 ANativeWindow API
target_link_libraries(vcore PRIVATE
  mpv
  mediakitandroidhelper
  log
  android
  EGL
  GLESv3
)

# ============================================================================
# Step 6: Library properties
# ============================================================================
set_target_properties(vcore PROPERTIES
  PUBLIC_HEADER vcore_engine.h
  VERSION ${PROJECT_VERSION}
  SOVERSION 1
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON
)