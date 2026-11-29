/* d3d9on12.dll: Direct3D 9 on top of Direct3D 12. The 9-on-12 layer itself is not
 * there, so the creators hand out the ordinary Direct3D 9 object from d3d9.dll (DXMT
 * renders it on Metal): Windows does the same when no override asks for a specific
 * D3D12 device.
 *
 * 3.3.1: d3d9.dll is an ordinary import (build_d3d_stub_dlls.sh makes its import
 * library). The 3.2 version found LoadLibraryA by walking the process's loader list
 * and export tables by hand, the way shellcode does, which antivirus heuristics
 * (Windows Defender) can flag in the IPA. */
#define EXPORT __declspec(dllexport)
#define D3DERR_NOTAVAILABLE ((long)0x8876086A)

__declspec(dllimport) void *__stdcall Direct3DCreate9(unsigned int sdk_version);
__declspec(dllimport) long __stdcall Direct3DCreate9Ex(unsigned int sdk_version, void **out);

EXPORT void *__stdcall Direct3DCreate9On12(unsigned int sdk_version, void *overrides, unsigned int count)
{
    (void)overrides; (void)count;
    return Direct3DCreate9(sdk_version);
}

EXPORT long __stdcall Direct3DCreate9On12Ex(unsigned int sdk_version, void *overrides, unsigned int count, void **out)
{
    (void)overrides; (void)count;
    if (!out) return D3DERR_NOTAVAILABLE;
    *out = 0;
    return Direct3DCreate9Ex(sdk_version, out);
}
