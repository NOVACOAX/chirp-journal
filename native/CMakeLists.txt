cmake_minimum_required(VERSION 3.22)
project(chirp_ai C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# llama.cpp: library only, CPU only, nothing that can touch the network.
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_COMMON OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_APP OFF CACHE BOOL "" FORCE)
set(LLAMA_SUBPROCESS OFF CACHE BOOL "" FORCE)
set(LLAMA_CURL OFF CACHE BOOL "" FORCE)
set(LLAMA_OPENSSL OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_METAL OFF CACHE BOOL "" FORCE)
set(GGML_VULKAN OFF CACHE BOOL "" FORCE)
set(GGML_BLAS OFF CACHE BOOL "" FORCE)
if(ANDROID)
  # Dot-product instructions (ARMv8.2): every phone the AI tiers allow has
  # them; the device check refuses phones without asimddp.
  set(GGML_CPU_ARM_ARCH "armv8.2-a+dotprod+fp16" CACHE STRING "" FORCE)
endif()
# Gradle's debug variant builds with -O0, which makes the models unusably
# slow: always optimize.
add_compile_options(-O3 -DNDEBUG)
add_subdirectory(llama.cpp EXCLUDE_FROM_ALL)

if(ANDROID)
  set(CACTUS_LIB ${CMAKE_CURRENT_SOURCE_DIR}/cactus/android-arm64/libcactus.a)
elseif(CHIRP_IOS_SIMULATOR)
  set(CACTUS_LIB ${CMAKE_CURRENT_SOURCE_DIR}/cactus/ios-sim-arm64/libcactus.a)
else()
  set(CACTUS_LIB ${CMAKE_CURRENT_SOURCE_DIR}/cactus/ios-arm64/libcactus.a)
endif()

add_library(chirp_ai SHARED chirp_ai.cpp)
if(APPLE)
  # iOS: a dynamic framework, wrapped in an xcframework by
  # scripts/build_ios_ai.sh and linked through ios/ChirpAI.podspec.
  set_target_properties(chirp_ai PROPERTIES
    FRAMEWORK TRUE
    OUTPUT_NAME ChirpAI
    MACOSX_FRAMEWORK_IDENTIFIER com.magpiethebrand.chirpai
    MACOSX_FRAMEWORK_BUNDLE_VERSION 1
    MACOSX_FRAMEWORK_SHORT_VERSION_STRING 1.0
    XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED NO)
  target_link_options(chirp_ai PRIVATE -Wl,-dead_strip)
endif()
target_include_directories(chirp_ai PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}
  ${CMAKE_CURRENT_SOURCE_DIR}/cactus)
target_link_libraries(chirp_ai PRIVATE llama ${CACTUS_LIB})
if(ANDROID)
  target_link_libraries(chirp_ai PRIVATE log)
  target_link_options(chirp_ai PRIVATE -Wl,--gc-sections -Wl,-z,max-page-size=16384)
endif()
