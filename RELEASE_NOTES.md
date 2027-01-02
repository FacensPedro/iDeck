## What's Changed

- Fixed a Windows session crash right after launch (exit code 1631008565) seen with Borderlands 2 and Spyro Reignited Trilogy.
- Fixed a crash while listing audio devices that closed Bully: Scholarship Edition, Spyro Reignited Trilogy and Borderlands 2 right after launch.
- Full code checks turned on automatically because of those crashes are turned off again.
- The Wine log now records far fewer memory allocation lines.
- Fixed Steam not signing in online: Windows cryptography failed, so Steam's certificates could not be verified.
- Fixed Borderlands 2 stopping because Windows' service manager could not be started.
- On-screen controller: A, B, X, Y, the D-pad and the triggers now read touches directly, to remove the delay before a press registers.
- Settings › Cloud storage can send a copy of an installed Steam, Epic Games or GOG game to Google Drive and other services through Files, without signing in.
- "Delete all logs" now also deletes the crash reports and the records of past launches.
- Removed the Xbox (Microsoft Store) tab and its Microsoft sign-in.
- Updated the application version to 0.2.1 (build 201).
