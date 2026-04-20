#!/bin/bash
# Quality preset → max vertical resolution (px).

quality_to_resolution() {
    case "$1" in
        SD)    echo 480  ;;
        HD)    echo 720  ;;
        FHD)   echo 1080 ;;
        QHD)   echo 1440 ;;
        UHD)   echo 2160 ;;
        Remux) echo 2160 ;;
        *)     echo 1080 ;;
    esac
}
