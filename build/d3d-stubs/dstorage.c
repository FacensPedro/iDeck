/* dstorage.dll: DirectStorage. Not available: the factory is refused, and a game with
 * an ordinary file path reads its data through it. A game that requires DirectStorage
 * still stops, now with an error it can report instead of a missing DLL. */
#define EXPORT __declspec(dllexport)
#define E_NOTIMPL ((long)0x80004001)

EXPORT long __stdcall DStorageGetFactory(const void *riid, void **out)
{
    (void)riid;
    if (out) *out = 0;
    return E_NOTIMPL;
}

EXPORT long __stdcall DStorageSetConfiguration(const void *config) { (void)config; return 0; }
EXPORT long __stdcall DStorageSetConfiguration1(const void *config) { (void)config; return 0; }

EXPORT long __stdcall DStorageCreateCompressionCodec(int format, unsigned int threads, const void *riid, void **out)
{
    (void)format; (void)threads; (void)riid;
    if (out) *out = 0;
    return E_NOTIMPL;
}
