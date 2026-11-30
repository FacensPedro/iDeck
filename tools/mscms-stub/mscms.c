/* iDeck: a stand-in for Windows' colour management (mscms.dll) beside a Qt 6 emulator.
 * It answers "no colour profile", so Qt falls back to sRGB. */
typedef void *HANDLE; typedef int BOOL; typedef unsigned long DWORD;
#define EXPORT __declspec(dllexport)
EXPORT HANDLE __stdcall OpenColorProfileW(void *p, DWORD a, DWORD s, DWORD c) { return 0; }
EXPORT HANDLE __stdcall OpenColorProfileA(void *p, DWORD a, DWORD s, DWORD c) { return 0; }
EXPORT BOOL __stdcall GetColorProfileFromHandle(HANDLE h, void *b, DWORD *size) { if (size) *size = 0; return 0; }
EXPORT BOOL __stdcall GetColorProfileHeader(HANDLE h, void *header) { return 0; }
EXPORT BOOL __stdcall CloseColorProfile(HANDLE h) { return 1; }
EXPORT HANDLE __stdcall WcsCreateIccProfile(HANDLE h, DWORD o) { return 0; }
EXPORT HANDLE __stdcall WcsOpenColorProfileW(void *a, void *b, void *c, DWORD d, DWORD e, DWORD f, DWORD g) { return 0; }
EXPORT BOOL __stdcall GetStandardColorSpaceProfileW(void *m, DWORD p, void *b, DWORD *s) { return 0; }
EXPORT BOOL __stdcall GetColorDirectoryW(void *m, void *b, DWORD *s) { return 0; }
EXPORT BOOL __stdcall WcsGetDefaultColorProfileSize(int a, void *b, int c, int d, int e, DWORD f, DWORD *s) { if (s) *s = 0; return 0; }
EXPORT BOOL __stdcall WcsGetDefaultColorProfile(int a, void *b, int c, int d, int e, DWORD f, void *p) { return 0; }
EXPORT BOOL __stdcall WcsGetUsePerUserProfiles(void *d, DWORD c, BOOL *u) { if (u) *u = 0; return 1; }
BOOL __stdcall DllMain(HANDLE i, DWORD r, void *x) { return 1; }
