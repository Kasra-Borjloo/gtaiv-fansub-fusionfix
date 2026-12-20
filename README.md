# GTA IV FanSub + FusionFix

[راهنمای فارسی](README.fa.md) · [Project website](https://kasra-borjloo.github.io/gtaiv-fansub-fusionfix/en/)

A Windows compatibility patch for a local GTA IV Complete Edition installation that already has FanSub and FusionFix installed. It configures Ultimate ASI Loader to load FusionFix first and FanSub second, then selects the Russian language slot that FanSub uses for its Persian translation.

## Supported versions

| Component | Tested version |
| --- | --- |
| GTA IV Complete Edition | 1.2.0.59 |
| FusionFix | 5.1.3, build `0595712` |
| Ultimate ASI Loader | 10.1.3, build `b0582c5` |
| FanSub | GTA IV package 3.0.2 |

Tested on Steam GTA IV Complete Edition 1.2.0.59 with DirectX 9. The installer checks the game version and mod files. Other storefronts are untested. Both DLC text files were checked on disk. DLC gameplay and subtitle rendering have yet to be verified. Other versions of the game and mods are untested.

## Install

Purchase, install, and activate FanSub through its official installer. The patch checks for existing FanSub files and asks you to confirm activation. FanSub handles license verification when it runs.

1. Download the [installer ZIP](https://github.com/Kasra-Borjloo/gtaiv-fansub-fusionfix/releases/latest), extract it, and close GTA IV.
2. With [PowerShell 7](https://github.com/PowerShell/PowerShell/releases) installed, open `Installer.cmd` and select the folder containing `GTAIV.exe`.
3. Use **Check files**, confirm your existing activation, then select **Install patch**. Leave **Use readable English text** enabled if the extra FusionFix menus are garbled.

For command-line installation, run the following in PowerShell 7.

```powershell
$game = 'C:\Program Files (x86)\Steam\steamapps\common\Grand Theft Auto IV\GTAIV'
.\Fix.ps1 -GamePath $game -Action Check
.\Fix.ps1 -GamePath $game -Action Install -ActivatedFanSub -ReadableMenus
```

Start GTA IV as usual. The base-game text uses FanSub's Persian translation. With `-ReadableMenus`, FusionFix's extra menu labels use its built-in English text so they display correctly with FanSub's font. Omit that switch for the load-order fix alone. The menu option changes only the installed FusionFix translation resource and invalidates the publisher signature on that local copy. The exact original is saved for restoration.

The loader should already be the version shipped with the tested FusionFix build. Install and activate FanSub through its own installer. This repository distributes scripts and documentation. Game files, mod binaries, fonts, translations, and license keys come from their respective providers.

## Restore

Close GTA IV and select **Restore files** in the installer, or run this command from the same directory.

```powershell
.\Fix.ps1 -GamePath $game -Action Restore
```

Original files are saved in `.fansub-fusionfix-backup` inside the game folder. The restore command checks for changes made since installation before replacing anything. If it reports a changed file, compare it with the original backup and keep any settings or updates you want.

If you already manage plugin order across several INI files, set the following order in the file that takes precedence and keep any other entries your installation needs. Set `[LANGUAGEOVERRIDE] Language = 5` in `plugins\GTAIV.EFLC.FusionFix.cfg` and ensure the installed `FanSubWrapper.asi` is enabled. [Ultimate ASI Loader configuration](https://github.com/ThirteenAG/Ultimate-ASI-Loader/blob/b0582c5/readme.md)

```ini
[GlobalSets]
LoadExtraPlugins=plugins\GTAIV.EFLC.FusionFix.asi|FanSubWrapper.asi
```

## Credits

- [FanSub GTA IV Persian translation](https://fansub.ir/game/gta-iv/pc)
- [FusionFix](https://github.com/ThirteenAG/GTAIV.EFLC.FusionFix)
- [Ultimate ASI Loader](https://github.com/ThirteenAG/Ultimate-ASI-Loader)
