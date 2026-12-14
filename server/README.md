# FFXI private server (LandSandBoat) on TrueNAS

LandSandBoat runs as a Dockge stack named `ffxi` on TrueNAS SCALE 25.10.8 (`192.168.1.217`).
Every player, including the home PC, connects through **Tailscale** to `100.127.122.101` (the RetroNAS HP; the server moved there from the TrueNAS on 2026-12-13, see "Hosting" below).
No ports are forwarded to the internet. Keep it that way: don't add router port forwards for 54xxx or 51xxx.

| Piece | Where |
|---|---|
| Stack files | `/mnt/.ix-apps/app_mounts/dockge/stacks/ffxi/` (`docker-compose.yml`, `.env`) |
| Data dataset | `DataStore1/apps/ffxi` → `/mnt/DataStore1/apps/ffxi` |
| MariaDB data | `…/ffxi/mariadb` |
| Manual DB dumps | `…/ffxi/backups` |
| dbtool state / auto-backups | `…/ffxi/lsb/config.yaml`, `…/ffxi/lsb/backups` |
| Meshes, TLS certs | Docker named volumes `ffxi_navmeshes`, `ffxi_ximeshes`, `ffxi_certs` |

## Services and ports

| Service | Process | Ports (host) |
|---|---|---|
| `database` | MariaDB 12.3 | none (internal only) |
| `meshes` | one-shot, fills the mesh volumes | none |
| `database-update` | one-shot, `dbtool.py update` + sets `zone_settings.zoneip` | none |
| `connect` | `xi_connect` (login) | 54001/tcp, 54230/tcp, 54231/tcp |
| `search` | `xi_search` | 54002/tcp |
| `profile` | `xi_profile` | 51220/tcp, 51240/tcp |
| `world` | `xi_world` | none (ZMQ 54003 internal) |
| `map` | `xi_map` (zones) | 54230/udp |

Note that 54230 is used twice: TCP by `connect` and UDP by `map`.

## First run

1. **Dataset.** In the TrueNAS UI go to Datasets → `DataStore1/apps` → Add Dataset, name it `ffxi`, and choose the Apps preset. Then, in a TrueNAS shell:
   ```sh
   cd /mnt/DataStore1/apps/ffxi
   mkdir -p mariadb backups lsb/backups
   printf -- '- mysql_bin: ""\n- auto_backup: 1\n- auto_update_client: false\n- db_ver: ""\n' > lsb/config.yaml
   chown -R 1000:1000 lsb          # LSB runs as uid 1000 (xiadmin)
   chown 999:999 mariadb backups   # MariaDB runs as uid 999
   ```
   `config.yaml` must be a file before the first start. If it's missing, Docker creates a directory with that name and the update fails. `auto_backup: 1` makes dbtool dump the whole DB to `lsb/backups` before each update.
2. **Stack.** In Dockge (`http://192.168.1.217:31014`), go to + Compose, name it `ffxi`, and paste `docker-compose.yml`. In the `.env` box, paste `.env.example` with real passwords filled in (`openssl rand -base64 24 | tr -d '/+='`).
3. **Deploy.** The first start imports the full database (a few minutes). Watch the `database-update` log until it prints `zoneip set to 100.85.238.27` and exits 0. `map` starts last and takes a minute or two to load every zone.
4. **Check.** All long-running services should show healthy, and `meshes` and `database-update` should show *exited (0)*.
   ```sh
   docker compose -p ffxi ps -a
   docker compose -p ffxi logs -f map
   ```
5. **Create an account.** From the client (see below), run xiloader and choose **2 – Create New Account** (`ACCOUNT_CREATION` is on by default). If you want to stop friends from making extra accounts later, add `XI_LOGIN_ACCOUNT_CREATION: "false"` to the environment.

## Making a GM

After your first character exists:

```sh
cd /mnt/.ix-apps/app_mounts/dockge/stacks/ffxi
docker compose exec database sh -c 'mariadb -u root -p"$MARIADB_ROOT_PASSWORD" xidb \
  -e "UPDATE chars SET gmlevel = 4 WHERE charname = \"YourName\";"'
```

The change takes effect after you zone. From then on, use `!promote <name> <level>` in game to make other GMs. All commands are in [scripts/commands](https://github.com/LandSandBoat/server/tree/base/scripts/commands). Useful ones are `!godmode`, `!givegil`, `!zone`, `!speed` and `!togglegm`.

## Solo preset

The `# --- Solo preset` block in `docker-compose.yml` sets:
- EXP ×`EXP_RATE` (from `.env`, default 5).
- Stronger Trusts (Alter Ego Expo).
- All outpost warps.
- For **new** characters: subjob and advanced jobs unlocked, all maps, 80-slot inventory and satchel, no opening cutscene.

To change one, edit the value, then run `docker compose up -d`.

Characters created before the preset don't get the creation-time parts. To catch one up:
- **In game, as GM:**
  - `!addallmaps <name>`
  - `!setbag 80`
- **Jobs, while the character is logged out:** `UPDATE char_jobs SET unlocked = unlocked | 2097025 WHERE charid = <id>;` (subjob + PLD..SCH)

## Custom modules

`docker-compose.override.yml` (picked up automatically by `docker compose`) mounts the files in `modules/` into the **map** service, read-only:

- `modules/windcrest_skip_soa_intro.lua`: new characters skip the Seekers of Adoulin announcement cutscene. That cutscene ("Rumors from the West", SoA 1-1) plays on zone-in in N. San d'Oria, Bastok Markets and Windurst Woods until bits 0-2 of the SoA mission status are set. The module overrides `xi.player.charCreate` and sets those bits. SoA itself is untouched: players can still start it from the Tales' Beginning book.
- `modules/windcrest_trust_snake.lua`: reskins Trust: Rughadjeen as "Snake", a Galka Paladin tank. The spell still shows as Rughadjeen in the menu.
- `modules/windcrest_trust_party.lua`: lets players call 5 Trusts without the RoV key items Rhapsody in White and Crimson. On LSB those key items also add +30% EXP each, so instead of granting them, `xi.trust.canCast` is given a stand-in caster that reports having those two key items. Every other Trust rule is unchanged. Trusts take no EXP share.
- `modules/windcrest_trust_starter.lua`: on login (not zoning), teaches any missing spells of the standard Trust party (Rughadjeen "Snake", Mihli Aliapoh, Koru-Moru, Ayame, Ajido-Marujido) with one summary line, so `/exec party.txt` works for every character.
- `commands/quests.lua` (mounted as `scripts/commands/quests.lua`): `!quests [all]`, usable by any player. It runs the same section checks the server uses when you talk to an NPC, over every mission and quest, and prints one `[Quest] ...` line per thing the character can start or continue, with the NPC, zone and coordinates. Missions show only when current, with level gates for later expansions; with no nation mission active it points to the gate guard (Ambrotien in Southern San d'Oria, Rashid in Bastok Mines, Rakoh Buuma in Windurst Woods). The `questguide` add-on reads these lines.
- `modules/init.txt`: the image's own `modules/init.txt` with the Windcrest modules added. It's a static copy, so after an LSB image update, check the image's init.txt and copy any new default entries over.

The map server hot-reloads `scripts/commands` and modules, but new mounts need the container recreated. Apply with `sudo docker compose up -d map` (sudo because compose reads the root-only `.env`). The map log should show `=== Module: windcrest_skip_soa_intro ===`.

## Backups (mysqldump)

Manual dump to the dataset:

```sh
cd /mnt/.ix-apps/app_mounts/dockge/stacks/ffxi
docker compose exec database sh -c \
  'mariadb-dump -u root -p"$MARIADB_ROOT_PASSWORD" --single-transaction --routines --triggers xidb \
   | gzip > /backups/xidb-$(date +%Y%m%d-%H%M%S).sql.gz'
ls -lh /mnt/DataStore1/apps/ffxi/backups
```

Restore (stop the game services first):

```sh
docker compose stop connect search profile world map
gunzip -c /mnt/DataStore1/apps/ffxi/backups/xidb-YYYYMMDD-HHMMSS.sql.gz | \
  docker compose exec -T database sh -c 'mariadb -u root -p"$MARIADB_ROOT_PASSWORD" xidb'
docker compose up -d
```

For a nightly dump, add a TrueNAS Cron Job (System → Advanced → Cron Jobs) that runs the dump command. A periodic ZFS snapshot task on `DataStore1/apps/ffxi` is cheap extra cover.

## Updating the server

**Always dump the DB first.**

1. Run the manual dump above.
2. Pull the new images and recreate. `database-update` runs migrations, and dbtool makes its own pre-update dump in `lsb/backups`.
   ```sh
   cd /mnt/.ix-apps/app_mounts/dockge/stacks/ffxi
   docker compose pull
   docker compose up -d
   docker compose logs database-update
   ```
   In Dockge, the Update button does the same thing.
3. If `database-update` fails, the game services won't start. Read its log, then restore the dump if needed.

To hold a version, set `LSB_TAG` in `.env` to a specific tag or digest instead of `latest`.

### Refreshing meshes

Docker only copies meshes into the volumes when they're empty. To load a newer `ximeshes` image:

```sh
docker compose down
docker volume rm ffxi_navmeshes ffxi_ximeshes
docker compose pull meshes
docker compose up -d
```

## Client setup (Windows PC)

Source: [LSB wiki – Client Setup Windows](https://github.com/LandSandBoat/server/wiki/Client-Setup-Windows). The client lives only on the PC. Never put client files or DATs in this folder or any repo.

1. **Install FFXI.** Get the official US installer from PlayOnline, run `FFXIFullSetup_US.part1.exe`, then `FFXISetup.exe`.
2. **Update the client.** Updating needs an install that has logged in to retail at least once (a subscription, the free trial key, or a Return Home campaign). After that, you can update any time: delete `…\FINAL FANTASY XI\ROM\0\0.dat`, then open PlayOnline Viewer → Check Files → FINAL FANTASY XI → File Repair.
   **Copied install (no installer, like `G:\FFXI`)?** First run the files in `client-setup/` as admin:
   `register-ffxi.cmd` (install paths and COM registration), then import `pol-missing-keys.reg`
   (Interface, Language). Create `G:\data\win`, because POL writes temp files two folders above the viewer.
   Set windowed mode in `PlayOnlineViewer\polcfg\polcfg.exe`, then run `pol.exe` as admin.
   Import `ffxi-windowed.reg` too. FFXI's default fullscreen 640×480 makes the game quit silently right after login.
3. **Turn on DirectPlay.** Control Panel → Programs and Features → Turn Windows features on or off → Legacy Components → DirectPlay.
4. **Install Tailscale** on the PC and sign it in to the tailnet. It must show the RetroNAS HP (100.127.122.101). Friends need the HP (and the TrueNAS, for the download page) shared with them; see "Inviting friends" in the main README.
5. **Test with plain xiloader first.** Get the latest [xiloader release](https://github.com/LandSandBoat/xiloader/releases) and run it as admin:
   ```
   xiloader.exe --server 100.127.122.101
   ```
   Choose 2 to create an account, then 1 to log in.
6. **Ashita v4.** Get it from the Ashita Discord. Copy `config\boot\example-privateserver.ini` to `lsb.ini` and set:
   ```ini
   [ashita.boot]
   file       = C:\\ffxi\\xiloader.exe
   command    = --server 100.127.122.101
   gamemodule = ffximain.dll
   script     = default.txt
   args       =
   ```
   Make a shortcut with Target `C:\ffxi\Ashita-v4beta\Ashita-cli.exe lsb.ini` and Start in `C:\ffxi\Ashita-v4beta\`. Point Ashita at the **current** xiloader, not its bundled `pol.exe`. An old bootloader causes `wrong version number (SSL routines)` errors in the `connect` log.
   Windower works the same way: add a profile whose launcher is xiloader with `--server 100.127.122.101`.

### This PC's Ashita setup (works 2026-12-12)

- `G:\FFXI\Ashita` holds Ashita v4.3.1.1 with XIUI, tCrossBar and tHotBar.
- `config\boot\lsb.ini` launches `G:\FFXI\xiloader\xiloader.exe` (v3). Don't use Ashita's bundled `bootloader\pol.exe`: it's older and may not match the server's TLS login.
- `scripts\lsb.txt` loads the addons.
- Start the game with the desktop shortcut "FFXI (Nameless) - Ashita" (runs as admin).
- In-game commands: `/xiui`, `/tc`.

## Troubleshooting

### "lobbyview_parse / view_session: The server must be updated to support this client version"

The retail client updated (Square Enix patches about monthly) before LSB raised `CLIENT_VER`. This image has `CLIENT_VER = 30261204_0` with `VER_LOCK = 2` (that version or newer is allowed). Login fails when the client is newer than the server supports.

Fix:
1. Run the [updating](#updating-the-server) steps: dump the DB, then `docker compose pull && docker compose up -d`. LSB usually supports a new client within a day or two.
2. If no new image exists yet, wait. Watch for `CLIENT_VER` changes in [settings/default/login.lua](https://github.com/LandSandBoat/server/blob/base/settings/default/login.lua) or on the LSB Discord.
3. Don't set an older `VER_LOCK`, and don't try to downgrade the client. LSB warns that locking to old versions breaks things.

The reverse error, *"The client must be updated…"*, means the client is older than the server. Update it through PlayOnline Check Files (client step 2).

### Other problems

| Symptom | Likely cause |
|---|---|
| Login works, then hangs or disconnects when entering the world | `zone_settings.zoneip` is wrong. Check that `ZONE_IP` is the Tailscale IP and re-run `docker compose up -d database-update`. |
| Friend can't connect at all | Their device isn't on the tailnet or can't see the RetroNAS HP. Have them `ping 100.127.122.101`. |
| `database-update` exits non-zero | Read its log. Check that `lsb/config.yaml` is a file owned by 1000. |
| xiloader says "Profile loaded.", then "Closing..." about 5 s later; no FFXI window | FFXI quits during graphics startup, before contacting the lobby (54001). Import `client-setup/ffxi-windowed.reg` (windowed 1280×720) and run xiloader **as admin**. Without admin the game ignores its registry settings (`xiloader --diagnose` warns about this). |
| Game hangs on entering the world, but `map` shows healthy | xi_map's watchdog fired and the process hung. The map healthcheck now kills it after 3 s without CPU progress, and Docker restarts it. To recover by hand: `docker compose restart map`. |
| Game closes silently during a new character's opening cutscene | Skip it: take a dump first, then `UPDATE char_vars SET value=0 WHERE charid=<id> AND varname='HQuest[newCharacterCS]notSeen';` while the character is logged out. You lose the Adventurer's Coupon. |
| `map` restarts in a loop | Check the meshes ran: `docker compose logs meshes` should show non-zero file counts. |

## Hosting (moved 2026-12-13)

The server now runs on the RetroNAS HP. The compose stack is at `/opt/ffxi` (ssh alias `retronas`; run `docker compose` from that folder), and the data is in `/data/ffxi/{mariadb,lsb,backups}`. Only two `.env` values changed in the move: `FFXI_DATA=/data/ffxi` and `ZONE_IP=100.127.122.101`. The pre-move dump is `backups/pre-move-to-hp-20261213-1734.sql`.

The deploy steps above still describe the original TrueNAS/Dockge install. That TrueNAS stack and its datasets were **deleted on 2026-12-13**. A final backup (`ffxi-truenas-final-20261213.tgz`) is kept in `/data/ffxi/backups` on the HP and in `G:\FFXI\server-backups` on the PC.
