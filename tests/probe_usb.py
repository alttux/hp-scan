#!/usr/bin/env python3
"""Enumerate the HP DeskJet F2400 scanner USB interfaces."""
import usb.core

VID, PID = 0x03F0, 0x7611

dev = usb.core.find(idVendor=VID, idProduct=PID)
if dev is None:
    raise SystemExit("device not found")

print("device:", dev)
print("manufacturer:", dev.manufacturer)
print("product:", dev.product)
print("serial:", dev.serial_number)
print("bus", dev.bus, "address", dev.address, "speed", dev.speed)

for cfg in dev:
    print(f"config {cfg.bConfigurationValue}: {cfg.bNumInterfaces} interfaces")
    for intf in cfg:
        print(f"  interface {intf.bInterfaceNumber}.{intf.bAlternateSetting} "
              f"class={intf.bInterfaceClass:#04x} sub={intf.bInterfaceSubClass:#04x} "
              f"proto={intf.bInterfaceProtocol:#04x} eps={intf.bNumEndpoints}")
        for ep in intf:
            print(f"    ep {ep.bEndpointAddress:#04x} attr={ep.bmAttributes:#04x} "
                  f"maxpkt={ep.wMaxPacketSize} interval={ep.bInterval}")
