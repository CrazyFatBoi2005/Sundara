cmake_minimum_required(VERSION 3.25)
project(Sundara VERSION 0.1.0 LANGUAGES C CXX OBJCXX)

if(NOT APPLE)
    message(FATAL_ERROR "The first Sundara preview uses macOS AVFoundation.")
endif()

include(FetchContent)
set(SMTG_ENABLE_VSTGUI_SUPPORT OFF CACHE BOOL "" FORCE)
set(SMTG_ENABLE_VST3_PLUGIN_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SMTG_ENABLE_VST3_HOSTING_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SMTG_ADD_VST3_UTILITIES ON CACHE BOOL "" FORCE)
set(SMTG_CREATE_PLUGIN_LINK OFF CACHE BOOL "" FORCE)
set(SMTG_RUN_VST_VALIDATOR OFF CACHE BOOL "" FORCE)
FetchContent_Declare(vst3sdk
    GIT_REPOSITORY https://github.com/steinbergmedia/vst3sdk.git
    GIT_TAG 3cdf9ca5d1f5b1b21e0a86832aa4abe55607bd96
    GIT_SUBMODULES base cmake pluginterfaces public.sdk
)
FetchContent_MakeAvailable(vst3sdk)
smtg_enable_vst3_sdk()

smtg_add_vst3plugin(Sundara
    src/plugin.cpp
    src/preview.mm
    ${vst3sdk_SOURCE_DIR}/public.sdk/source/vst/vstsinglecomponenteffect.cpp
)
target_compile_features(Sundara PRIVATE cxx_std_17)
set_target_properties(Sundara PROPERTIES OBJCXX_STANDARD 17)
target_compile_options(Sundara PRIVATE "$<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>")
target_link_libraries(Sundara PRIVATE sdk "-framework AppKit" "-framework AVFoundation"
    "-framework CoreMedia" "-framework QuartzCore" "-framework UniformTypeIdentifiers")
smtg_target_set_bundle(Sundara BUNDLE_IDENTIFIER com.sundara.preview COMPANY_NAME Sundara)
smtg_target_add_plugin_resources(Sundara RESOURCES
    "${vst3sdk_SOURCE_DIR}/LICENSE.txt"
    "${CMAKE_CURRENT_SOURCE_DIR}/LICENSE"
)

add_executable(SundaraTransportProbe EXCLUDE_FROM_ALL
    tools/transport-probe.mm
    ${vst3sdk_SOURCE_DIR}/public.sdk/source/common/memorystream.cpp
    ${vst3sdk_SOURCE_DIR}/public.sdk/source/vst/hosting/module_mac.mm
)
set_target_properties(SundaraTransportProbe PROPERTIES OBJCXX_STANDARD 17)
target_compile_options(SundaraTransportProbe PRIVATE "$<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>")
target_link_libraries(SundaraTransportProbe PRIVATE sdk_hosting
    "-framework AppKit" "-framework AVFoundation" "-framework CoreMedia" "-framework CoreVideo" "-framework QuartzCore")
