"""Verify the entitlement in each packaged iOS Mach-O slice used by the re-signer."""
import plistlib
import struct
import sys
from pathlib import Path


def arm_slices(binary):
    magic = bytes(binary[:4])
    if magic not in (bytes.fromhex("cafebabe"), bytes.fromhex("cafebabf")):
        return [binary]
    wide = magic == bytes.fromhex("cafebabf")
    count, = struct.unpack_from(">I", binary, 4)
    slices = []
    for index in range(count):
        offset, size = struct.unpack_from(">QQ" if wide else ">II", binary, 16 + index * (32 if wide else 20))
        slices.append(binary[offset:offset + size])
    return slices


def verify(binary):
    if bytes(binary[:4]) != bytes.fromhex("cffaedfe"):
        raise ValueError("expected a 64-bit iOS Mach-O")
    commands, = struct.unpack_from("<I", binary, 16)
    cursor = 32
    for _ in range(commands):
        kind, size = struct.unpack_from("<II", binary, cursor)
        if kind == 0x1D:  # LC_CODE_SIGNATURE
            offset, length = struct.unpack_from("<II", binary, cursor + 8)
            signature = binary[offset:offset + length]
            magic, total, entries = struct.unpack_from(">III", signature)
            if magic != 0xFADE0CC0 or not 12 <= total <= len(signature):
                raise ValueError("invalid embedded signature")
            for i in range(entries):
                slot, blob = struct.unpack_from(">II", signature, 12 + 8*i)
                if slot == 5:  # CSSLOT_ENTITLEMENTS
                    kind, n = struct.unpack_from(">II", signature, blob)
                    if kind == 0xFADE7171 and blob + n <= total:
                        entitlements = plistlib.loads(bytes(signature[blob+8:blob+n]))
                        if entitlements.get("com.apple.developer.healthkit") is True:
                            return
        if size < 8:
            raise ValueError("invalid load command")
        cursor += size
    raise ValueError("HealthKit entitlement missing from packaged executable")


if __name__ == "__main__":
    for image in arm_slices(memoryview(Path(sys.argv[1]).read_bytes())):
        verify(image)
    print("Verified embedded HealthKit entitlement")
