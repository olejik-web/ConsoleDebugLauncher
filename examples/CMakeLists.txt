cmake_minimum_required(VERSION 3.20)

project(ConsoleDebugLauncherExample LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_executable(ConsoleDebugLauncherExample
    main.cpp
)

if (MSVC)
    target_compile_options(ConsoleDebugLauncherExample PRIVATE /utf-8)
endif()