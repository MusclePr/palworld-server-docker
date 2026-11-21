#!/bin/bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${repo_root}/scripts/backup_paths.sh"

fail() {
    echo "test failure: $*" >&2
    exit 1
}

LogError() {
    echo "$*" >&2
}

test_root="$(mktemp -d)"
trap 'rm -rf "${test_root}"' EXIT
pal_root="${test_root}/Pal"
backup_dir="${test_root}/backups"
config_file="${backup_dir}/backup-paths.txt"
mkdir -p \
    "${pal_root}/Saved/SaveGames" \
    "${pal_root}/Saved/old/backup" \
    "${pal_root}/Binaries/Win64/PalDefender/Config" \
    "${pal_root}/Binaries/Win64/PalDefender/backup" \
    "${pal_root}/Binaries/Win64/PalDefender/Unlisted" \
    "${backup_dir}"
BackupPaths_load "${backup_dir}/missing-paths.txt" "${pal_root}" || fail "missing optional allowlist was rejected"
[ "${#BACKUP_PATHS[@]}" -eq 0 ] || fail "missing optional allowlist added paths"
printf 'world\n' > "${pal_root}/Saved/SaveGames/world.sav"
printf 'old backup\n' > "${pal_root}/Saved/old/backup/old.sav"
printf 'whitelist\n' > "${pal_root}/Binaries/Win64/PalDefender/Whitelist.json"
printf 'config\n' > "${pal_root}/Binaries/Win64/PalDefender/Config/config.json"
printf 'mod backup\n' > "${pal_root}/Binaries/Win64/PalDefender/backup/settings.json"
printf 'not backed up\n' > "${pal_root}/Binaries/Win64/PalDefender/Unlisted/ignored.dll"
printf 'space\n' > "${pal_root}/Binaries/Win64/PalDefender/settings file.txt"
cat > "${config_file}" <<'EOF'
# Paths are relative to /palworld/Pal.
Binaries/Win64/PalDefender/Whitelist.json
Binaries/Win64/PalDefender/Config/
Binaries/Win64/PalDefender/backup/settings.json
Binaries/Win64/PalDefender/settings file.txt
EOF

BackupPaths_load "${config_file}" "${pal_root}" || fail "valid allowlist was rejected"
[ "${#BACKUP_PATHS[@]}" -eq 4 ] || fail "allowlist entries were not loaded"

archive="${backup_dir}/test.tar.gz"
BackupPaths_createArchive "${archive}" "${pal_root}" || fail "archive creation failed"
archive_members="$(tar -tzf "${archive}")"
[[ "${archive_members}" == *"Saved/SaveGames/world.sav"* ]] || fail "Saved/ was not archived"
[[ "${archive_members}" == *"Binaries/Win64/PalDefender/Whitelist.json"* ]] || fail "listed file was not archived"
[[ "${archive_members}" == *"Binaries/Win64/PalDefender/Config/config.json"* ]] || fail "listed directory was not archived recursively"
[[ "${archive_members}" == *"Binaries/Win64/PalDefender/backup/settings.json"* ]] || fail "listed MOD path named backup was excluded"
[[ "${archive_members}" == *"Binaries/Win64/PalDefender/settings file.txt"* ]] || fail "path containing spaces was not archived"
[[ "${archive_members}" != *"ignored.dll"* ]] || fail "unlisted file was archived"
[[ "${archive_members}" != *"Saved/old/backup/"* ]] || fail "existing Saved backup exclusion changed"

no_saved_archive="${backup_dir}/no-saved.tar.gz"
tar -czf "${no_saved_archive}" -C "${pal_root}" "Binaries/Win64/PalDefender/Whitelist.json"
if BackupPaths_validateArchive "${no_saved_archive}"; then
    fail "archive without Saved/ was accepted"
fi

extracted_root="${test_root}/extracted"
restore_root="${test_root}/restore"
mkdir -p "${extracted_root}" "${restore_root}/Binaries/Win64/PalDefender"
BackupPaths_extractArchive "${archive}" "${extracted_root}" || fail "valid archive could not be extracted"
mkdir -p "${restore_root}/Binaries/Win64/PalDefender"
printf 'newer value\n' > "${restore_root}/Binaries/Win64/PalDefender/Whitelist.json"
printf 'unlisted value\n' > "${restore_root}/Binaries/Win64/PalDefender/unlisted.json"
BackupPaths_restoreExtraPaths "${extracted_root}" "${restore_root}"
[ "$(cat "${restore_root}/Binaries/Win64/PalDefender/Whitelist.json")" = "whitelist" ] || fail "listed MOD file was not restored"
[ "$(cat "${restore_root}/Binaries/Win64/PalDefender/unlisted.json")" = "unlisted value" ] || fail "restore removed an unlisted file"

BACKUP_PATHS=()
legacy_archive="${backup_dir}/legacy.tar.gz"
tar -zcf "${legacy_archive}" --exclude "backup" -C "${pal_root}" "Saved/" || fail "legacy-style archive creation failed"
legacy_members="$(tar -tzf "${legacy_archive}")"
[[ "${legacy_members}" == *"Saved/SaveGames/world.sav"* ]] || fail "legacy-style archive omitted Saved/"
[[ "${legacy_members}" != *"Binaries/"* ]] || fail "empty allowlist included MOD files"
legacy_extracted="${test_root}/legacy-extracted"
legacy_restore="${test_root}/legacy-restore"
mkdir -p "${legacy_extracted}" "${legacy_restore}"
BackupPaths_extractArchive "${legacy_archive}" "${legacy_extracted}" || fail "legacy-style archive was not restorable"
BackupPaths_restoreExtraPaths "${legacy_extracted}" "${legacy_restore}"
[[ ! -e "${legacy_restore}/Binaries" ]] || fail "legacy restore created MOD paths"

for invalid_path in "/etc/passwd" "../outside" "Binaries/../Saved"; do
    printf '%s\n' "${invalid_path}" > "${config_file}"
    if BackupPaths_load "${config_file}" "${pal_root}"; then
        fail "unsafe allowlist path was accepted: ${invalid_path}"
    fi
done

printf '%s\n' "Binaries/Win64/PalDefender/missing.json" > "${config_file}"
if BackupPaths_load "${config_file}" "${pal_root}"; then
    fail "missing allowlist path was accepted"
fi

outside_root="${test_root}/outside"
mkdir -p "${outside_root}"
ln -s "${outside_root}" "${pal_root}/external"
printf '%s\n' "external" > "${config_file}"
if BackupPaths_load "${config_file}" "${pal_root}"; then
    fail "symlink escaping the Pal root was accepted"
fi

printf '%s\n' "Binaries/Win64/PalDefender/Config" "Binaries/Win64/PalDefender/Config/config.json" > "${config_file}"
if BackupPaths_load "${config_file}" "${pal_root}"; then
    fail "overlapping allowlist paths were accepted"
fi

unsafe_archive="${backup_dir}/unsafe.tar.gz"
python3 - "${unsafe_archive}" <<'PY'
import io
import sys
import tarfile

with tarfile.open(sys.argv[1], "w:gz") as archive:
    member = tarfile.TarInfo("../outside.txt")
    contents = b"unsafe"
    member.size = len(contents)
    archive.addfile(member, io.BytesIO(contents))
PY
if BackupPaths_validateArchive "${unsafe_archive}"; then
    fail "archive path traversal was accepted"
fi

echo "backup path tests passed"
