"""Extend the pinned GeckoView startup module in the staged app only."""
from hashlib import sha256
from pathlib import Path
import sys

module = Path(sys.argv[1]) / "moz-src/mobile/shared/components/geckoview/GeckoViewStartup.sys.mjs"
original = module.read_bytes()
if sha256(original).hexdigest() != "95f996effefa306eb0a5d2e7d8fdc53554c25420bb7be6bcd6bf651211bbf76d":
    raise SystemExit("Unexpected GeckoView startup module, review proxy integration")
source = original.decode()
source = source.replace('          "GeckoView:SetDefaultPrefs",',
                        '          "AniPad:ProxyLogin",\n          "AniPad:ProxyCheck",\n          "GeckoView:SetDefaultPrefs",')
source = source.replace('      case "GeckoView:SetDefaultPrefs": {', '''      case "AniPad:ProxyLogin":
        configureAniPadProxy(aData);
        break;
      case "AniPad:ProxyCheck":
        observeAniPadProxyCheck(aData);
        break;
      case "GeckoView:SetDefaultPrefs": {''')
if any(source.count(f'"AniPad:{name}"') != 2 for name in ("ProxyLogin", "ProxyCheck")):
    raise SystemExit("Proxy event registration failed")
module.write_bytes((source + "\n" + Path("src/ProxyAuth.js").read_text(encoding="utf-8")).encode())
