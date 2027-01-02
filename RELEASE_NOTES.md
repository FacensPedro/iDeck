## What's Changed

- Fixed a Windows session crash right after launch (exit code 1631008565) seen with Borderlands 2 and Spyro Reignited Trilogy.
- Fixed a crash while listing audio devices that closed Bully: Scholarship Edition, Spyro Reignited Trilogy and Borderlands 2 right after launch.
- Full code checks turned on automatically because of those crashes are turned off again.
- The Wine log now records far fewer memory allocation lines.
- Fixed Steam not signing in online: Windows cryptography failed, so Steam's certificates could not be verified.
- Fixed Borderlands 2 stopping because Windows' service manager could not be started.
- Cloud storage needs no iDeck sign-in: with the Dropbox, Google Drive or OneDrive app installed and signed in, choose its folder in Files once.
- "Delete all logs" now also deletes the crash reports and the records of past launches.
- Removed the Xbox (Microsoft Store) tab and its Microsoft sign-in.
- Updated the application version to 0.2.1 (build 201).
