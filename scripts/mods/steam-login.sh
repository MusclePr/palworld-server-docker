#!/bin/bash
# usage:
# A) If compose.yaml does not exist:
#    docker run --rm -it -v /path/to/palworld:/palworld thijsvanloef/palworld-server-docker:latest steam-login [username]
# B) If compose.yaml exists:
#    docker compose run --rm -i palworld steam-login [username]
# C) If the container is already running:
#    docker exec -itu steam palworld-server steam-login [username]

set -euo pipefail
# Do not expose passwords in shell trace output.
set +x

# If running as root, switch to the steam user
if [ "$(id -u)" -eq 0 ]; then
  exec setpriv --reuid=steam --regid=steam --init-groups -- "$0" "$@"
fi

STEAM_HOME="/palworld/.steam"
STEAM_LOGIN_USER_FILE="${STEAM_HOME}/.steam-login-user"
steamcmd_bin="${steamcmd_bin:-/home/steam/steamcmd/steamcmd.sh}"
# shellcheck source=scripts/mods/depot_downloader.sh
source "/home/steam/server/mods/depot_downloader.sh"

# The /palworld/.steam directory must exist.
if [ ! -d "${STEAM_HOME}" ]; then
  echo "ERROR: ${STEAM_HOME} directory does not exist."
  echo "Please mount your Palworld server directory to /palworld in the container."
  exit 1
fi

SteamCMD_login() {
  local steam_user="$1"
  local steam_password="$2"
  local -a login_params=("+login" "${steam_user}")

  echo "Steam session volume: ${STEAM_HOME}"
  echo "Logging in to Steam as: ${steam_user}"
  if [ -n "${steam_password}" ]; then
    echo "Using provided Steam password."
    login_params+=("${steam_password}")
  else
    echo "No Steam password provided. You will be prompted to enter it interactively."
  fi
  login_params+=("+quit")
  if ! "${steamcmd_bin}" "${login_params[@]}"; then
    echo "ERROR: SteamCMD login failed." >&2
    return 1
  fi
  if ! printf '%s\n' "${steam_user}" > "${STEAM_LOGIN_USER_FILE}"; then
    echo "ERROR: Failed to save SteamCMD login user." >&2
    return 1
  fi
  echo "Steam session is ready."
  echo "Saved login user file: ${STEAM_LOGIN_USER_FILE}"
}

DepotDownloader_login() (
  local mod_id="$1"
  local steam_user="$2"
  local steam_password="$3"
  local -a login_params=(-app 1623730 -pubfile "${mod_id}" -username "${steam_user}" -remember-password)

  DepotDownloader_prepareHome || return 1
  login_dir="$(mktemp -d "${STEAM_HOME}/.depot-login.XXXXXX")" || return 1
  trap 'rm -rf "${login_dir}"' EXIT
  if [ -n "${steam_password}" ]; then
    login_params+=(-password "${steam_password}")
  fi
  login_params+=(-dir "${login_dir}")
  echo "Log in to DepotDownloader and approve Steam Guard if requested."
  if ! DepotDownloader_run "${login_params[@]}"; then
    echo "ERROR: DepotDownloader login or download failed." >&2
    return 1
  fi
  if [ -z "$(find "${login_dir}" -path "${login_dir}/.DepotDownloader" -prune -o -type f -print -quit)" ]; then
    echo "ERROR: DepotDownloader did not download Workshop item ${mod_id}." >&2
    return 1
  fi
  if [ ! -d "${depot_downloader_home}/.local/share/IsolatedStorage" ] ||
     [ -z "$(find "${depot_downloader_home}/.local/share/IsolatedStorage" -name account.config -type f -size +0c -print -quit)" ]; then
    echo "ERROR: DepotDownloader did not save its authentication settings." >&2
    return 1
  fi
  if ! printf '%s\n' "${steam_user}" > "${depot_downloader_home}/login-user"; then
    echo "ERROR: Failed to save DepotDownloader login user." >&2
    return 1
  fi
  echo "DepotDownloader login is ready for ${steam_user}."
)

case "${1:-}" in
  --depot|--all)
    mode="$1"
    shift
    mod_id="3625280368"  # Use the PalSchema workshop ID as the default
    if [[ "${1:-}" =~ ^[0-9]+$ ]]; then
      mod_id="$1"
      shift
    elif [ "$#" -gt 1 ] && [ -z "$1" ]; then
      shift
    fi
    steam_user="${1:-${STEAM_USERNAME:-}}"
    if [ -z "${steam_user}" ] && [ -s "${STEAM_LOGIN_USER_FILE}" ]; then
      steam_user="$(head -n1 "${STEAM_LOGIN_USER_FILE}")"
    fi
    if [ "$#" -gt 1 ] || [ -z "${steam_user}" ] || [ "${steam_user}" = "anonymous" ]; then
      echo "Usage: steam-login ${mode} [workshop-id] [username]" >&2
      exit 1
    fi
    steam_password="${STEAM_PASSWORD:-}"
    if [ "${mode}" = "--all" ]; then
      if [ -z "${steam_password}" ]; then
        if [ ! -t 0 ]; then
          echo "ERROR: --all requires STEAM_PASSWORD or an interactive terminal." >&2
          exit 1
        fi
        if ! IFS= read -r -s -p "Steam password: " steam_password; then
          echo >&2
          echo "ERROR: Failed to read Steam password." >&2
          exit 1
        fi
        echo
        if [ -z "${steam_password}" ]; then
          echo "ERROR: Steam password cannot be empty." >&2
          exit 1
        fi
      fi
      if ! SteamCMD_login "${steam_user}" "${steam_password}"; then
        exit 1
      fi
    fi
    if ! DepotDownloader_login "${mod_id}" "${steam_user}" "${steam_password}"; then
      if [ "${mode}" = "--all" ]; then
        echo "ERROR: SteamCMD login was saved, but DepotDownloader login failed." >&2
      fi
      exit 1
    fi
    exit 0
    ;;
  --depot-reset)
    echo "Wiping DepotDownloader authentication: ${depot_downloader_home}"
    rm -rf "${depot_downloader_home}"
    exit 0
    ;;
  --reset)
    echo "Wiping existing Steam session volume: ${STEAM_HOME}"
    rm -rf "${STEAM_HOME}"/config/*.vdf "${STEAM_LOGIN_USER_FILE}" 2>/dev/null || true
    exit 0
    ;;
  --help)
    echo "Usage: docker run --rm -it -v /path/to/palworld:/palworld thijsvanloef/palworld-server-docker:latest steam-login [username]"
    echo "Options:"
    echo "  --reset   Wipe existing Steam session volume and exit."
    echo "  --depot [workshop-id] [username]  Save a DepotDownloader login (default ID: 3625280368)."
    echo "  --all [workshop-id] [username]    Save SteamCMD and DepotDownloader logins."
    echo "  --depot-reset  Wipe the DepotDownloader login."
    echo "  --help    Show this help message and exit."
    exit 0
    ;;
  *)
    STEAM_USERNAME="${1:-${STEAM_USERNAME:-}}"
    STEAM_PASSWORD="${2:-${STEAM_PASSWORD:-}}"
    ;;
esac

# The STEAM_USERNAME environment variable must be set.
if [ -z "${STEAM_USERNAME:-}" ] || [ "${STEAM_USERNAME}" = "anonymous" ]; then
  echo "Please set STEAM_USERNAME to your Steam account name."
  exit 1
fi

SteamCMD_login "${STEAM_USERNAME}" "${STEAM_PASSWORD:-}"
