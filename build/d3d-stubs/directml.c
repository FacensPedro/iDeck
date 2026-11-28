/* directml.dll: DirectML (machine learning on D3D12). Not available: device creation
 * answers DXGI_ERROR_UNSUPPORTED, so a game turns off what used it (upscalers, effects). */
#define EXPORT __declspec(dllexport)
#define DXGI_ERROR_UNSUPPORTED ((long)0x887A0004)

EXPORT long __stdcall DMLCreateDevice(void *d3d12_device, int flags, const void *riid, void **out)
{
    (void)d3d12_device; (void)flags; (void)riid;
    if (out) *out = 0;
    return DXGI_ERROR_UNSUPPORTED;
}

EXPORT long __stdcall DMLCreateDevice1(void *d3d12_device, int flags, int min_level, const void *riid, void **out)
{
    (void)d3d12_device; (void)flags; (void)min_level; (void)riid;
    if (out) *out = 0;
    return DXGI_ERROR_UNSUPPORTED;
}
