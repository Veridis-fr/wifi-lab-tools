# WiFi Lab Tools

A lightweight Linux Wi-Fi lab automation script designed for controlled learning environments.

## Features

- Switch interface between managed and monitor mode
- Enable / disable interface
- Set Wi-Fi channel
- Passive scan
- Tcpdump sniff helper
- NetworkManager isolation helper

## Requirements

- Linux (tested on Arch)
- iw
- tcpdump
- NetworkManager (optional)

## Usage

sudo lab24 monitor
sudo lab24 chan 6
sudo lab24 sniff
sudo lab24 managed

⚠️ For educational use in controlled lab environments only.
