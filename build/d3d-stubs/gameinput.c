/* gameinput.dll: Microsoft GameInput. Not available: GameInputCreate answers as on a
 * PC without the GameInput runtime, and the game reads its controller through XInput
 * or DirectInput, which iDeck provides. Before, a game importing it could not start. */
#define EXPORT __declspec(dllexport)
#define E_NOTIMPL ((long)0x80004001)

EXPORT long __stdcall GameInputCreate(void **out)
{
    if (out) *out = 0;
    return E_NOTIMPL;
}
