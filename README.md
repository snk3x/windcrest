# Windcrest

A friends-only **Final Fantasy XI** private server built on [LandSandBoat](https://github.com/LandSandBoat/server), plus a one-click Windows launcher and an FFXIV-style UI setup on [Ashita v4](https://github.com/AshitaXI/Ashita-v4beta).

Players connect over **Tailscale**. Nothing is exposed to the internet, so you need an invite to the tailnet to play.

## Download

Grab **Windcrest-Lite.zip** from [Releases](../../releases). It has the launcher, Ashita with the add-ons, and xiloader. It does **not** include the game: the launcher's **INSTALL FFXI** button downloads the official installer from Square Enix (about 7.7 GB) and runs it.

## How to play

1. Install [Tailscale](https://tailscale.com/download) and accept your invite.
2. Extract the zip to a folder such as `C:\Games`. It creates `C:\Games\Windcrest`.
3. Run `WindcrestLauncher.exe` (it asks for admin, because FFXI needs it). If SmartScreen warns you, click **More info** and then **Run anyway**, because the exe isn't code-signed.
4. Click **INSTALL FFXI** if the game isn't installed yet, and accept the installer defaults.
5. Click **Update game**. In PlayOnline, open settings › Check Files › FINAL FANTASY XI and let it finish.
6. Click **Create account** if you're new, then enter your login and press **PLAY**.

## What's in the box

| Part | What it does |
|---|---|
| `launcher/` | WinForms launcher (.NET Framework 4.8, no extra runtime needed). It checks Tailscale and the server, sets up PlayOnline's registry on first run, downloads the official installer, and starts Ashita and xiloader with your saved login. The password is stored with Windows DPAPI. |
| `ashita/addons/xivchat` | FFXIV-style chat window (bottom left, All / Chat / Battle / System tabs) that replaces the full-width stock log. `/xivchat` lists its options. |
| `ashita/config`, `ashita/scripts` | The Windcrest boot profile template and startup script: XIUI, tCrossBar and tHotBar, with the FPS counter turned off. |
| `server/` | Docker Compose stack for LandSandBoat (MariaDB, connect, search, world, map, meshes) and its README. Copy `.env.example` to `.env` and fill it in. |
| `web/` | The small download page served on the tailnet. |
| `tools/build-lite.ps1` | Builds `Windcrest-Lite.zip` from a working Ashita folder. |

## Building the launcher

```powershell
C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe -target:winexe -win32manifest:launcher\app.manifest -win32icon:launcher\windcrest.ico -r:System.Security.dll -out:WindcrestLauncher.exe launcher\WindcrestLauncher.cs
```

## Notes

- No Square Enix files are in this repo or in the release. FINAL FANTASY XI and PlayOnline are © SQUARE ENIX. Windcrest is a fan project with no affiliation.
- Bundled third-party software keeps its own license: Ashita (GPLv3), XIUI, tCrossBar and tHotBar, xiloader, and LandSandBoat (GPLv3). The code in this repo is MIT.
