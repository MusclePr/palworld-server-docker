#!/bin/bash

# shellcheck source=scripts/autopause/functions.sh
source "/home/steam/server/autopause/functions.sh"

#
# Get the inheritable network capabilities for the current process.
#
APInit_getInheritableNetCaps() {
    local -r cap_eff_hex=$(awk '/CapEff/ {print $2}' /proc/self/status)
    local -r cap_eff=$((16#${cap_eff_hex}))
    local -r cap_prm_hex=$(awk '/CapPrm/ {print $2}' /proc/self/status)
    local -r cap_prm=$((16#${cap_prm_hex}))
    local -a caps=()
    local caps_csv
    if (( cap_eff & cap_prm & 0x1000 )); then
        caps+=("+net_admin")
    fi
    if (( cap_eff & cap_prm & 0x2000 )); then
        caps+=("+net_raw")
    fi
    caps_csv=$(IFS=, ; echo "${caps[*]}")
    echo "${caps_csv}"
}

#
# Check if the current process has the necessary capabilities for AUTO_PAUSE.
#
APInit_checkCapabilities() {
    local -a su_steam=()
    if [ "$(id -u)" -eq 0 ]; then
        local -r inh_caps=$(APInit_getInheritableNetCaps)
        if [ -n "${inh_caps}" ]; then
            LogInfo "Inheritable network capabilities: ${inh_caps}"
            FORCE_CAPS=("--inh-caps=${inh_caps}" "--ambient-caps=${inh_caps}")
        fi
        su_steam=("setpriv" "--reuid=steam" "--regid=steam" "--init-groups" "${FORCE_CAPS[@]}" "--")
    fi
    "${su_steam[@]}" /usr/local/sbin/knockd-ctl check
}

#
# Validate the AUTO_PAUSE prerequisites and capabilities.
#
if isTrue "${AUTO_PAUSE_ENABLED}"; then
    LogAction "Initializing AUTO_PAUSE"

    if ! PlayerLogging_isEnabled; then
        LogError "AUTO_PAUSE requires ENABLE_PLAYER_LOGGING=True and REST_API_ENABLED=True."
        exit 1
    fi

    if ! APInit_checkCapabilities; then
        LogError "No configured AUTO_PAUSE packet monitor could be started. Check its configuration and capabilities (NET_RAW for knockd; NET_RAW and NET_ADMIN for NFLOG)."
        LogError "See NOTE: https://palworld-server-docker.loef.dev/guides/automatic-server-pausing#network-interface-configuration"
        exit 1
    fi

    # shellcheck source=scripts/autopause/community/init.sh
    source "/home/steam/server/autopause/community/init.sh"
fi
