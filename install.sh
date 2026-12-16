#!/usr/bin/env bash
# Install (or remove) the AirPlay sender for Omarchy.
#
#   ./install.sh                 install everything
#   ./install.sh --no-firewall   install without touching ufw
#   ./install.sh --uninstall     remove what the installer added
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BIN="$HOME/.local/bin"
LIB="$HOME/.local/share/airplay/bin"
PLUGIN_ID="cabral.airplay"
PLUGIN_DIR="$HOME/.config/omarchy/plugins/$PLUGIN_ID"
XDPH="$HOME/.config/hypr/xdph.conf"
PICKER="$BIN/airplay-share-picker"
PORTS="60000:60010"

FIREWALL=1
UNINSTALL=0
for arg in "$@"; do
  case $arg in
    --no-firewall) FIREWALL=0 ;;
    --uninstall) UNINSTALL=1 ;;
    -h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
note() { printf '    %s\n' "$*"; }

restart_portal() {
  systemctl --user restart xdg-desktop-portal-hyprland 2>/dev/null || true
}

# Point the portal at a picker binary, keeping a backup of the file.
set_picker() {
  local picker=$1
  mkdir -p "$(dirname "$XDPH")"
  if [[ -f $XDPH ]]; then
    cp -p "$XDPH" "$XDPH.bak.$(date +%s)"
  fi
  if [[ -f $XDPH ]] && grep -q 'custom_picker_binary' "$XDPH"; then
    sed -i "s|^\(\s*custom_picker_binary\s*=\s*\).*|\1$picker|" "$XDPH"
  elif [[ -f $XDPH ]] && grep -q '^\s*screencopy\s*{' "$XDPH"; then
    sed -i "/^\s*screencopy\s*{/a\    custom_picker_binary = $picker" "$XDPH"
  else
    printf 'screencopy {\n    allow_token_by_default = true\n    custom_picker_binary = %s\n}\n' "$picker" >>"$XDPH"
  fi
}

uninstall() {
  step "Stopping any stream"
  "$BIN/airplay" stop 2>/dev/null || true

  step "Removing files"
  rm -f "$BIN/airplay" "$PICKER"
  rm -rf "$HOME/.local/share/airplay" "$PLUGIN_DIR"
  note "Pairings stay in ~/.config/doubletake/credentials.json"

  if [[ -f $XDPH ]] && grep -q "$PICKER" "$XDPH"; then
    step "Restoring the regular screen share picker"
    local fallback=hyprland-share-picker
    command -v hyprland-preview-share-picker >/dev/null && fallback=hyprland-preview-share-picker
    set_picker "$fallback"
    restart_portal
  fi

  if command -v omarchy >/dev/null; then
    omarchy restart shell >/dev/null 2>&1 || true
  fi
  step "Done. doubletake and the firewall rule were left in place."
}

if (( UNINSTALL )); then
  uninstall
  exit 0
fi

step "Checking packages"
missing=()
for pkg in gstreamer gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly \
           gst-plugin-pipewire gst-libav fdk-aac avahi nss-mdns python libpulse; do
  pacman -Q "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
done
if ! command -v doubletake >/dev/null; then
  missing+=(doubletake-bin)
fi
if (( ${#missing[@]} )); then
  note "Installing: ${missing[*]}"
  if command -v yay >/dev/null; then
    yay -S --needed "${missing[@]}"
  else
    echo "yay not found. Install these first: ${missing[*]}" >&2
    exit 1
  fi
else
  note "All present"
fi

if ! systemctl is-active --quiet avahi-daemon; then
  note "Starting avahi-daemon (receiver discovery)"
  sudo systemctl enable --now avahi-daemon
fi

step "Installing files"
install -Dm755 "$REPO/bin/airplay" "$BIN/airplay"
install -Dm755 "$REPO/bin/airplay-share-picker" "$PICKER"
install -Dm755 "$REPO/lib/pactl" "$LIB/pactl"
mkdir -p "$PLUGIN_DIR"
cp -r "$REPO/plugin/$PLUGIN_ID/." "$PLUGIN_DIR/"
note "$BIN/airplay"
note "$PICKER"
note "$LIB/pactl"
note "$PLUGIN_DIR"

step "Configuring the screen share portal"
if [[ -f $XDPH ]] && grep -q "custom_picker_binary\s*=\s*$PICKER" "$XDPH"; then
  note "Already set in $XDPH"
else
  set_picker "$PICKER"
  note "custom_picker_binary set in $XDPH (backup saved next to it)"
fi
restart_portal

if (( FIREWALL )) && command -v ufw >/dev/null && sudo ufw status 2>/dev/null | grep -q "Status: active"; then
  step "Opening UDP $PORTS for the local network in ufw"
  lan=$(ip -4 route show scope link | awk '!/docker|br-|veth|virbr/ {print $1; exit}')
  if [[ -n $lan ]]; then
    sudo ufw allow from "$lan" to any port "$PORTS" proto udp comment "AirPlay (doubletake)"
  else
    note "Could not find the local network; run: sudo ufw allow $PORTS/udp"
  fi
fi

step "Adding the widget to the bar"
if command -v omarchy >/dev/null; then
  omarchy bar put "$PLUGIN_ID" --section right >/dev/null 2>&1 || true
  omarchy restart shell >/dev/null 2>&1 || true
  note "Look for the AirPlay icon on the right of the bar"
else
  note "omarchy command not found; add the widget from the bar settings"
fi

step "Done"
note "Receivers on the network: airplay discover"
note "The first connection to a receiver asks for the code it shows."
