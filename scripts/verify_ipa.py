import plistlib
import struct
import sys
from zipfile import BadZipFile, ZipFile
from xml.parsers.expat import ExpatError


APP = "Payload/AniPad.app/"
HELPER = APP + "PlugIns/Reynard Helper.appex/"
SHARE = APP + "PlugIns/AniPadShare.appex/"


def verify_macho(data, minimum, entitlements=None):
    def unpack(fmt, offset, end):
        size = struct.calcsize(fmt)
        if offset < 0 or offset + size > end:
            raise ValueError("truncated Mach-O or signature")
        return struct.unpack_from(fmt, data, offset)

    magic, cpu, subtype, kind, count, size, flags, reserved = unpack("<8I", 0, len(data))
    if magic != 0xFEEDFACF or cpu != 0x0100000C or subtype != 0:
        raise ValueError("expected thin ARM64 Mach-O")
    if kind != (2 if entitlements is not None else 6):
        raise ValueError("unexpected Mach-O file type")
    end = 32 + size
    if end > len(data):
        raise ValueError("truncated Mach-O load commands")
    pos = 32
    version = signature = None
    for _ in range(count):
        command, length = unpack("<2I", pos, end)
        if length < 8 or length % 8 or pos + length > end:
            raise ValueError("invalid Mach-O load command")
        if command == 0x32:
            if version is not None:
                raise ValueError("duplicate LC_BUILD_VERSION")
            platform, version, sdk, tools = unpack("<4I", pos + 8, pos + length)
            if length != 24 + tools * 8:
                raise ValueError("invalid LC_BUILD_VERSION size")
            if platform != 2 or version != minimum << 16:
                raise ValueError(f"expected iOS minimum {minimum}.0")
        elif command == 0x1D:
            if signature is not None:
                raise ValueError("duplicate LC_CODE_SIGNATURE")
            signature = unpack("<2I", pos + 8, pos + length)
        pos += length
    if pos != end or version is None or signature is None:
        raise ValueError("missing or inconsistent Mach-O build version/signature")
    offset, size = signature
    limit = offset + size
    if offset < end or limit > len(data):
        raise ValueError("invalid code signature range")
    magic, length, count = unpack(">3I", offset, limit)
    if magic != 0xFADE0CC0 or length > size or length < 12 + count * 8:
        raise ValueError("invalid embedded signature superblob")
    blobs = {}
    for i in range(count):
        slot, relative = unpack(">2I", offset + 12 + 8 * i, offset + length)
        if slot in blobs or relative < 12 + count * 8:
            raise ValueError("invalid signature index")
        start = offset + relative
        magic, size = unpack(">2I", start, offset + length)
        if size < 8 or start + size > offset + length:
            raise ValueError("invalid signature blob range")
        blobs[slot] = (magic, data[start + 8:start + size])
    # Structural checks only; cryptographic validity and TrollStore trust require device validation.
    if 0 not in blobs or blobs[0][0] != 0xFADE0C02 or len(blobs[0][1]) < 36:
        raise ValueError("missing code directory")
    if entitlements is not None:
        if 5 not in blobs or blobs[5][0] != 0xFADE7171:
            raise ValueError("missing XML entitlements")
        try:
            actual = plistlib.loads(blobs[5][1])
        except (ValueError, ExpatError) as exc:
            raise ValueError("invalid XML entitlements") from exc
        if actual != entitlements:
            raise ValueError("unexpected signing entitlements")


def expected_entitlements(suffix):
    identifier = "com.er1nz.Anipad" + suffix
    result = {
        "application-identifier": identifier,
        "com.apple.private.security.container-required": identifier,
        "com.apple.security.application-groups": ["group.com.er1nz.Anipad.runtime"],
    }
    if suffix != ".Share":
        result.update({
            "com.apple.developer.kernel.extended-virtual-addressing": True,
            "com.apple.developer.kernel.increased-memory-limit": True,
        })
    if suffix == ".Helper":
        result.update({"get-task-allow": True, "platform-application": True})
    return result


def verify_ipa(path):
    with ZipFile(path) as ipa:
        names = ipa.namelist()
        if len(set(names)) != len(names):
            raise ValueError("archive contains duplicate entries")
        for root, name, suffix in ((APP, "AniPad", ""), (HELPER, "Reynard Helper", ".Helper"),
                                   (SHARE, "AniPadShare", ".Share")):
            info = plistlib.loads(ipa.read(root + "Info.plist"))
            expected = {
                "CFBundleIdentifier": "com.er1nz.Anipad" + suffix,
                "CFBundleShortVersionString": "1.2.1",
                "CFBundleVersion": "10202",
                "CFBundleExecutable": name,
            }
            if root in (APP, SHARE):
                expected["MinimumOSVersion"] = "15.0"
            if root == APP:
                reason = info.get("NSFaceIDUsageDescription")
                modes = info.get("UIBackgroundModes")
                if not isinstance(reason, str) or not reason.strip():
                    raise ValueError("invalid Face ID usage description")
                if not isinstance(modes, list) or "audio" not in modes:
                    raise ValueError("missing background audio mode")
            if root == APP and not any("anipad" in entry.get("CFBundleURLSchemes", [])
                                       for entry in info.get("CFBundleURLTypes", [])):
                raise ValueError("missing AniPad URL scheme")
            if root == SHARE:
                extension = info.get("NSExtension", {})
                if extension.get("NSExtensionPointIdentifier") != "com.apple.share-services":
                    raise ValueError("unexpected share extension point")
                if extension.get("NSExtensionPrincipalClass") != "ShareController":
                    raise ValueError("unexpected share extension controller")
                rule = extension.get("NSExtensionAttributes", {}).get("NSExtensionActivationRule")
                if rule != {"NSExtensionActivationSupportsWebURLWithMaxCount": 1,
                            "NSExtensionActivationSupportsText": True}:
                    raise ValueError("unexpected share activation rule")
            for key, value in expected.items():
                if info.get(key) != value:
                    raise ValueError(f"{root}Info.plist: {key}: expected {value!r}, got {info.get(key)!r}")
            if not ipa.getinfo(root + name).file_size:
                raise ValueError(f"empty executable: {root}{name}")
            try:
                verify_macho(ipa.read(root + name), 15, expected_entitlements(suffix))
            except ValueError as exc:
                raise ValueError(f"{root}{name}: {exc}") from exc
        for name in ("XUL", "GeckoView.framework/GeckoView"):
            try:
                verify_macho(ipa.read(APP + "Frameworks/" + name), 13)
            except ValueError as exc:
                raise ValueError(f"{name}: {exc}") from exc
        if bad := ipa.testzip():
            raise ValueError(f"corrupt archive entry: {bad}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: verify_ipa.py PATH_TO_IPA")
    try:
        verify_ipa(sys.argv[1])
    except (OSError, KeyError, ValueError, BadZipFile) as exc:
        sys.exit(f"IPA verification failed: {exc}")
    print("Verified AniPad 1.2.1 (10202), IDs, ARM64 app/Helper/Share/GeckoView/XUL, iOS minimums, signing entitlements and ZIP integrity (not cryptographic signature verification)")
