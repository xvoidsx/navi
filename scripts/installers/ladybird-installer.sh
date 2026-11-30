#!/usr/bin/env bash
# ladybird installer
# ( installs Ladybird, the independent from-scratch browser, from
#   Ladybird's own apt repo — NOT Flatpak, per Raven's packaging call.
#   The Noble (Ubuntu 24.04) repo works on trixie — Raven runs it that
#   way on his own machine. )
#######################################################
set -e
x="= = = = = ladybird installer = = = = ="

install_ladybird() {
  local pkg="ladybird"
  # import Ladybird's signing key
  doas mkdir -p /etc/apt/keyrings
  doas wget -qO /etc/apt/keyrings/ladybird.asc \
    https://apt.ladybird.org/ladybird.asc
  # add Ladybird's apt repo (Noble / Ubuntu 24.04)
  doas wget -qO /etc/apt/sources.list.d/ladybird.sources \
    https://apt.ladybird.org/ladybird-noble.sources
  # install ladybird
  doas apt update && doas apt install -y "$pkg"
}

main() {
  echo "$x"
  sleep 1
  install_ladybird
  echo "  ladybird has been installed - you can now find it in your navi launcher."
}
# XXX - - - entry
main
