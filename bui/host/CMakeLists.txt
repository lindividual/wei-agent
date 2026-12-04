cmake_minimum_required(VERSION 3.20)
project(wei_bui_host LANGUAGES CXX)

if(NOT DEFINED WEI_ROOT OR NOT DEFINED BUI_ROOT OR NOT DEFINED MOON_HOME)
  message(FATAL_ERROR "WEI_ROOT, BUI_ROOT and MOON_HOME are required")
endif()
if(NOT DEFINED PROFILE)
  set(PROFILE debug)
endif()

set(BUI_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(BUI_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(BUI_BUILD_PYTHON_BINDINGS OFF CACHE BOOL "" FORCE)
add_subdirectory("${BUI_ROOT}" "${CMAKE_BINARY_DIR}/bui")

set(MB "${WEI_ROOT}/_build/native/${PROFILE}/build")
set(MOONCAKES "${MB}/.mooncakes/moonbitlang/async")

function(wei_file out)
  foreach(path IN LISTS ARGN)
    if(EXISTS "${path}")
      set(${out} "${path}" PARENT_SCOPE)
      return()
    endif()
  endforeach()
  message(FATAL_ERROR "missing MoonBit artifact: ${ARGN}")
endfunction()

wei_file(MOON_BIT_OBJ "${MB}/bui/__moonbit_link_core__/bui.o" "${MB}/bui/__moonbit_link_core__/bui.obj")
wei_file(MOON_RUN_OBJ "${MOON_HOME}/lib/libmoonbitrun.o" "${MOON_HOME}/lib/libmoonbitrun.obj")

set(MOON_ARCHIVES "")
foreach(item IN ITEMS
  internal/env_util/libenv_util
  internal/c_buffer/libc_buffer
  internal/os_string/libos_string
  os_error/libos_error
  types/libtypes
  internal/fd_util/libfd_util
  internal/event_loop/libevent_loop
  fs/libfs
  socket/libsocket
  tls/libtls
  process/libprocess
)
  wei_file(archive "${MOONCAKES}/${item}.a" "${MOONCAKES}/${item}.lib")
  list(APPEND MOON_ARCHIVES "${archive}")
endforeach()
wei_file(BUI_STUB "${MB}/bui/libbui.a" "${MB}/bui/libbui.lib")
wei_file(MOON_RUNTIME "${MB}/libruntime.a" "${MB}/libruntime.lib")
list(APPEND MOON_ARCHIVES "${BUI_STUB}" "${MOON_RUNTIME}")
if(EXISTS "${MOON_HOME}/lib/libbacktrace.a")
  list(APPEND MOON_ARCHIVES "${MOON_HOME}/lib/libbacktrace.a")
elseif(EXISTS "${MOON_HOME}/lib/libbacktrace.lib")
  list(APPEND MOON_ARCHIVES "${MOON_HOME}/lib/libbacktrace.lib")
endif()

add_executable(wei-bui empty.cpp "${MOON_RUN_OBJ}" "${MOON_BIT_OBJ}")
target_link_libraries(wei-bui PRIVATE ${MOON_ARCHIVES} bui::kit)
if(UNIX AND NOT APPLE)
  target_link_libraries(wei-bui PRIVATE dl pthread m stdc++)
elseif(APPLE)
  target_link_libraries(wei-bui PRIVATE c++ m)
endif()
