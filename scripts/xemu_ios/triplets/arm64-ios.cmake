# vcpkg's arm64-ios, release only, for xemu's iOS libraries.
set(VCPKG_TARGET_ARCHITECTURE arm64)
set(VCPKG_CRT_LINKAGE dynamic)
set(VCPKG_LIBRARY_LINKAGE static)
set(VCPKG_CMAKE_SYSTEM_NAME iOS)
set(VCPKG_BUILD_TYPE release)
# gettext's static libintl calls CoreFoundation, which GLib only links on macOS.
set(VCPKG_LINKER_FLAGS "-framework CoreFoundation")
set(VCPKG_MESON_CROSS_FILE "${CMAKE_CURRENT_LIST_DIR}/../ios-cannot-run.meson")
