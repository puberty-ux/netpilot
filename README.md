# NetPilot

A clean, dark-themed Android app for managing a TP-Link TD-W8961N (and similar TrendChip ADSL routers) from your phone.

## What it does

| Tab | Features |
|---|---|
| **Home** | Router online/latency, uptime, model (SNMP), live download/upload graph, default-password warning |
| **Devices** | Every device with name, IP and MAC (from the router's DHCP table + SNMP ARP table), online status, ping, search and filters. Tap a device to rename it, run a 10-ping test, **block it from Wi-Fi**, **prioritize it with QoS**, or **reserve its IP** |
| **Control** | The router's own settings pages inside the app (already logged in), editable shortcuts, and an SNMP explorer (Get/Walk any OID) |
| **Terminal** | Telnet console with auto-login, editable quick-command chips and a safety prompt before reboot/reset commands |

Everything runs locally over your Wi-Fi. Settings stay on the phone.

## Router limits (honest version)

* The TD-W8961N has **no per-device speed cap**. NetPilot gives you the tools it does have: MAC filter (block), QoS queues (high/low priority) and IP reservation.
* Live traffic needs **SNMP turned on** in the router: *Access Management → SNMP*, Get community `public`.
* Telnet commands depend on the firmware. Type `?` in the Terminal to see yours.

## Build it from a phone (no computer)

The repo contains a GitHub Actions workflow that compiles the APK on GitHub's servers.

1. Make a free account at github.com and create an **empty** repository (for example `netpilot`).
2. Get these files into it (Claude can push them for you if you share the repo name).
3. Open the repo's **Actions** tab and wait for *Build NetPilot APK* to finish (about 6–10 minutes).
4. Open **Releases** on the repo page, download `NetPilot.apk`, tap it, and allow "Install unknown apps" when Android asks.

## Build it on a computer

```bash
flutter create --platforms=android --org com.netpilot --project-name netpilot .
python3 tool/patch_android.py
flutter build apk --release
```
