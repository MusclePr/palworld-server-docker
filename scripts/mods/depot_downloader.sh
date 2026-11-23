#!/bin/bash

depot_downloader_home="/palworld/.steam/depot-downloader"

DepotDownloader_prepareHome() {
    if ! (umask 077; mkdir -p "${depot_downloader_home}"); then
        echo "Failed to create DepotDownloader authentication directory." >&2
        return 1
    fi
    if ! chmod 700 "${depot_downloader_home}"; then
        echo "Failed to secure DepotDownloader authentication directory." >&2
        return 1
    fi
}

DepotDownloader_run() (
    umask 077
    ulimit -c 0
    export HOME="${depot_downloader_home}"
    export XDG_DATA_HOME="${depot_downloader_home}/.local/share"
    DepotDownloader "$@"
)
