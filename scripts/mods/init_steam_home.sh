#!/bin/bash

if [[ "$(id -u)" -eq 0 ]]; then
    exec setpriv --reuid=steam --regid=steam --init-groups -- "$0" "$@"
fi

# shellcheck source=scripts/helper_functions.sh
source "/home/steam/server/helper_functions.sh"

init_steam_home() {
    # Redirect Steam home to persistent volume.
    local steam_org_home="/home/steam/Steam"
    local steam_new_home="/palworld/.steam"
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
    mkdir -p /palworld/.steam/package
    chmod o+w /palworld/.steam/package
}

LogAction "Initializing Steam home"
init_steam_home
