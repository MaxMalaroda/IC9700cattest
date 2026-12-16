# IC9700 Cat Test

A small Windows program that connects [SkyRoof](https://ve3nea.github.io/SkyRoof/) to an Icom IC-9700 for satellite work. It corrects the downlink and the uplink for Doppler, and the radio display does not flash between MAIN and SUB while you receive.

Free software by IV3ZXF, version 1.5 **beta**.

![The program in satellite mode, with simulated meter readings](docs/images/main_tx.png)

## Read this first

- **It overwrites satellite memory channel 99** of the radio without asking. If you have something stored there, move it first or choose another channel in the settings file.
- **It can key your transmitter.** Anyone who can reach its TCP port (4532) can do the same. Use it only on your own network and never open this port to the internet.
- **1.2 GHz is not tested on a real radio.** Check the bands on the radio before you transmit. If a receive converter (LNB) is connected to the 1200 MHz antenna connector, make sure that the radio cannot transmit on that band.
- **This is a beta.** It was tested on a real IC-9700 on 2 m and 70 cm at minimum power. It was also tested with SkyRoof 1.60 and a real IC-9700, on a linear satellite (FT4) and an FM satellite (67 Hz CTCSS), but with no satellite in view. It has not been tested on a real pass yet. Try it at low power first.

## How it works

In satellite mode the IC-9700 cannot change the SUB (uplink) frequency while MAIN is selected. The usual way around this is to select SUB, change the frequency and select MAIN again. The display then flashes at every correction, and the touchscreen hardly responds.

This program uses that method only while you transmit. While you receive, it writes both frequencies into a satellite memory and recalls it, so MAIN stays selected.

![How a new uplink frequency reaches the radio](docs/images/diagram_methods.png)

## What you need

- An Icom IC-9700 connected by USB, with the Icom USB driver
- 64-bit Windows
- SkyRoof

## Quick start

1. Download the zip file from the Releases page and extract it to a folder where you can write files. There is no installer. The program is not signed, so Windows may show a SmartScreen warning.
2. On the radio, open **MENU > SET > Connectors > CI-V**. Set **CI-V Baud Rate** to 115200 and **CI-V USB Port** to Unlink from [REMOTE]. Leave **CI-V Address** at A2h. Echo back and transceive OFF are recommended.
3. Start `ic9700cattest.exe`, choose the COM port and press **Connect**. The message field should show `RPRT 0`. If it does not, press Disconnect and try the other COM port of the radio. The program remembers the port, so next time you only press **Connect**.
4. In SkyRoof, open **Tools > Settings > CAT Control**. In both **RX CAT** and **TX CAT** set Host to 127.0.0.1 and TCP Port to 4532, then tick **Enabled**. Do not run skycatd or rigctld on the same port.

The [user manual (PDF)](docs/IC9700CatTest_User_Manual.pdf) explains the window, the settings file, a satellite pass step by step, and troubleshooting.

## Reporting problems

Please open an issue and include:

- the firmware version of your IC-9700
- the satellite, the bands and the mode
- what you did and what the radio showed
- the SkyRoof log, with **Log Traffic** on in the CAT Control settings

Reports of passes that went well are welcome too.

## Building from source

You need Lazarus (4.8 was used, with FPC 3.2.2, 64-bit Windows) and three packages from the Online Package Manager: **lNet**, **LazSerial** and **Industrial**. Open `src/ic9700cattest.lpi` and choose **Run > Build**.

## Licence

The program is released under the [MIT licence](LICENSE). It also contains third-party components with their own licences: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

There is **no warranty**. You use the program at your own risk, and you are responsible for your transmissions.

This is an unofficial amateur radio project. It is not affiliated with or endorsed by Icom. Icom and IC-9700 are names of their owner, used here only to say which radio the program works with. SkyRoof is a separate program by VE3NEA.
