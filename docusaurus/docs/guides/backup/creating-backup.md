---
sidebar_position: 1
---

# Creating a backup

To create a backup of the game's save at the current point in time, use the command:

```bash
docker exec palworld-server backup
```

This will create a backup at `/palworld/backups/`

The server will run a save before the backup if rcon is enabled.

## Include MOD configuration files

Backups always include `Saved/`. To include MOD settings stored elsewhere under
`/palworld/Pal`, create `/palworld/backups/backup-paths.txt` and list the
desired paths relative to `/palworld/Pal`, one per line:
With the included Compose bind mount, create or edit
`./palworld/backups/backup-paths.txt` on the host.

```text
Binaries/Win64/PalDefender/Whitelist.json
Binaries/Win64/PalDefender/Banlist.json
Binaries/Win64/PalDefender/Config.json
```

Blank lines and lines starting with `#` are ignored. A directory entry includes
all files under that directory, including non-configuration files. Prefer
listing individual settings files when only those files should be backed up.
Use literal paths; wildcard patterns are not supported.
If a configured path does not exist, the backup fails and reports the missing
path. Files outside the paths stored in an archive are not changed when it is
restored.
