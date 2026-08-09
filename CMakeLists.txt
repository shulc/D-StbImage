cmake_minimum_required(VERSION 3.15)
project(d_stb_image LANGUAGES C)

set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)

# One translation unit. csrc/stb_image_impl.c selects the implementation and
# this shim's configuration (restricted format set, no stdio, dimension cap)
# ahead of #including the unmodified vendored header. See PATCHES.md.
#
# Why CMake at all, for a single .c file: dub can compile C sources itself,
# but it routes them through the D compiler's own C front end (ImportC), and
# on a current Linux host that fails while preprocessing the SYSTEM headers,
# not this library -- glibc's <stddef.h> under GCC 15 uses a C23 `nullptr`
# construct ImportC does not parse. CMake invokes the platform's actual C
# compiler instead, which is the only thing being asked for here.
add_library(stb_image_c STATIC csrc/stb_image_impl.c)

target_include_directories(stb_image_c PRIVATE extern/stb)

# GCC/Clang warning flags only -- MSVC (cl) does not understand -W* and would
# choke on them.
if(NOT MSVC)
    target_compile_options(stb_image_c PRIVATE -Wall -Wno-unused-function)
endif()
