# Omarchy AirPlay

Send your screen and sound from Omarchy to AirPlay receivers: Apple TV, Mac and TVs with AirPlay built in (Roku, Samsung, TCL, Hisense and others). It lives in the bar as a small AirPlay icon.

<p>
  <img src="docs/screenshots/panel.png" width="380" alt="AirPlay panel with a receiver and the three modes">
  <img src="docs/screenshots/streaming.png" width="380" alt="AirPlay panel while extending to a TV">
</p>

Three modes:

| Mode | What the receiver gets |
| --- | --- |
| **Mirror** | The screen you are on, as it is. |
| **Extend** | A new virtual screen, placed next to your own. Drag windows to it. |
| **Audio only** | Just the sound. Nothing from the screen. |

Streaming is done by [doubletake](https://github.com/omarroth/doubletake). This repository adds the Omarchy side: the bar widget, a small service that runs the stream, automatic screen selection, the virtual screen for Extend, and the audio routing.

## Requirements

* Omarchy 4 (Hyprland with the Lua config, Quickshell bar)
* An AirPlay 2 receiver on the same network
* `yay`, to install `doubletake-bin` from the AUR

The installer takes care of the rest: doubletake, the GStreamer plugins (NVENC encoding comes from `gst-plugins-bad`), `fdk-aac` and Avahi.

## Install

```bash
git clone git@github.com:joaovtacabral/omarchy-airplay-plugin.git
cd omarchy-airplay-plugin
./install.sh
```

It asks for your password to install packages and, if `ufw` is active, to open UDP ports 60000 to 60010 for your local network. Skip the firewall step with `./install.sh --no-firewall`.

What it installs:

| Path | What it is |
| --- | --- |
| `~/.local/bin/airplay` | Command line tool and the stream service |
| `~/.local/bin/airplay-share-picker` | Screen share picker that selects the right output by itself |
| `~/.local/share/airplay/bin/pactl` | Gives the AirPlay audio output the receiver's name |
| `~/.config/omarchy/plugins/cabral.airplay/` | The bar widget |
| `~/.config/hypr/xdph.conf` | `custom_picker_binary` now points to the picker above (a backup is saved next to it) |

Remove it all with `./install.sh --uninstall`. Pairings stay in `~/.config/doubletake/credentials.json`.

## Using it

Click the AirPlay icon on the bar. The panel looks for receivers on the network every time it opens.

1. Pick the receiver.
2. Pick the mode.
3. Press **Stream**.

The icon turns bright while streaming. Press **Stop**, or right click the icon, to end it.

**Keyboard**, with the panel open: Up and Down change the mode, Enter streams or stops, Esc closes.

### Pairing

The first time you stream to a receiver, it shows a 4 digit code and the panel asks for it. Type the code on the keyboard and press Enter or **Pair**. If the code is wrong, the receiver shows a new one and the panel stays on the same screen, so just type the new one. After that the receiver is remembered.

<p>
  <img src="docs/screenshots/pairing.png" width="380" alt="Pairing screen with the code being typed">
  <img src="docs/screenshots/wrong-code.png" width="380" alt="Pairing screen after a wrong code">
</p>

To make a receiver ask again, remove its entry from `~/.config/doubletake/credentials.json`.

### Sound: receiver or computer

While streaming, a new sound output named after the receiver (for example **Living Room TV**) shows up in Omarchy's audio panel, and it is selected automatically. Choose where the sound plays there:

* **The receiver's output**: sound only on the receiver.
* **Your speakers or headphones**: sound only on the computer. The receiver goes quiet.

When the stream ends, the sound goes back to the output you were using before, unless you changed it yourself.

## Extend: the receiver as a second screen

In **Extend** mode the receiver becomes a real monitor in Hyprland. It has its own workspaces, appears in the monitor panel and can take any monitor setting.

### Finding the screen's name

The virtual screen is named after the receiver. Letters and digits are kept, everything else becomes a hyphen, and accents are dropped:

| Receiver name | Screen name |
| --- | --- |
| `Living Room TV` | `Living-Room-TV` |
| `Cabral's TV` | `Cabral-s-TV` |
| `Quarto · Apple TV` | `Quarto-Apple-TV` |

Two ways to see the exact name:

```bash
# The receiver names, as they are announced on the network
airplay discover

# With Extend running, the screens Hyprland knows about
hyprctl monitors | grep '^Monitor'
```

If the name would clash with a screen that already exists, it gets an `AirPlay-` prefix.

### Scale, resolution and position

The new screen starts at 1920x1080, 60 Hz, to the right of your current one. Hyprland picks its scale automatically, and it usually picks 2, which makes everything twice as big on the receiver.

**From the monitor panel** (easiest): with Extend running, open the monitor panel in the bar, choose the receiver's screen and set the scale and position. Since every receiver always gets the same screen name, the choice should come back the next time you extend to it. If it does not, set it in `monitors.lua` as below, which always applies.

**From `~/.config/hypr/monitors.lua`**, for a fixed setup. Use the screen name from above:

```lua
-- Receiver as a second screen: 1080p at 60 Hz, right of the laptop, no scaling
hl.monitor({ output = "Living-Room-TV", mode = "1920x1080@60", position = "auto-right", scale = 1 })
```

Useful values:

* `scale`: `1` shows the full 1920x1080 area, `1.25` or `1.5` give bigger text for a TV seen from the couch.
* `position`: `auto-right`, `auto-left`, `auto-up`, `auto-down`, or exact coordinates such as `"1920x0"`.

Save the file (or run `hyprctl reload`) and the rule applies, also to a screen that is already extended. A choice made in the monitor panel wins over this file for that screen, unless you turn the panel's choices off in the same file (see the comments at the top of `monitors.lua`).

### Workspaces

Omarchy gives every monitor its own block of ten workspaces. The receiver gets the next free block (for example 81 to 90) and keeps it, so `Super` + number keys work on it once it has focus.

## Command line

The widget is a front end for `airplay`, which you can use directly:

```bash
airplay discover                                   # receivers on the network (JSON)
airplay start 192.168.1.50 AA:BB:CC:DD:EE:FF "Living Room TV" extend
airplay pin 1234                                   # the code shown on the receiver
airplay status                                     # current state (JSON)
airplay stop
```

Modes are `mirror`, `extend` and `audio`. The ID is the `id` that `airplay discover` prints.

## How it works

* `airplay start` runs the stream as the systemd user unit `airplay-stream`, so it survives bar reloads. Its state is written to `$XDG_RUNTIME_DIR/airplay/state.json`, which the widget watches.
* Before connecting it waits for the receiver to answer, since some receivers lock up if you reconnect while they are still closing the previous session.
* Mirror and Extend capture the screen through the desktop portal. `airplay` writes the output it wants to a file, and `airplay-share-picker` answers the portal with it, so no dialog shows up. Every other screen share still gets the normal picker.
* Extend creates a headless Hyprland output with `hyprctl output create headless` and removes it when the stream ends.
* Video is encoded with NVENC when an NVIDIA GPU is present, otherwise VA-API or software.
* doubletake names its audio output "doubletake". It creates the output by calling `pactl`, so `airplay` puts a small `pactl` wrapper first in doubletake's `PATH` that swaps in the receiver's name.
* Audio only cannot pair a new receiver by itself, so for a receiver seen for the first time it pairs with a test pattern first (nothing from your screen is sent), then starts the audio.

## Tips and known issues

* **Stuttering**: put the computer and the receiver on the same Wi-Fi band, ideally 5 GHz. A laptop on 2.4 GHz with the TV on 5 GHz was the cause of every stutter during testing.
* **Receiver stops answering**: some Roku TVs lock their AirPlay service after quick reconnects. The panel then says the receiver is not responding. Press Home on the TV remote, or turn the TV off and on.

  <img src="docs/screenshots/not-responding.png" width="380" alt="Panel saying the receiver is not responding">
* **"Runtime error in lua" in `monitor-workspaces.lua:336`**: a bug in Omarchy 4.6 that shows up when a screen is added or removed. It can leave the new screen on one of the laptop's workspaces, so `airplay` moves the receiver's screen to its own block right after creating it. The message itself comes from Omarchy and goes away on the next config reload.
* **One stream at a time**: starting another receiver ends the current stream.
* **No track info**: Audio only sends sound, not the song title or cover. For Spotify, Spotify Connect to the TV shows both and sounds better.
* **Logs**: `$XDG_RUNTIME_DIR/airplay/doubletake.log` and `journalctl --user -u airplay-stream`.
* **Editing the widget**: after changing the QML, run `omarchy restart shell`. A hot reload can leave the bar running the previous version.
