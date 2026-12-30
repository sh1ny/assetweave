cmake_minimum_required(VERSION 3.21)
set(sdk "${CMAKE_BINARY_DIR}/webview")
file(DOWNLOAD "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.4443.33/microsoft.web.webview2.1.0.4443.33.nupkg"
  "${sdk}.zip" TLS_VERIFY ON
  EXPECTED_HASH SHA512=88d0ce91b8921cd79f29564649972cea032ec8220077cef84cbfce223910574061e345590ded3c78117f0cd0350c05a7be742aa55c876e3d8b19d3f834aa7039)
file(ARCHIVE_EXTRACT INPUT "${sdk}.zip" DESTINATION "${sdk}")
set(native "${sdk}/build/native")
add_executable(${BINARY_NAME} WIN32 main.cpp web.cpp runner.exe.manifest)
target_compile_features(${BINARY_NAME} PRIVATE cxx_std_17)
target_compile_definitions(${BINARY_NAME} PRIVATE NOMINMAX)
target_compile_options(${BINARY_NAME} PRIVATE /EHsc /utf-8)
target_include_directories(${BINARY_NAME} PRIVATE "${native}/include")
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app ole32
  "${native}/x64/WebView2Loader.dll.lib")
add_dependencies(${BINARY_NAME} flutter_assemble)
foreach(item "build/native/x64/WebView2Loader.dll" LICENSE.txt NOTICE.txt)
  get_filename_component(name "${item}" NAME)
  if(NOT name MATCHES "dll$")
    set(name "WebView2-${name}")
  endif()
  add_custom_command(TARGET ${BINARY_NAME} POST_BUILD COMMAND ${CMAKE_COMMAND} -E copy_if_different
    "${sdk}/${item}" "$<TARGET_FILE_DIR:${BINARY_NAME}>/${name}")
endforeach()
