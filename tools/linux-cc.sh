#!/usr/bin/env bash
set -eu
args=()
for arg; do
    case "$arg" in
        --target=x86_64-unknown-linux-gnu|-lgcc_s|-lgcc) ;;
        *) args+=("$arg");;
    esac
done
exec zig cc -target x86_64-linux-gnu.2.28 "${args[@]}" -lunwind
