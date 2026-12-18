import plistlib
import struct
from io import BytesIO
from unittest import TestCase, main
from zipfile import ZipFile

from verify_ipa import APP, HELPER, expected_entitlements, verify_ipa, verify_macho


def macho(minimum=15, entitlements=None, cpu=0x0100000C):
    directory = struct.pack(">2I", 0xFADE0C02, 44) + bytes(36)
    blobs = [(0, directory)]
    if entitlements is not None:
        xml = plistlib.dumps(entitlements)
        blobs.append((5, struct.pack(">2I", 0xFADE7171, 8 + len(xml)) + xml))
    offset = 12 + len(blobs) * 8
    index = b""
    payload = b""
    for slot, blob in blobs:
        index += struct.pack(">2I", slot, offset)
        payload += blob
        offset += len(blob)
    signature = struct.pack(">3I", 0xFADE0CC0, offset, len(blobs)) + index + payload
    commands = struct.pack("<6I", 0x32, 24, 2, minimum << 16, 0, 0)
    commands += struct.pack("<4I", 0x1D, 16, 72, len(signature))
    header = struct.pack("<8I", 0xFEEDFACF, cpu, 0, 2 if entitlements is not None else 6,
                         2, len(commands), 0, 0)
    return header + commands + signature


class VerifyIPA(TestCase):
    def fixture(self, build="10100", include_helper=True):
        data = BytesIO()
        with ZipFile(data, "w") as ipa:
            for root, name, suffix in ((APP, "AniPad", ""), (HELPER, "Reynard Helper", ".Helper")):
                ipa.writestr(root + "Info.plist", plistlib.dumps({
                    "CFBundleIdentifier": "com.er1nz.Anipad" + suffix,
                    "CFBundleShortVersionString": "1.1.0",
                    "CFBundleVersion": build,
                    "CFBundleExecutable": name,
                    "MinimumOSVersion": "15.0",
                }, fmt=plistlib.FMT_BINARY))
                if root == APP or include_helper:
                    ipa.writestr(root + name, macho(entitlements=expected_entitlements(suffix)))
            for name in ("XUL", "GeckoView.framework/GeckoView"):
                ipa.writestr(APP + "Frameworks/" + name, macho(minimum=13))
        return data

    def test_valid_metadata(self):
        verify_ipa(self.fixture())

    def test_rejects_wrong_build(self):
        with self.assertRaisesRegex(ValueError, "CFBundleVersion"):
            verify_ipa(self.fixture(build="10002"))

    def test_rejects_missing_helper(self):
        with self.assertRaises(KeyError):
            verify_ipa(self.fixture(include_helper=False))

    def test_rejects_non_arm64(self):
        with self.assertRaisesRegex(ValueError, "ARM64"):
            verify_macho(macho(cpu=0x01000007), 15)

    def test_rejects_wrong_minimum(self):
        with self.assertRaisesRegex(ValueError, "minimum"):
            verify_macho(macho(minimum=16), 15)

    def test_rejects_modified_entitlements(self):
        expected = expected_entitlements("")
        modified = dict(expected, **{"get-task-allow": True})
        with self.assertRaisesRegex(ValueError, "entitlements"):
            verify_macho(macho(entitlements=modified), 15, expected)

    def test_rejects_missing_entitlements(self):
        data = bytearray(macho(entitlements=expected_entitlements("")))
        struct.pack_into(">I", data, 92, 7)
        with self.assertRaisesRegex(ValueError, "entitlements"):
            verify_macho(data, 15, expected_entitlements(""))

    def test_rejects_truncation(self):
        data = macho(entitlements=expected_entitlements(""))
        for size in (0, 16, 48, len(data) - 1):
            with self.subTest(size=size), self.assertRaises(ValueError):
                verify_macho(data[:size], 15, expected_entitlements(""))

    def test_rejects_bad_command_length(self):
        data = bytearray(macho())
        struct.pack_into("<I", data, 36, 0)
        with self.assertRaisesRegex(ValueError, "load command"):
            verify_macho(data, 15)

    def test_rejects_bad_signature_range(self):
        data = bytearray(macho())
        struct.pack_into("<I", data, 64, len(data) + 1)
        with self.assertRaisesRegex(ValueError, "signature range"):
            verify_macho(data, 15)


if __name__ == "__main__":
    main()
