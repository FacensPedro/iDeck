## What's Changed
- DirectX 11 shaders: a possible cause of black blocks around characters (Spyro) is fixed.
- Rockstar Games Launcher: settings for more Rockstar games, registry repaired before each start, and its own page in Settings > Stores; the install button now runs Rockstar's installer when iDeck cannot open it.
- Unreal Engine 4/5: the game's starter program is skipped, games with the SteamVR plugin look for no headset, and an optional performance mode is in Settings.
- DirectX 11 games that busy-wait for the GPU use less processor time.
- Spyro: black dots on the ground — anti-aliasing and normal shadows are back; skin shading and heat-haze are off against the black blocks.
- On-screen controller: fixed controls that stopped answering after leaving the game screen or the app.
- Spyro: depth of field, motion blur and other effects are also turned off at game start, against the black blocks around characters.
- 68 more Windows DLLs for 64-bit games and launchers (web control, printing, speech, database, device classes).
- Game logs are no longer listed several times: one log per session.
- Spyro: the 3D picture is drawn at 70% with lighter shadows, for a better frame rate.
- Less Wine logging during games.
### Library
- Home lists the installed games; the Steam, GOG, Epic and EA symbols sit under it in the sidebar. The top Home/Library switch, the store tiles and the + tile are gone.
- Windows programs are no longer installed from a .exe or .msi file.
- Updates is a tab of the sidebar.
- The Delete downloaded files button is the same size as Install.

### Steam and games
- A Steam game started while iDeck must reopen first (after another Windows session) starts by itself in the new iDeck, without pressing Play again.
- Resuming a paused Steam install no longer checks every downloaded file again.
- If every saved Steam server refuses the connection (-1011), iDeck fetches Steam's current list and tries again.
- A second Steam sign-in refusal right after the renewal now waits and tries another server before saying the sign-in is no longer valid.
- Bully: Scholarship Edition gets working sound (XACT 3.1) and its DirectX runtime is fetched while it installs.
- EA games: when EA refuses the licence (the game says too many computers used the account recently), iDeck logs EA's reason and says so, instead of blaming the game's registry.
- Burnout Paradise Remastered: full code checks are turned on for its in-place code decryption.
- Sonic Adventure 2: its launcher crashes on a write into translated code; full code checks now turn on for the game even when the crash only ends the launcher.
- Closing a game that ignores Alt+F4 (Spyro Reignited Trilogy): each retry holds the keys longer, and the close log says whether the game or wineserver is still running.
- Unreal Engine 4 games that bundle OpenVR start with -nohmd: Spyro Reignited Trilogy crashed inside openvr_api.dll right after its intro video.
- Spyro Reignited Trilogy: the Game.ini that skips its start-up movies was only written for games started without Steam's client; it is now written for the Steam client start as well.
- Spyro Reignited Trilogy: its intro videos (drawn four times with a grey band) are moved into a folder beside them, so the game skips them; moving them back restores them.
- Spyro Reignited Trilogy: some screen effects (bloom, ambient occlusion, tiled lighting and others) are turned off to try to remove the black blocks over the picture.
- The bug report lists the games that failed more than once and the usual cause (the game, the runtime, the store or iDeck).
- One performance panel (FPS, CPU, memory, frame time) at the top right of the game, switched on or off at once from Settings or the game's menu.
- On-screen controller: lighter presses, a dark base under every control, and L3/R3 as a quick tap on the sticks.
- On-screen controller: the D-pad arrows and A/B/X/Y each have their own round base instead of one shared circle.
- On-screen controller: the three buttons under it now switch window (Alt+Tab), close the game (with a confirmation) and open the settings; the top-left menu button is hidden while the controller is shown.
- On-screen controller: quick taps on the D-pad, A/B/X/Y, LB/RB and LT/RT now reach the game.
- Madeira switches are set per game (Minecraft Dungeons, Black Ops III, Overwatch 2, Unity, 32-bit and Steam games); three experimental ones (AMD instructions, thread lock, shared-memory wait) are in Settings.
- 64-bit games get more Windows DLLs: video and audio decoders, crypto and signature providers, task scheduler, scripting and shell helpers.
- Settings, Experimental: an optional fast x86/x64 translation (off by default); it can speed games up and can make some crash.
- Key bar over the game (Alt+Tab, Alt+Enter, Win, Insert), switched on in Settings.
- Spyro Reignited Trilogy: its start-up movies are skipped, because the intro video stopped the game on the Activision logo.
- The "no game frame" warning waits longer for Steam games and does not return once a frame was drawn.

### Controls and menu
- The touch screen and the on-screen controller are never on together; the controller's Guide button is a house.
- The on-screen controller answers touches again: each control's touch area is measured in the controller's own space instead of the screen's, so a mismatch can no longer make every touch fall through to the game.
- The in-game menu is a card; Edit Controls moves, resizes and sets the opacity of each on-screen control.

### Setup, sound and PowerShell
- Shorter first-run setup with a welcome page and one line per step.
- More Windows audio DLLs and drivers in the x64 runtime, the Media Foundation video processor (msvproc.dll), Video for Windows, the DirectShow ASF and DVD filters and DXVA2, older XInput and DirectInput versions for controllers, and DirectPlay, dxdiagn and Direct3D retained-mode DLLs for older games.
- PowerShell 7: progress bar, Cancel, update button, and no telemetry.

### Removed
- Original Xbox and Xbox 360 emulation, PlayStation 1-3 support and Hedgehog JIT.

### Version
- Updated the application version to 0.1.0 (build 140).
