# WineMetalGL in iDeck

WineMetalGL (https://github.com/metalsharp/WineMetalGL, LGPL-3.0-or-later) implements
desktop OpenGL on Metal. It is not a replacement for DXMT, WineD3D or Madeira's
Direct3D 12 frontend.

## Integration

iDeck uses the integration in the pinned Madeira sources: the `wmgl` backend of
`build/win32u-unix/opengl_ios.c` drives the WineMetalGL core through its driver ABI,
so no separate Wine PE or Unix module is needed. The build runs Madeira's
`build/winemetalgl-ios/fetch.sh`, which downloads the official iOS package, checks its
pinned SHA-256 and stages `gl/libwinemetalgl.dylib` with its licence texts.

A game's page chooses it with OpenGL › WineMetalGL (`gl-backend = wmgl`). The default
stays Zink. If the library cannot start, the driver falls back to OpenGL ES.

## Status

Experimental. Upstream Madeira reports it compiled and run in the iOS simulator; it has
not been tested on a device by iDeck. 32-bit programs and wined3d on this backend have
not been tried, and each frame is read back once before it is presented.
