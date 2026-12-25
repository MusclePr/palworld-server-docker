#!/bin/bash

#======================================================================
# This script is intended to be sourced by the main init.sh script.
#======================================================================

init_steam_home() {
    # Redirect Steam home to persistent volume.
    local -r steam_org_home="/home/steam/Steam"
    local -r steam_new_home="/palworld/.steam"
    if [ ! -L "${steam_org_home}" ] && [ -d "${steam_org_home}" ]; then
        LogInfo "Redirecting Steam home from ${steam_org_home} to ${steam_new_home}"
        mkdir -p "${steam_new_home}"
        cp -auv "${steam_org_home}"/. "${steam_new_home}/" 2>/dev/null || true
        rm -rf "${steam_org_home}"
        ln -sfn "${steam_new_home}" "${steam_org_home}"
    elif [ ! -e "${steam_org_home}" ]; then
        LogInfo "Creating Steam home at ${steam_new_home} and linking to ${steam_org_home}"
        mkdir -p "${steam_new_home}"
        ln -sfn "${steam_new_home}" "${steam_org_home}"
    elif [ -L "${steam_org_home}" ] && [ -d "${steam_new_home}" ]; then
        LogInfo "Steam home already redirected to ${steam_new_home}"
    else
        LogError "Unexpected state: ${steam_org_home} is a symlink but ${steam_new_home} does not exist or is not a directory."
        exit 1
    fi
    mkdir -p "${steam_new_home}/package"

    # the Steam directory must be owned by the "steam" user.
    local -r owner="steam:steam"
    local -r base_dir="${steam_new_home}"
    local -ar check_dirs=("${base_dir}/" "${base_dir}/package")
    if [ "$(stat -c '%U:%G' "${check_dirs[@]}" | uniq)" != "${owner}" ]; then
        LogInfo "Updating ownership of ${base_dir} and its contents to ${owner}"
        chown -R ${owner} "${base_dir}"
    fi
}

init_wine_dir() {
    if [ "$(id -u)" -eq 0 ]; then
        # Fix WINEPREFIX top-level ownership (O(1), non-recursive).
        # Wine refuses to use a prefix whose directory is not owned by the running user.
        if [ -d "${WINEPREFIX:-/opt/wine}" ]; then
            chown "steam:wine" "${WINEPREFIX:-/opt/wine}" 2>/dev/null \
                || chown "steam:steam" "${WINEPREFIX:-/opt/wine}" 2>/dev/null || true
        fi
    fi
}

LogAction "Initializing Steam home"
init_steam_home
init_wine_dir
