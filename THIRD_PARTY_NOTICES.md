# Third-party notices

The MIT licence in `LICENSE` covers the code written for IC9700 Cat Test. The program file `ic9700cattest.exe` also contains the components below. They keep their own licences, and their authors do not endorse this program.

| Component | Authors | Licence | Text |
|---|---|---|---|
| [Lazarus](https://www.lazarus-ide.org/) LCL and related units, [Free Pascal](https://www.freepascal.org/) run-time library | Lazarus and Free Pascal development teams | GNU Library GPL 2 with linking exception | `licenses/COPYING.modifiedLGPL.txt`, `licenses/LGPL-2.0.txt` |
| [lNet](https://github.com/almindor/lnet) 0.6.6 | Aleš Katona, Micha Nelissen | GNU Library GPL 2 with linking exception | `licenses/lNet-LICENSE.ADDON.txt`, `licenses/LGPL-2.0.txt` |
| [LazSerial](https://github.com/JurassicPork/TLazSerial) 0.6 | Jurassic Pork. Based on SdpoSerial, copyright (C) 2006-2010 Paulo Costa | GNU Library GPL 2 or later | `licenses/LGPL-2.0.txt` |
| [Synapse](http://www.ararat.cz/synapse/) serial units, as included in LazSerial | Copyright (c) 2001-2011 Lukas Gebauer | BSD style | `licenses/Synapse-LICENSE.txt` |
| [Industrial](https://wiki.freepascal.org/Industrial) 0.5, units listed below | Initial version by Jurassic Pork, various authors | Package: "MPL + GPL + modified LGPL (see unit headers)" | See below |

## LazSerial

The GNU Library GPL lets you change LazSerial and build the program again with your version. The complete source of the program is in `src`, and the LazSerial source used for this release is in `third_party/LazSerial`. Both are in the source repository.

## Industrial

The program uses these units of the package. None of them is marked as GPL.

- `A3nalogGauge`: the three meters. The unit header does not name an author or a licence.
- `indLCDDisplay`: modified LGPL. Based on LCDLine by Yuriy Tereshchenko, with work by Boban Spasic and Werner Pamler.
- `indGnouMeter`: "This component is entirely freeware". Author: Jérôme Hersant.
- `Sensors`: copyright (C) 1998-2000 Shkolnik Mike, modified by Jurassic Pork. The unit header does not name a licence.
