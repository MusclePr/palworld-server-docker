---
sidebar_position: 3
---

# Workshop Mods and UE4SS and PalSchema Setup

This guide provides a safe and repeatable workflow for running Workshop mods and UE4SS and PalSchema on the Windows server path.

## About `-nosteam` / `NOSTEAM`

The official Palworld server documentation does not explicitly mention `-nosteam`.

It appears to be used when maintaining existing save data, though the details are unclear.

Because of that, treat `NOSTEAM` as an operational compatibility option and validate behavior
in your own environment when you enable it.

## Recommended base example

Start from the included example:

* [examples/mods/compose.yaml](https://github.com/thijsvanloef/palworld-server-docker/blob/main/examples/mods/compose.yaml)

The example includes all mod-related environment variables.

## Choose mod source(s)

You can combine these methods:

A. Workshop IDs via environment variable
B. Workshop IDs via file
C. NativeMods folders under `/palworld/Mods/NativeMods`

### Method A: Workshop IDs in environment variable

Set a comma-separated list:

```yaml
environment:
  MOD_IDS: "3625280368,3625287786"
```

### Method B: Workshop IDs in file

Create `/palworld/Mods/workshop-mods.txt` and place one ID per line.

Example:

```text
3625280368
3625287786
```

If you manage IDs in file, leave `MOD_IDS` empty.

### Method C: NativeMods folders

Place extracted native mod folders under:

```text
/palworld/Mods/NativeMods/<mod_name>/...
```

At startup and periodic sync, mod files are deployed to the active runtime path.

## Package ownership and updates

Mod deployment state is stored in `/palworld/Mods/.state.json`.
Schema version 3 tracks stable package identities and the owners of each runtime file.
Removing one Workshop ID or NativeMods directory removes only that package's ownership;
files still owned by another package remain active.

When packages provide identical content for the same file, they share an ownership layer.
If they provide different content, the later deployment takes precedence.
The previous content is backed up under `/palworld/Mods/.state-backups` and restored when the winning package is removed.
Keep the `/palworld` volume, including this backup directory, persistent.

Files edited outside the mod updater are detected by content hash and preserved as the baseline when ownership changes.
If an update is interrupted, the next update attempts to recover or resume its journal before applying another change.

The first update from schema version 2 performs a one-time cleanup and rebuild from the currently requested mod set.
This may temporarily remove previously deployed files during that update.
Keep the server's `/palworld` volume intact until the migration completes successfully.

## Install latest UE4SS Palworld (default)

To auto-download and deploy the UE4SS Palworld latest package:

```yaml
environment:
  MOD_URL_UE4SS: ""
```

## Secure Workshop authentication (no password env)

For paid/private Workshop items, do not put Steam password in compose or dotenv.

Use this flow:

1. Set `STEAM_USERNAME` in `compose.yaml`
2. run `steam-login` once to save the login credentials to the `/palworld` volume.
3. Restart the server.

Example:

```bash
cd examples/mods
./save-login-credential.sh
docker compose up -d
```

The helper stores account metadata in `.steam-login-user` under the `/palworld/.steam/`.
This file is managed automatically by the helper script and usually does not require manual edits.

### DepotDownloader fallback

If SteamCMD fails, the updater tries DepotDownloader. Set `USE_DEPOT_DOWNLOADER=true`
to use it directly for both server and Workshop downloads. DepotDownloader has its
own login and cannot use the SteamCMD credentials saved by `steam-login`. Even a
public item may require a Steam account that owns Palworld; anonymous access can fail.

To prepare its login, approve Steam Guard interactively. The default Workshop ID
is PalSchema (`3625280368`):

```bash
docker compose run --rm -it palworld steam-login --depot
```

This uses `STEAM_USERNAME` or the previously saved SteamCMD username. To specify a
username explicitly while keeping the default ID, use `steam-login --depot USERNAME`.
If PalSchema is unavailable to the account, specify another accessible Workshop ID:
`steam-login --depot WORKSHOP_ID [USERNAME]`.

To save both SteamCMD and DepotDownloader logins in one command, run
`steam-login --all [WORKSHOP_ID] [USERNAME]`. When `STEAM_PASSWORD` is not set,
this command prompts once for the password. Steam Guard approval may still be
required separately for each tool. If the second login fails, the saved SteamCMD
login remains available and the command reports the partial failure.

Both `--depot` and `--all` accept `STEAM_PASSWORD` when supplied. This avoids
the password prompt but passes the password to the tools as a process argument,
which may be visible to other users on the host. `--all` also passes its
interactively entered password this way. For greater privacy, run the two login
commands separately without `STEAM_PASSWORD`. Do not persist the password in
compose or dotenv files.

Keep `/palworld/.steam/depot-downloader` persistent and private:
it contains DepotDownloader's saved authentication. The updater uses this login
without prompting; if it expires, reset it and repeat the command. If SteamCMD uses
an account, the DepotDownloader username must match it.

To remove only the DepotDownloader login, run `steam-login --depot-reset` in
the container. The existing `steam-login --reset` removes only SteamCMD's login.
DepotDownloader downloads each requested item into a fresh cache on every sync,
including update checks, so allow for the extra bandwidth and disk space.

## Automatic update checks

Set `MOD_UPDATE_CRON_EXPRESSION` to a cron expression to schedule periodic Workshop mod synchronization.

## Verify expected logs

Healthy sync typically includes:

* `Syncing workshop mods`
* `Logging in using cached credentials`
* `Success. Downloaded item ...`
* `Mod changes detected` (only when effective changes are found)

## Troubleshooting quick checks

1. Workshop download fails

    Check whether `/palworld` is persisted
    and whether one-time login was completed with `steam-login`.
    If DepotDownloader is used, also complete `steam-login --depot` with an
    accessible item and verify that the account owns Palworld and can access it.
    See `examples/mods/save-login-credential.sh`

2. Files downloaded but mod not active

    Confirm deployed files appear under `Pal/Binaries/Win64/ue4ss/Mods`.

3. Steam credentials prompts keep returning

    Re-run `steam-login` and complete Steam Guard approval,
    then restart the container.
    See `examples/mods/save-login-credential.sh`
