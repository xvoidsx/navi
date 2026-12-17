#!/usr/bin/env bash
# element installer 
# ( installs Element, the premier matrix client )
##################################
set -e
x="= = = = = element installer = = = = ="

install_element () {
    # grab apt-transport-https if we don't already have it on the system
    doas apt install -y wget apt-transport-https
    # - - - 
    doas wget -O /usr/share/keyrings/element-io-archive-keyring.gpg https://packages.element.io/debian/element-io-archive-keyring.gpg
    echo "deb [signed-by=/usr/share/keyrings/element-io-archive-keyring.gpg] https://packages.element.io/debian/ default main" | doas tee /etc/apt/sources.list.d/element-io.list
    doas apt update; doas apt install -y element-desktop
}

write_element_launcher_override () {
    # Electron doesn't detect gnome-keyring on navi, so Element needs
    # --password-store=gnome-libsecret or it opens with "unsupported
    # keyring / database cannot be opened". Shadow the packaged launcher
    # under /usr/local/share/applications (outranks /usr/share/applications,
    # apt never touches it) instead of patching Element's own file, which
    # every Element update overwrites. Same transform as install.sh's
    # setup_element_launcher; keep the two in sync. Warn-and-continue:
    # a launcher hiccup must not fail the install.
    local src="/usr/share/applications/element-desktop.desktop"
    local dst="/usr/local/share/applications/element-desktop.desktop"
    if [ ! -f "$src" ]; then
        echo "  warn: packaged element-desktop.desktop not found — skipping launcher override"
        return 0
    fi
    local tmp
    tmp="$(mktemp)" || { echo "  warn: mktemp failed — skipping element launcher override"; return 0; }
    sed -E '/^Exec=/ { /password-store=/! s#^(Exec=([^[:space:]]*/)?element-desktop)([[:space:]]|$)#\1 --password-store=gnome-libsecret\3# }' \
        "$src" > "$tmp"
    if grep -q '^Exec=.*--password-store=gnome-libsecret' "$tmp"; then
        if doas install -d -m 755 /usr/local/share/applications \
            && doas install -m 644 "$tmp" "$dst"; then
            echo "  element launcher override written (keyring fix, survives Element updates)"
        else
            echo "  warn: could not write element launcher override"
        fi
    else
        echo "  warn: could not add --password-store=gnome-libsecret to Element's Exec line — skipping launcher override"
    fi
    rm -f "$tmp"
}

main () {
    echo "$x"; sleep 1
    install_element
    write_element_launcher_override
    echo "  element has been installed - you can find it now in your navi launcher."
}
# - - - - - |
main
