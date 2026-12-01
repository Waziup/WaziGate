V3.2.0
------
* Upgraded the OS to Debian 13 (trixie), all containers now arm64
* MongoDB now runs as a container
* Self-healing: corrupted containers and images are repaired on startup, plus a watchdog that recovers failed services
* Re-enabled the filesystem journal to protect against power cuts
* Import of exported gateway data (API and dashboard)
* Dashboard: collapsible sidebar, fixed blank page when no IPv4 address is assigned
* Reduced log volume
* Dropped Raspberry Pi 5 support

V3.1.0
------
* Added VPN support
* Added support for UPS module
* Major network traffic reduction
* Better session handling in the dashboard
* Fixed LoRa downlink payload handling and the downlink queue

V3.0.1
------
Bug fixes:
  - WaziGate LoRa v3- Chirpstack API token not refreshing (PLAT-3642)
  - WaziGate: actuation downlink is received as string instead of XLPP (PLAT-3872)

V3.0.0
------

  - New dashboard UI
  - Updated ChirpStack to v4

V2.3.2
------

  - Integrated SSH terminal to UI for remote maintenance
  - Introduced function to export gateways data in different manners 
  - Set clock and timezone automatically
  - Compression of resources to support slow networks

V2.3.0
------

- Memory performance improvement: 10 time less SD card writes
- CPU Performance improvement 
- New app management feature
- Better Wifi support
- Display of sensor historical values
- Transition to 64 bits architecture

V2.2.0
------

- First Debian release of WaziGate

V1.1.1
------
Bug fixes: 
- https://github.com/Waziup/WaziGate/issues/72
- https://github.com/Waziup/WaziGate/issues/73

V1.1
----
New features:
- new wazigate-lora in Go language
- HDMI screen direct connection

Bug fixes: 
- https://github.com/Waziup/WaziGate/issues/61
- https://github.com/Waziup/WaziGate/issues/54
- Performance improvements

V1.0
----

- Wifi Hotspot
- Wifi client
- Ethernet cable access
- Setup Wizard
- login management
- Cloud registration
- Remote configuration from Cloud dashboard
- LoRa devices and sensors registration and streaming
- OLED display
- Edge devices and data management
