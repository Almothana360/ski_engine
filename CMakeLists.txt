cmake_minimum_required(VERSION 3.20)

# Ensures older third-party CMakeLists (e.g., ENet) configure cleanly on CMake 4.x+
set(CMAKE_POLICY_VERSION_MINIMUM 3.5 CACHE STRING "" FORCE)

project(ski_engine VERSION 0.1.0 LANGUAGES C CXX)

# Default to RelWithDebInfo on single-config generators (Ninja / MinGW Makefiles)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "Build type" FORCE)
endif()

# Pure C99 for the engine core; C++17 strictly for the Jolt Physics adapter
set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Static linking keeps ski.exe self-contained
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)

# Build & shipping toggles
option(SKI_ENABLE_NET   "Fetch and link ENet for online multiplayer" OFF)
option(SKI_SHIPPING     "Shipping build: disables dev hot-reload watcher and debug hotkeys" OFF)
option(SKI_HIDE_CONSOLE "Windows: hide the console window on launch (GUI subsystem)" OFF)
option(SKI_STATIC_MINGW "MinGW: statically link libgcc, libstdc++, and winpthread (zero DLLs)" ON)

include(FetchContent)

# -----------------------------------------------------------------------------
# 1. raylib 5.5
# -----------------------------------------------------------------------------
set(BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(BUILD_GAMES    OFF CACHE BOOL "" FORCE)

FetchContent_Declare(
        raylib
        GIT_REPOSITORY https://github.com/raysan5/raylib.git
        GIT_TAG        5.5
        GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(raylib)

# -----------------------------------------------------------------------------
# 2. Lua 5.4.8 (compiled directly as a static C99 library)
# -----------------------------------------------------------------------------
FetchContent_Declare(
        lua
        GIT_REPOSITORY https://github.com/lua/lua.git
        GIT_TAG        v5.4.8
        GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(lua)

set(LUA_SOURCES
        # Core VM
        ${lua_SOURCE_DIR}/lapi.c
        ${lua_SOURCE_DIR}/lcode.c
        ${lua_SOURCE_DIR}/lctype.c
        ${lua_SOURCE_DIR}/ldebug.c
        ${lua_SOURCE_DIR}/ldo.c
        ${lua_SOURCE_DIR}/ldump.c
        ${lua_SOURCE_DIR}/lfunc.c
        ${lua_SOURCE_DIR}/lgc.c
        ${lua_SOURCE_DIR}/llex.c
        ${lua_SOURCE_DIR}/lmem.c
        ${lua_SOURCE_DIR}/lobject.c
        ${lua_SOURCE_DIR}/lopcodes.c
        ${lua_SOURCE_DIR}/lparser.c
        ${lua_SOURCE_DIR}/lstate.c
        ${lua_SOURCE_DIR}/lstring.c
        ${lua_SOURCE_DIR}/ltable.c
        ${lua_SOURCE_DIR}/ltm.c
        ${lua_SOURCE_DIR}/lundump.c
        ${lua_SOURCE_DIR}/lvm.c
        ${lua_SOURCE_DIR}/lzio.c
        # Standard Libraries
        ${lua_SOURCE_DIR}/lauxlib.c
        ${lua_SOURCE_DIR}/lbaselib.c
        ${lua_SOURCE_DIR}/lcorolib.c
        ${lua_SOURCE_DIR}/ldblib.c
        ${lua_SOURCE_DIR}/liolib.c
        ${lua_SOURCE_DIR}/lmathlib.c
        ${lua_SOURCE_DIR}/loadlib.c
        ${lua_SOURCE_DIR}/loslib.c
        ${lua_SOURCE_DIR}/lstrlib.c
        ${lua_SOURCE_DIR}/ltablib.c
        ${lua_SOURCE_DIR}/lutf8lib.c
        ${lua_SOURCE_DIR}/linit.c
)

add_library(lua54 STATIC ${LUA_SOURCES})
target_include_directories(lua54 PUBLIC ${lua_SOURCE_DIR})
if(UNIX AND NOT APPLE)
    target_link_libraries(lua54 PUBLIC m)
endif()

# -----------------------------------------------------------------------------
# 3. Jolt Physics v5.5.0 (CMake project lives in Build/)
# -----------------------------------------------------------------------------
set(TARGET_UNIT_TESTS                   OFF CACHE BOOL "" FORCE)
set(TARGET_HELLO_WORLD                  OFF CACHE BOOL "" FORCE)
set(TARGET_PERFORMANCE_TEST             OFF CACHE BOOL "" FORCE)
set(TARGET_SAMPLES                      OFF CACHE BOOL "" FORCE)
set(TARGET_VIEWER                       OFF CACHE BOOL "" FORCE)
set(USE_STATIC_MSVC_RUNTIME_LIBRARY     OFF CACHE BOOL "" FORCE)
set(OVERRIDE_CXX_FLAGS                  OFF CACHE BOOL "" FORCE)
set(INTERPROCEDURAL_OPTIMIZATION        OFF CACHE BOOL "" FORCE)
set(CPP_EXCEPTIONS_ENABLED              OFF CACHE BOOL "" FORCE)
set(CPP_RTTI_ENABLED                    OFF CACHE BOOL "" FORCE)
set(FLOATING_POINT_EXCEPTIONS_ENABLED   OFF CACHE BOOL "" FORCE)
set(DEBUG_RENDERER_IN_DEBUG_AND_RELEASE OFF CACHE BOOL "" FORCE)
set(PROFILER_IN_DEBUG_AND_RELEASE       OFF CACHE BOOL "" FORCE)
set(OBJECT_STREAM                       OFF CACHE BOOL "" FORCE)
set(CROSS_PLATFORM_DETERMINISTIC        ON  CACHE BOOL "" FORCE)

FetchContent_Declare(
        JoltPhysics
        GIT_REPOSITORY https://github.com/jrouwe/JoltPhysics.git
        GIT_TAG        v5.5.0
        GIT_SHALLOW    TRUE
        SOURCE_SUBDIR  Build
)
FetchContent_MakeAvailable(JoltPhysics)

# -----------------------------------------------------------------------------
# 4. cJSON v1.7.19
# -----------------------------------------------------------------------------
set(ENABLE_CJSON_TEST                OFF CACHE BOOL "" FORCE)
set(ENABLE_CJSON_UTILS               OFF CACHE BOOL "" FORCE)
set(ENABLE_CJSON_UNINSTALL           OFF CACHE BOOL "" FORCE)
set(ENABLE_TARGET_EXPORT             OFF CACHE BOOL "" FORCE)
set(ENABLE_CUSTOM_COMPILER_FLAGS     OFF CACHE BOOL "" FORCE)
set(CJSON_OVERRIDE_BUILD_SHARED_LIBS ON  CACHE BOOL "" FORCE)
set(CJSON_BUILD_SHARED_LIBS          OFF CACHE BOOL "" FORCE)

FetchContent_Declare(
        cJSON
        GIT_REPOSITORY https://github.com/DaveGamble/cJSON.git
        GIT_TAG        v1.7.19
        GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(cJSON)
target_include_directories(cjson PUBLIC ${cjson_SOURCE_DIR})

# -----------------------------------------------------------------------------
# 5. Optional ENet v1.3.18 (for online multiplayer)
# -----------------------------------------------------------------------------
if(SKI_ENABLE_NET)
    FetchContent_Declare(
            enet
            GIT_REPOSITORY https://github.com/lsalzman/enet.git
            GIT_TAG        v1.3.18
            GIT_SHALLOW    TRUE
    )
    FetchContent_MakeAvailable(enet)
endif()

# -----------------------------------------------------------------------------
# Ski Engine Executable
# -----------------------------------------------------------------------------
set(SKI_SOURCES
        src/main.c
        src/core/paths.c
        src/core/config.c
        src/core/input.c
        src/core/storage.c
        src/core/debug_ui.c
        src/audio/audio.c
        src/render/shaders.c
        src/render/env.c
        src/render/particles.c
        src/render/assets.c
        src/render/terrain.c
        src/render/tactical.c
        src/render/camera_ctrl.c
        src/ui/ui.c
        src/world/entity.c
        src/world/scene.c
        src/scenes/no_game.c
        src/script/lua_vm.c
        src/script/lua_scene.c
        src/script/lua_core.c
        src/script/lua_world.c
        src/script/lua_gameplay.c
        src/script/game_runner.c
        src/physics/physics_jolt.cpp
)

add_executable(ski ${SKI_SOURCES})

target_include_directories(ski PRIVATE
        ${CMAKE_CURRENT_SOURCE_DIR}/src
)

target_link_libraries(ski PRIVATE
        raylib
        lua54
        Jolt
        cjson
)

# Shipping build flag (disables background .lua polling and F3/F4/F5/F6/F7 dev keys)
if(SKI_SHIPPING)
    target_compile_definitions(ski PRIVATE SKI_SHIPPING_BUILD=1)
endif()

# Release symbol stripping on GCC / MinGW / Clang
if(CMAKE_C_COMPILER_ID MATCHES "GNU|Clang")
    target_link_options(ski PRIVATE $<$<CONFIG:Release>:-s>)
endif()

# Hide Windows console window when shipping a GUI game
if(WIN32 AND SKI_HIDE_CONSOLE)
    set_target_properties(ski PROPERTIES WIN32_EXECUTABLE TRUE)
    if(MSVC)
        target_link_options(ski PRIVATE /ENTRY:mainCRTStartup)
    endif()
endif()

# Self-contained MinGW runtime:
# Statically embeds libgcc + libstdc++ and bundles CLion's matching libwinpthread-1.dll
if(MINGW)
    get_filename_component(MINGW_BIN_DIR "${CMAKE_CXX_COMPILER}" DIRECTORY)
    if(SKI_STATIC_MINGW)
        target_link_options(ski PRIVATE
                -static-libgcc
                -static-libstdc++
        )
        add_custom_command(TARGET ski POST_BUILD
                COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${MINGW_BIN_DIR}/libwinpthread-1.dll"
                "$<TARGET_FILE_DIR:ski>"
                COMMENT "Copying matching libwinpthread-1.dll next to ski.exe"
        )
    else()
        add_custom_command(TARGET ski POST_BUILD
                COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${MINGW_BIN_DIR}/libgcc_s_seh-1.dll"
                "${MINGW_BIN_DIR}/libstdc++-6.dll"
                "${MINGW_BIN_DIR}/libwinpthread-1.dll"
                "$<TARGET_FILE_DIR:ski>"
                COMMENT "Copying MinGW runtime DLLs next to ski.exe"
        )
    endif()
endif()

if(SKI_ENABLE_NET)
    target_compile_definitions(ski PRIVATE SKI_HAS_ENET=1)
    target_link_libraries(ski PRIVATE enet)
    if(WIN32)
        target_link_libraries(ski PRIVATE ws2_32 winmm)
    endif()
endif()

# Sync engine default shaders next to ski.exe so GetApplicationDirectory() finds them
if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/shaders")
    add_custom_command(TARGET ski POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_directory
            "${CMAKE_CURRENT_SOURCE_DIR}/shaders"
            "$<TARGET_FILE_DIR:ski>/shaders"
            COMMENT "Syncing built-in Ski Engine shaders to output directory"
    )
endif()