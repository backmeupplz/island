cmake_minimum_required(VERSION 3.10)

set(PROJECT_NAME "island_tunnel")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "island_tunnel_plugin")

find_package(PkgConfig REQUIRED)
pkg_check_modules(SCANNER REQUIRED IMPORTED_TARGET gstreamer-1.0 gstreamer-app-1.0 gstreamer-video-1.0 zbar)

add_library(${PLUGIN_NAME} SHARED "island_tunnel_plugin.cc" "network.cc" "scanner.cc")
apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)
target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter)
target_link_libraries(${PLUGIN_NAME} PRIVATE PkgConfig::GTK)
target_link_libraries(${PLUGIN_NAME} PRIVATE PkgConfig::SCANNER)

set(island_tunnel_bundled_libraries "" PARENT_SCOPE)
