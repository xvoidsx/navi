#!/usr/bin/env bash
# elaris installer
# ( installs Elaris, the Arc-style browser on Ladybird's independent
#   engine, from Elaris's own signed apt repo (beta channel) — NOT
#   Flatpak, per Raven's packaging call. Public beta: expect bugs,
#   keep another browser installed. Needs glibc 2.39+ (trixie is
#   fine) and a Vulkan driver. )
#######################################################
set -e
x="= = = = = elaris installer = = = = ="

install_elaris() {
  local pkg="elaris"
  local base="https://obliqueco.github.io/elaris/updates/packages"
  local tmp
  tmp="$(mktemp -d)"
  # import Elaris's signing key, verifying the pinned fingerprint
  # (55B9 0CE5 A5F9 71B9 285B A0BF CB7C FF9D EF28 99A2, per
  #  obliqueco/elaris docs/update-publication.md)
  curl -fsSL "$base/elaris.asc" -o "$tmp/elaris.asc"
  if ! gpg --show-keys --with-colons "$tmp/elaris.asc" 2>/dev/null \
       | grep -q '^fpr:::::::::55B90CE5A5F971B9285BA0BFCB7CFF9DEF2899A2:'; then
    echo "  elaris signing key fingerprint mismatch — refusing to install."
    rm -rf "$tmp"
    exit 1
  fi
  doas install -Dm644 "$tmp/elaris.asc" /etc/apt/keyrings/elaris.asc
  rm -rf "$tmp"
  # add Elaris's apt repo (beta channel; signed mirror list)
  echo "deb [signed-by=/etc/apt/keyrings/elaris.asc] mirror+$base/beta/apt.txt ./" \
    | doas tee /etc/apt/sources.list.d/elaris.list >/dev/null
  # install elaris
  doas apt update && doas apt install -y "$pkg"
}

main() {
  echo "$x"
  sleep 1
  install_elaris
  echo "  elaris has been installed - you can now find it in your navi launcher."
}
# XXX - - - entry
main
