# Windcrest

A friends-only **Final Fantasy XI** private server built on [LandSandBoat](https://github.com/LandSandBoat/server), plus a one-click Windows launcher and an FFXIV-style UI setup on [Ashita v4](https://github.com/AshitaXI/Ashita-v4beta).

Players connect over **Tailscale**. Nothing is exposed to the internet, so you need an invite to the tailnet to play.

## Download

Grab **Windcrest-Lite.zip** from [Releases](../../releases). It has the launcher, Ashita with the add-ons, and xiloader. It does **not** include the game: the launcher's **INSTALL FFXI** button downloads the official installer from Square Enix (about 7.7 GB) and runs it.

> **Lite needs an up-to-date FFXI.** A fresh install from Square Enix is out of date, and PlayOnline only offers to update FINAL FANTASY XI after it has logged in to the official servers once. Use Lite if you already have a current client (for example from playing on retail); otherwise ask the server host for the Full package.

## How to play

1. Install [Tailscale](https://tailscale.com/download), sign in, and accept the share link the host sent you.
2. Extract the zip to a folder such as `C:\Games`. It creates `C:\Games\Windcrest`.
3. Run `WindcrestLauncher.exe` (it asks for admin, because FFXI needs it). If SmartScreen warns you, click **More info** and then **Run anyway**, because the exe isn't code-signed.
4. Click **INSTALL FFXI** if the game isn't installed yet, and accept the installer defaults.
5. Click **Update game**. In PlayOnline, open settings › Check Files › FINAL FANTASY XI and let it finish.
6. Click **Create account** if you're new, then enter your login and press **PLAY**.

## Inviting friends (for the host)

Share just the machines friends need instead of adding them to your whole tailnet. Each friend uses their own free Tailscale account and sees only what you share.

Share both of these:
- the game server (the RetroNAS HP, `100.127.122.101`);
- the download page host (the TrueNAS, `100.85.238.27`), if friends download from it.

For each machine:
1. Open the [Tailscale admin console › Machines](https://login.tailscale.com/admin/machines).
2. Click the **⋯** menu next to the machine and choose **Share…**.
3. Enter your friend's email, or click **Copy share link** and send it to them.
4. Your friend opens the link, signs in to Tailscale (or makes a free account), and accepts.

To remove someone, open the same **Share…** dialog and revoke their access.

Shared machines normally keep the same `100.x` address for your friends, which matters because the launcher connects to `ServerHost` in `launcher.ini`. If a friend's launcher shows "Server unreachable" while Tailscale is connected, check the address the server has on their side.

Inviting friends as full tailnet members (admin console › **Users** › **Invite users**) also works. It gives them more access and counts against your plan's user limit.

## What's in the box

| Part | What it does |
|---|---|
| `launcher/` | WinForms launcher (.NET Framework 4.8, no extra runtime needed). It checks Tailscale and the server, sets up PlayOnline's registry on first run, downloads the official installer, and starts Ashita and xiloader with your saved login. The password is stored with Windows DPAPI. |
| `ashita/addons/xivchat` | FFXIV-style chat window (bottom left, All / Chat / Battle / System tabs) that replaces the full-width stock log. Off by default (it hides the native cutscene dialog); `/addon load xivchat` to try it. |
| `ashita/addons/questguide` | FFXIV-style quest guide: asks the server's `!quests` what this character can do next, lists it (Story / In progress / Available here / nearby), and shows a tracker with distance, an arrow and a gold line to the NPC. `/qg` toggles it, `/qg all`, `/qg line`, `/qg line target`. Auto-travel (`/qg travel on`) is experimental and off by default. It also corrects clicks when the game window is stretched (XIUI doesn't, so keep the game at 1920x1080 or borderless). Needs the Windcrest server. |
| `ashita/config`, `ashita/scripts` | The boot profile template and two startup scripts: `windcrest.txt` (plain FFXI interface, the default) and `windcrest-enhanced.txt` (XIUI with the Windcrest layout, questguide, distance/move/timestamp, `/ambient`, F11/F12 and alliance-target binds), picked by the launcher's **Enhanced UI** checkbox. tCrossBar, tHotBar and xivchat stay off. Plus `party.txt`: `/exec party.txt` calls a full Trust party. |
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
