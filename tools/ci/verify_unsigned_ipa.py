#!/usr/bin/env python3
"""Check that an unsigned ClickType IPA kept the hand-written Info.plist keys."""
from __future__ import annotations
import plistlib
import sys
import zipfile


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: verify_unsigned_ipa.py <ipa>", file=sys.stderr)
        return 2
    ipa = zipfile.ZipFile(sys.argv[1])
    names = ipa.namelist()
    app_plist = next(
        n
        for n in names
        if n.startswith("Payload/") and n.endswith(".app/Info.plist") and "/PlugIns/" not in n
    )
    kb_plist = next(n for n in names if n.endswith(".appex/Info.plist"))
    app = plistlib.loads(ipa.read(app_plist))
    kb = plistlib.loads(ipa.read(kb_plist))

    assert app["CFBundleIdentifier"] == "app.clicktype.offline", app["CFBundleIdentifier"]
    assert kb["CFBundleIdentifier"] == "app.clicktype.offline.keyboard", kb["CFBundleIdentifier"]
    assert app.get("CFBundleDisplayName") == "ClickType", app.get("CFBundleDisplayName")
    assert kb.get("CFBundleDisplayName") == "ClickType", kb.get("CFBundleDisplayName")
    assert app.get("CFBundleShortVersionString") == "1.0.0", app.get("CFBundleShortVersionString")
    assert kb.get("CFBundleShortVersionString") == "1.0.0", kb.get("CFBundleShortVersionString")
    assert "NSMicrophoneUsageDescription" in app and "NSSpeechRecognitionUsageDescription" in app
    assert "NSMicrophoneUsageDescription" in kb and "NSSpeechRecognitionUsageDescription" in kb
    ext = kb["NSExtension"]
    assert ext["NSExtensionPointIdentifier"] == "com.apple.keyboard-service"
    assert ext["NSExtensionAttributes"]["RequestsOpenAccess"] is True

    app_dir = app_plist[: -len("Info.plist")]
    assets_car = f"{app_dir}Assets.car"
    assert assets_car in names, f"Missing {assets_car} in IPA; entries: {[n for n in names if n.startswith(app_dir)]}"
    assert ipa.getinfo(assets_car).file_size > 0, f"Empty {assets_car}"

    assert app.get("CFBundleIconName") == "AppIcon", f"Expected CFBundleIconName=AppIcon, got {app.get('CFBundleIconName')}"
    assert "CFBundleIcons" in app, f"Missing CFBundleIcons in {app_plist}"
    assert "CFBundleIcons~ipad" in app, f"Missing CFBundleIcons~ipad in {app_plist}"

    expected_ipad_orientations = {
        "UIInterfaceOrientationPortrait",
        "UIInterfaceOrientationPortraitUpsideDown",
        "UIInterfaceOrientationLandscapeLeft",
        "UIInterfaceOrientationLandscapeRight",
    }
    actual_ipad_orientations = app.get("UISupportedInterfaceOrientations~ipad") or []
    assert set(actual_ipad_orientations) == expected_ipad_orientations and len(actual_ipad_orientations) == 4, (
        f"Unexpected UISupportedInterfaceOrientations~ipad: {actual_ipad_orientations}"
    )

    icon_entries = [
        n for n in names if n.startswith(app_dir) and "/PlugIns/" not in n and ("Assets.car" in n or "AppIcon" in n)
    ]
    print(f"OK {app_plist}")
    print(f"OK {kb_plist}")
    print(f"OK icon bundle files: {icon_entries}")
    print(f"OK CFBundleIconName={app.get('CFBundleIconName')}")
    print(f"OK CFBundleIcons={app.get('CFBundleIcons')}")
    print(f"OK CFBundleIcons~ipad={app.get('CFBundleIcons~ipad')}")
    print(f"OK UISupportedInterfaceOrientations~ipad={actual_ipad_orientations}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
