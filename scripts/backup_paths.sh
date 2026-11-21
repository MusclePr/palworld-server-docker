#!/bin/bash

# Extra archive entries relative to the Pal root; Saved/ is always included separately.
BACKUP_PATHS=()

BackupPaths_load() {
    local config_file="$1"
    local root="$2"
    local root_real
    local entry
    local component
    local resolved
    local relative
    local duplicate
    local existing
    local -a components

    BACKUP_PATHS=()
    # Keep Saved-only backups as the default when users have no allowlist.
    if [[ ! -e "$config_file" && ! -L "$config_file" ]]; then
        return 0
    fi
    if [[ ! -f "$config_file" || ! -r "$config_file" ]]; then
        LogError "Backup path list is not a readable regular file: ${config_file}"
        return 1
    fi

    root_real=$(realpath -e -- "$root") || {
        LogError "Backup root does not exist: ${root}"
        return 1
    }

    while IFS= read -r entry || [[ -n "$entry" ]]; do
        entry="${entry#"${entry%%[![:space:]]*}"}"
        entry="${entry%"${entry##*[![:space:]]}"}"
        if [[ -z "$entry" || "$entry" == \#* ]]; then
            continue
        fi
        if [[ "$entry" == /* ]]; then
            LogError "Backup paths must be relative to ${root}: ${entry}"
            return 1
        fi

        IFS='/' read -r -a components <<< "$entry"
        for component in "${components[@]}"; do
            if [[ -z "$component" || "$component" == "." || "$component" == ".." ]]; then
                LogError "Invalid component in backup path: ${entry}"
                return 1
            fi
        done

        # Resolve symlinks before checking containment so a link cannot escape the Pal root.
        resolved=$(realpath -e -- "${root_real}/${entry}" 2>/dev/null) || {
            LogError "Configured backup path does not exist: ${entry}"
            return 1
        }
        case "$resolved" in
            "${root_real}"/*) relative="${resolved#"${root_real}/"}" ;;
            *)
                LogError "Configured backup path escapes ${root}: ${entry}"
                return 1
                ;;
        esac
        if [[ "$relative" == "Saved" || "$relative" == Saved/* ]]; then
            continue
        fi

        # Avoid archiving the same tree twice through parent and child entries.
        if [[ -d "$resolved" ]]; then
            relative+="/"
        fi
        duplicate=false
        for existing in "${BACKUP_PATHS[@]}"; do
            if [[ "$existing" == "$relative" ]]; then
                duplicate=true
                break
            fi
            if [[ "${existing%/}" == "${relative%/}/"* || "${relative%/}" == "${existing%/}/"* ]]; then
                LogError "Overlapping backup paths are not allowed: ${existing} and ${relative}"
                return 1
            fi
        done
        if [[ "$duplicate" != true ]]; then
            BACKUP_PATHS+=("$relative")
        fi
    done < "$config_file"
}

BackupPaths_createArchive() {
    local archive="$1"
    local root="$2"
    local root_real
    local excluded_path
    local relative_excluded_path
    local -a exclude_args=()

    root_real=$(realpath -e -- "$root") || {
        LogError "Backup root does not exist: ${root}"
        return 1
    }
    if [[ ! -d "${root_real}/Saved" ]]; then
        LogError "Saved/ does not exist under backup root: ${root}"
        return 1
    fi
    # Preserve the old Saved/ backup exclusion without excluding MOD paths named "backup".
    while IFS= read -r -d '' excluded_path; do
        relative_excluded_path="${excluded_path#"${root_real}/"}"
        exclude_args+=(--exclude="$relative_excluded_path")
    done < <(find "${root_real}/Saved" -name backup -print0)

    (
        cd "$root_real" || exit 1
        tar -zcf "$archive" --no-wildcards "${exclude_args[@]}" -- "Saved/" "${BACKUP_PATHS[@]}"
    )
}

BackupPaths_validateArchive() {
    local archive="$1"
    local members
    local member
    local component
    local has_saved=false
    local -a components

    if ! members=$(tar -tzf "$archive"); then
        LogError "Unable to read backup archive: ${archive}"
        return 1
    fi

    # Normalize tar's optional ./ prefix before rejecting paths that leave the extraction root.
    while IFS= read -r member; do
        [[ -n "$member" ]] || continue
        if [[ "$member" == /* ]]; then
            LogError "Backup archive contains an absolute path: ${member}"
            return 1
        fi
        while [[ "$member" == ./* ]]; do
            member="${member#./}"
        done
        if [[ "$member" == "Saved/" || "$member" == Saved/* ]]; then
            has_saved=true
        fi
        member="${member%/}"
        IFS='/' read -r -a components <<< "$member"
        for component in "${components[@]}"; do
            if [[ "$component" == ".." ]]; then
                LogError "Backup archive contains a path outside its root: ${member}"
                return 1
            fi
        done
    done <<< "$members"
    if [[ "$has_saved" != true ]]; then
        LogError "Backup archive does not contain Saved/."
        return 1
    fi
}

BackupPaths_extractArchive() {
    local archive="$1"
    local destination="$2"

    # Validate before extraction and do not apply ownership or permission metadata from the archive.
    BackupPaths_validateArchive "$archive" || return 1
    tar -xzf "$archive" -C "$destination" --no-same-owner --no-same-permissions
}

BackupPaths_restoreExtraPaths() {
    local extracted_root="$1"
    local restore_root="$2"
    local backup_entry

    # Saved/ is replaced separately to preserve its existing restore and rollback behavior.
    while IFS= read -r -d '' backup_entry; do
        if [[ "$backup_entry" != "${extracted_root}/Saved" ]]; then
            cp -rf -- "$backup_entry" "$restore_root/"
        fi
    done < <(find "$extracted_root" -mindepth 1 -maxdepth 1 -print0)
}
