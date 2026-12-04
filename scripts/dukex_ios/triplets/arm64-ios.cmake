# vcpkg's arm64-ios, release only, for DukeX's iOS libraries.
set(VCPKG_TARGET_ARCHITECTURE arm64)
set(VCPKG_CRT_LINKAGE dynamic)
set(VCPKG_LIBRARY_LINKAGE static)
set(VCPKG_CMAKE_SYSTEM_NAME iOS)
set(VCPKG_BUILD_TYPE release)
# gettext's static libintl calls CoreFoundation, which GLib only links on macOS.
set(VCPKG_LINKER_FLAGS "-framework CoreFoundation")
# iOS has no packet capture: libpcap without it (the Xbox's network is NAT).
if(PORT STREQUAL "libpcap")
    set(VCPKG_CMAKE_CONFIGURE_OPTIONS "-DPCAP_TYPE=null")
endif()
set(VCPKG_MESON_CROSS_FILE "${CMAKE_CURRENT_LIST_DIR}/../ios-cannot-run.meson")
