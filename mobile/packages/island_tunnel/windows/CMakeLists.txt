cmake_minimum_required(VERSION 3.14)

set(PROJECT_NAME "island_tunnel")
project(${PROJECT_NAME} LANGUAGES CXX)

cmake_policy(VERSION 3.14...3.25)

set(PLUGIN_NAME "island_tunnel_plugin")

add_library(${PLUGIN_NAME} SHARED
  "island_tunnel_plugin.cpp"
  "clipboard.cpp"
  "helper.cpp"
  "loop.cpp"
  "network.cpp"
)
apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL NOMINMAX WIN32_LEAN_AND_MEAN)
target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter flutter_wrapper_plugin advapi32 iphlpapi ws2_32)

set(island_tunnel_bundled_libraries "" PARENT_SCOPE)
