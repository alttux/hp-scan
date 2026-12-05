# HP Deskjet F2400 Series — Direct USB Scan Report

**Date:** 2026-11-01  
**Device:** HP Deskjet F2400 series (F2480), USB `03f0:7611`, serial `CN98I1G21V05BS`  
**Result:** one A4 page scanned in colour at 300 dpi and saved as `scan.jpg` and `scan.pdf`.

![Scanned page](preview.jpg)

> **Кратко (RU):** сканер HP Deskjet F2400 не поддерживается SANE и системным
> сканированием macOS. Страница отсканирована напрямую по протоколу HP SCL
> через USB DOT4 (IEEE-1284.4) на Python + `pyusb`. Результат: `scan.jpg` и
> `scan.pdf`, 300 dpi, 2480 × 3507 px, A4. Технические подробности — ниже.

---

## 1. Summary

The scanner in the HP Deskjet F2400 series is not usable through the normal macOS
scanning stack on this machine: SANE does not recognise the model, and the CUPS
printer entry reports `Scanning support: No`. The device does, however, expose an
HP **SCL** (Scanner Control Language) interface over a USB **DOT4 / IEEE-1284.4**
channel. I implemented that protocol directly in Python with `pyusb`, sent the
same SCL command sequence the device expects, and read the JPEG image stream that
the scanner produces.

The sheet currently on the flatbed was scanned successfully:

| Property | Value |
|---|---|
| Output | `scan.jpg` (baseline JPEG), `scan.pdf` (A4, image-only) |
| Resolution | 300 × 300 dpi |
| Pixel size | 2480 × 3507 px |
| Colour | 24-bit RGB, 3 components, 8 bits/component |
| JPEG size | 6,708,408 bytes |
| Raw equivalent | 2480 × 3507 × 3 = 26,092,080 bytes (≈3.9:1 compression) |
| Page size | 210 × 297 mm (A4) |

The sheet is the 2026/27 final-essay (итоговое сочинение) topic sheet. The scan
shows it in full, including the header, the six-row topic table, the notes, and
the footer. Text is legible; the small skew visible in the preview is from the
sheet placement on the glass, not from the scanner.

---

## 2. Device identification and USB topology

The device was enumerated with `pyusb` and `system_profiler`:

```
idVendor   0x03f0  (HP)
idProduct  0x7611
iProduct   Deskjet F2400 series
iSerial    CN98I1G21V05BS
USB speed  480 Mb/s (USB 2.0 high speed)
```

The 1284 Device ID string reported by the printer confirms the transport:

```
MFG:HP;MDL:Deskjet F2400 series;
CMD:MLC,PCL,DW-PCL,PML,DESKJET,DYN;
1284.4DL:4d,4e,1;CLS:PRINTER;...
```

`MLC` and `1284.4DL` identify IEEE-1284.4 (DOT4) capability.

The USB configuration has three interfaces (four alternate settings):

| Interface | Alt | Class / SubClass / Protocol | Bulk endpoints | Role |
|---|---:|---|---|---|
| 0 | 0 | `ff / cc / 00` | `0x01` OUT, `0x82` IN | vendor-specific status/control |
| 1 | 0 | `07 / 01 / 02` | `0x08` OUT, `0x89` IN | printer class; 1284.4-capable |
| 2 | 0 | `ff / ff / ff` | `0x06` OUT, `0x87` IN | vendor-specific DOT4 transport |
| 2 | 1 | `ff / d4 / 00` | `0x06` OUT, `0x87` IN | DOT4 alternate setting |

Two possible transport paths exist:

1. **Printer-class interface 1** (`07/01/02`). This is the conventional path. The
   interface has to be switched into IEEE-1284.4 mode first, using an HP
   vendor-specific control request (the ECP channel-77 mechanism used by HPLIP).
2. **Vendor interface 2, alternate setting 0** (`ff/ff/ff`). This interface
   already speaks DOT4 directly on endpoints `0x06`/`0x87`. It is simpler because
   no mode switch is needed.

The working implementation uses **interface 2, alt 0**.

For reference, HPLIP's `bridge_chip_up()` performs the interface-1 path by
putting the Cypress USS-725 bridge chip into auto-ECP mode and then issuing a
vendor control transfer with `bRequest = 0x04`, `wValue = 0x05cd` (ECP channel
77). The vendor interface avoids this bridge setup entirely.

HPLIP's model database contains this family as `deskjet_f2400_series` with
`io-mfp-mode=3` (DOT4), `scan-src=1`, and `scan-type=1`, which is consistent with
the interface layout above.

---

## 3. Why the standard scanning paths did not work

### 3.1 SANE

`scanimage -L` returned no scanners. The SANE backend that covers older HP
flatbeds, `hp3900`, supports a different chipset family (ScanJet 3800/3970/4070/
4370/G2710/G3010/G3110 and some UMAX/BenQ models), not the F2400 series. No
installed SANE backend claims the device, so `scanimage -L` lists no scanner even
though the hardware is present on the USB bus.

### 3.2 macOS Image Capture / CUPS

The printer is installed in CUPS and `lpinfo -v` shows it:

```
direct usb://HP/Deskjet%20F2400%20series?serial=CN98I1G21V05BS
```

but `system_profiler SPPrintersDataType` reports:

```
Scanning support: No
```

CUPS has a print PPD for the device, but no ICA/Image Capture scanner driver, so
there is no system-level scan path.

### 3.3 HPLIP

HPLIP contains the necessary DOT4 and SCL code, but no Homebrew formula for
HPLIP was available in the configured taps (`brew info hplip` → no formula).
Rather than install a large system package, I reimplemented the small part of
the protocol needed for this device.

The device's SCSI INQUIRY response (captured in the reference trace) is:

```
SCL     Deskjet F2400     03f0 7611
```

That is, the scanner speaks HP SCL.

---

## 4. Protocol research

### 4.1 DOT4 / IEEE-1284.4 transport

DOT4 multiplexes several logical channels over one USB bulk pair. Every packet
starts with a 6-byte header:

| Field | Size | Meaning |
|---|---:|---|
| `psid` | 1 | primary socket ID (host side) |
| `ssid` | 1 | secondary socket ID (device side) |
| `length` | 2 | total packet length, big-endian, including the header |
| `credit` | 1 | credit for the opposite direction |
| `control` | 1 | control flags (0 = normal data) |

The channel is brought up with three command packets (`psid = ssid = 0`):

| Step | Command | Result |
|---|---|---|
| `DOT4_INIT` (0) | `00 00 00 08 01 00 00 20` | reply `80 00` |
| `DOT4_GET_SOCKET` (9) | service name `HP-SCAN` | socket ID **4** |
| `DOT4_OPEN_CHANNEL` (1) | socket 4, requested sizes 16384/16384, max credit `0xffff` | host→device packet size **262**, device→host packet size **16384** |

After the channel opens, the device grants the host one host→device credit with
a reverse command packet:

```
03 04 04 00 01        cmd=CREDIT, psocket=4, ssocket=4, credit=1
```

The host acknowledges it with:

```
83 00 04 04           cmd=CREDIT|0x80, result=0, psocket=4, ssocket=4
```

Credit is the flow-control mechanism:

* The device grants host→device credit (`cmd 3`); the host must acknowledge
  (`0x83`) before it can send another SCL command packet.
* The host grants device→host credit by sending its own `cmd 3` packet. The
  device acknowledges with `0x83`, and the host may then read one data packet.
* A credit request (`cmd 4`) from the device is answered with credit `0`.

Each SCL command is sent as a data packet with `psid = ssid = 4`, and the
6-byte header length includes the payload.

### 4.2 SCL command language

SCL commands are ASCII strings prefixed with `ESC` (`0x1b`). A command has the
general form:

```
ESC <punctuation> <letter1> <parameter> <letter2>
```

For example, `ESC*a300R` sets the X resolution to 300 dpi.

Inquiry commands end in `E` and produce a reply of the form:

```
ESC * s <parameter> d <value> <terminator>
```

The terminator determines the value type:

| Terminator | Meaning |
|---|---|
| `V` | integer value |
| `W` | binary block; the preceding decimal number is the byte count |
| `N` | null / unsupported |

Examples observed on this device:

| Query | Reply | Meaning |
|---|---|---|
| `*s505E` | `ESC*s505d5W00007` | session ID; 5-byte binary token `00007` |
| `*s259E` | `ESC*s259dN` | current error number: none (`N`) |
| `*s1025E` | `ESC*s1025d7440V` | bytes per scan line = 7440 (2480 × 3) |
| `*s1026E` | `ESC*s1026d3507V` | number of scan lines = 3507 |

The session ID is a 5-byte binary block, so the reply arrives in two DOT4
packets: the text header `ESC*s505d5W` and the five payload bytes `00007`.
A correct client must consume both; otherwise the second packet is mistaken for
the reply to the next query. The implementation in `scan.py` parses the SCL
reply grammar and handles this split explicitly.

The full sequence used for the scan is:

```
ESC E                 reset / initialise SCL
*f1H                  lock the device
*f0I                  lock timeout = 0
*s505E                get session ID        -> ESC*s505d5W00007
*m0S                  MFP document transfer format off
*oE                   clear error stack
*a2C                  compression = 2 (JPEG)
*s259E                current error         -> ESC*s259dN
*m0Q                  JPEG quality factor 0
*u0E                  document/media configuration
*a5T                  output data type 5 (colour)
*a24G                 data width 24 bits/pixel
*a0I                  additional SCL configuration
*a0M                  additional SCL configuration
*a300R                X resolution = 300 dpi
*a300S                Y resolution = 300 dpi
*f0X                  X origin = 0
*f0Y                  Y origin = 0
*f2480P               X extent = 2480 device pixels
*f3507Q               Y extent = 3507 device pixels
*s1025E               bytes per line        -> ESC*s1025d7440V
*s1026E               number of lines       -> ESC*s1026d3507V
*oE                   clear error stack
*f0S                  start scan window
<JPEG stream>
ESC E                 reset / finish
*f0H                  unlock the device
```

Some commands (`*u0E`, `*a0I`, `*a0M`) are part of this device's SCL dialect and
were replayed from a reference trace of a successful scan on the same unit; they
do not return a reply. The commands whose replies are shown above are confirmed
by the device.

### 4.3 Image data

After `*f0S`, the scanner streams a complete JPEG image over the DOT4 channel.
The JPEG header contains a baseline SOF0 frame:

```
FF C0 00 11 08 0D B3 09 B0 03 ...
             height 3507  width 2480  3 components
```

The stream ends with the JPEG EOI marker `FF D9`. The client reads DOT4 data
packets one at a time, granting one device→host credit per packet, and stops at
EOI. The resulting file is a normal JFIF 1.01 JPEG with 300 × 300 dpi density.

The scanner firmware does the sensor readout and JPEG compression. The host only
configures the scan window and compression, then drains the compressed stream;
it does not receive raw sensor data.

### 4.4 How the flatbed produces the image

A flatbed scanner is a line-scanning device. A linear sensor (CIS or CCD) and its
illumination are mounted on a carriage that moves under the glass. For each
position of the carriage, the sensor captures one horizontal line of the page.
At 300 dpi the scanner takes 300 lines per inch; for the 3507-line A4 page the
carriage travels about 297 mm.

Each line contains 2480 pixels, and each pixel has three 8-bit colour channels
(red, green, blue), so one uncompressed line is 2480 × 3 = 7440 bytes. The
firmware corrects and packs the sensor data, compresses the resulting raster as
JPEG, and streams the compressed bytes over the DOT4 channel. The host's job is
only to set the window, resolution, colour mode, and compression, then read the
stream. This is why the SCL queries `*s1025E` (bytes per line) and `*s1026E`
(number of lines) are useful: they describe the geometry of the raster that the
firmware is about to produce.

---

## 5. Implementation

`scan.py` is a self-contained Python 3 program using only `pyusb`:

1. Find the device by VID/PID `03f0:7611`.
2. Reset it, wait for re-enumeration, select configuration 1, claim interface 2.
3. Bring up DOT4: `INIT`, `GET_SOCKET("HP-SCAN")`, `OPEN_CHANNEL`.
4. Drain the initial credit grant.
5. Send the SCL sequence above, parsing the four inquiry replies.
6. Read the JPEG stream until `FF D9`.
7. Send `ESC E` and `*f0H` to release the scanner, then release the USB
   interface.

Run it from the project folder:

```bash
cd "/Users/alttux/Documents/hp scan"
DYLD_FALLBACK_LIBRARY_PATH=/opt/homebrew/lib .venv/bin/python -u scan.py
```

`DYLD_FALLBACK_LIBRARY_PATH` is needed on this machine because `pyusb` loads the
Homebrew `libusb` dynamic library.

The program is intentionally conservative with credit: it grants one
device→host credit, reads one packet, and repeats. This is slower than a
multi-credit pipeline but is simple and reliable. The device is the bottleneck;
a 300 dpi colour page takes roughly 40 seconds.

---

## 6. Result and verification

| File | Details |
|---|---|
| `scan.jpg` | 2480 × 3507 px, 300 × 300 dpi, baseline JPEG, 6,708,408 bytes |
| `scan.pdf` | A4 page (595.2 × 841.68 pt), image-only PDF, 6,709,874 bytes |
| `preview.jpg` | downscaled preview used in this report, 231,806 bytes |

Checksums:

```
SHA-256  scan.jpg  8601f50ae0766cbf422fe5d4b9e655b118ed7d2568fee6f9250269a7140524ab
SHA-256  scan.pdf  297b135d4da3d8d7d55fb32dcd9529465d9bd1fe87b99574ce3bc6480ebaddc1
MD5      scan.jpg  50ff3ceb07b2b8d3354e0edbaa26db20
MD5      scan.pdf  efa7db38c0ee7e66c0b0bdafe5d34a5b
```

Verification performed:

* `sips` reads the JPEG as 2480 × 3507 px, 300 dpi, format `jpeg`.
* The file starts with `FF D8` and ends with `FF D9`; the first and last bytes
  are the standard JPEG SOI/EOI markers.
* `qpdf --check scan.pdf` reports a valid, unencrypted, linearized PDF with no
  syntax or stream errors.
* Visual inspection confirms the full sheet is present: title, instructions,
  the six-row topic table, the notes, and the footer. The text is sharp and
  readable at 100 % zoom.

The scan is the raw device output. No deskew, colour correction, or cropping was
applied; the PDF is simply the JPEG placed on an A4 page at 300 dpi.

---

## 7. Reproducing the scan

1. Place the sheet face-down on the flatbed, aligned with the corner marks.
2. Make sure no other application is using the scanner.
3. Run `scan.py` as shown in section 5.
4. The program writes `scan.jpg` in the project folder. Convert it to PDF with:

```bash
img2pdf --output scan.pdf scan.jpg
```

The scan window is controlled by `*f2480P` (X extent) and `*f3507Q` (Y extent),
and the resolution by `*a300R` / `*a300S`. For a different paper size or
resolution, change those four values consistently; `*s1025E` and `*s1026E` can
be used to read back the resulting bytes-per-line and line count.

---

## 8. Limitations and notes

* The implementation is specific to this SCL dialect and command sequence. Other
  HP models may use different SCL parameters or a different transport.
* Only the flatbed source is used. The F2400 series has no automatic document
  feeder.
* The scan is single-page and synchronous; there is no preview mode or progress
  callback beyond the byte counter printed by the script.
* The scanner must be idle. If another process has claimed the interface, the
  USB open or the DOT4 handshake will fail; unplug/replug or close the other
  application and run again.
* The device reset at the start of `scan.py` takes about two seconds and causes
  re-enumeration, so the script re-finds the device by VID/PID afterwards.
* No colour profile is embedded in the JPEG; the values are the scanner's native
  output. For archival or print use, the PDF is the more convenient artifact.

---

## 9. Files in this folder

| File | Purpose |
|---|---|
| `scan.py` | working scanner: DOT4 transport, SCL sequence, JPEG capture |
| `scan.jpg` | final scanned page (300 dpi colour) |
| `scan.pdf` | A4 PDF version of the scan |
| `preview.jpg` | downscaled preview embedded in this report |
| `SCAN_REPORT.md` | this report |
| `probe_usb.py` | USB descriptor dump |
| `probe_replies.py` | SCL reply packetisation probe |
| `scan_run.log` | console output of the successful scan run |
| `.venv/` | local Python environment containing `pyusb` |
| `dot4_*.py`, `probe_scl*.py` | exploratory probes used while deriving the protocol |
