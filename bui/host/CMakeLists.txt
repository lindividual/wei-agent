cmake_minimum_required(VERSION 3.20)
project(wei_bui_host LANGUAGES C CXX)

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

set(ASYNC_SRC "${WEI_ROOT}/.mooncakes/moonbitlang/async/src")
set(ASYNC_SOURCES
  ${ASYNC_SRC}/types/stub.c
  ${ASYNC_SRC}/tls/schannel.c
  ${ASYNC_SRC}/tls/openssl.c
  ${ASYNC_SRC}/socket/socket.c
  ${ASYNC_SRC}/process/windows.c
  ${ASYNC_SRC}/process/unix.c
  ${ASYNC_SRC}/internal/os_string/stub.c
  ${ASYNC_SRC}/os_error/stub.c
  ${ASYNC_SRC}/fs/watch_windows.c
  ${ASYNC_SRC}/fs/watch_kqueue.c
  ${ASYNC_SRC}/fs/watch_inotify.c
  ${ASYNC_SRC}/fs/stub.c
  ${ASYNC_SRC}/fs/dir.c
  ${ASYNC_SRC}/internal/fd_util/stub.c
  ${ASYNC_SRC}/internal/event_loop/thread_pool.c
  ${ASYNC_SRC}/internal/event_loop/stdio.c
  ${ASYNC_SRC}/internal/event_loop/signal.c
  ${ASYNC_SRC}/internal/event_loop/process.c
  ${ASYNC_SRC}/internal/event_loop/kqueue.c
  ${ASYNC_SRC}/internal/event_loop/iocp.c
  ${ASYNC_SRC}/internal/event_loop/io_windows.c
  ${ASYNC_SRC}/internal/event_loop/io_unix.c
  ${ASYNC_SRC}/internal/event_loop/fs.c
  ${ASYNC_SRC}/internal/event_loop/event_bus.c
  ${ASYNC_SRC}/internal/event_loop/epoll.c
  ${ASYNC_SRC}/internal/env_util/stub.c
  ${ASYNC_SRC}/internal/c_buffer/stub.c
)
foreach(source IN LISTS ASYNC_SOURCES)
  if(NOT EXISTS "${source}")
    message(FATAL_ERROR "missing async stub source: ${source}")
  endif()
endforeach()
wei_file(BUI_STUB "${MB}/bui/libbui.a" "${MB}/bui/libbui.lib")
wei_file(MOON_RUNTIME "${MB}/libruntime.a" "${MB}/libruntime.lib")
set(MOON_ARCHIVES "${BUI_STUB}" "${MOON_RUNTIME}")
if(EXISTS "${MOON_HOME}/lib/libbacktrace.a")
  list(APPEND MOON_ARCHIVES "${MOON_HOME}/lib/libbacktrace.a")
elseif(EXISTS "${MOON_HOME}/lib/libbacktrace.lib")
  list(APPEND MOON_ARCHIVES "${MOON_HOME}/lib/libbacktrace.lib")
endif()

if(WIN32)
  set(MOON_OBJECTS "${MOON_BIT_OBJ}")
else()
  set(MOON_OBJECTS "${MOON_RUN_OBJ}" "${MOON_BIT_OBJ}")
endif()
add_executable(wei-bui empty.cpp ${ASYNC_SOURCES} ${MOON_OBJECTS})
target_include_directories(wei-bui PRIVATE "${MOON_HOME}/include")
target_link_libraries(wei-bui PRIVATE ${MOON_ARCHIVES} bui::kit)
if(UNIX AND NOT APPLE)
  target_link_libraries(wei-bui PRIVATE dl pthread m stdc++)
elseif(WIN32)
  target_link_libraries(wei-bui PRIVATE ws2_32 secur32)
elseif(APPLE)
  target_link_libraries(wei-bui PRIVATE c++ m)
endif()
