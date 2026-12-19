// MPL-2.0. Included in GeckoViewStartup.sys.mjs on the parent process only.
// Credentials stay in memory, outside prefs and content processes.
let aniPadLogin = null;
let aniPadDetach = null;

// Each check has a public request URL and a separate, local-only proof.
// Network responses cannot establish the route by echoing the request URL.
const aniPadChecks = new Map();
function observeAniPadProxyCheck(check) {
  const { proof, url, host, port, kind } = check;
  aniPadChecks.get(proof)?.();
  if (!url || !proof || !host || !port || !["http", "socks5"].includes(kind)) {
    return;
  }
  const topic = "http-on-examine-response";
  const prepare = "http-on-modify-request";
  const stop = () => {
    Services.obs.removeObserver(observer, topic);
    Services.obs.removeObserver(observer, prepare);
    aniPadChecks.delete(proof);
  };
  const observer = (subject, event) => {
    const channel = subject.QueryInterface(Ci.nsIHttpChannel);
    if (channel.URI.spec !== url) {
      return;
    }
    if (event === prepare) {
      // WebExecutor normally suppresses auth challenges. Only allow our
      // configured HTTP proxy handler on this anonymous, single-use request.
      if (kind === "http" && aniPadLogin?.kind === kind &&
          aniPadLogin.host === host && aniPadLogin.port === port) {
        channel.QueryInterface(Ci.nsIHttpChannelInternal).blockAuthPrompt = false;
      }
      return;
    }
    stop();
    const proxy = channel.QueryInterface(Ci.nsIProxiedChannel).proxyInfo;
    const expected = kind === "socks5" ? "socks" : "http";
    if (proxy?.type === expected && proxy.host.toLowerCase() === host && proxy.port === port) {
      channel.setResponseHeader("X-AniPad-Proxy-Route", proof, false);
    }
  };
  Services.obs.addObserver(observer, topic);
  Services.obs.addObserver(observer, prepare);
  aniPadChecks.set(proof, stop);
}

function configureAniPadProxy(next) {
  const previous = aniPadLogin;
  if (previous && next && ["id", "kind", "host", "port", "username", "password"]
      .every(key => previous[key] === next[key])) {
    return;
  }
  aniPadLogin = null;
  aniPadDetach?.();
  aniPadDetach = null;
  if (previous?.kind === "http" || next?.kind === "http") {
    // Gecko caches HTTP challenge responses independently of network.proxy.*.
    Services.obs.notifyObservers(null, "net:clear-active-logins");
  }
  if (!next?.username || !next.password || !next.host || !next.port) {
    return;
  }
  const matches = info => info?.host?.toLowerCase() === next.host && info.port === next.port;
  if (next.kind === "http") {
    const { WebRequest } = ChromeUtils.importESModule("resource://gre/modules/WebRequest.sys.mjs");
    const tried = new Set();
    const answer = request => {
      if (aniPadLogin !== next || request.isProxy !== true || !request.requestId ||
          request.proxyInfo?.type !== "http" || !matches(request.proxyInfo) ||
          !matches(request.challenger)) {
        return undefined;
      }
      if (tried.has(request.requestId)) {
        return { cancel: true };
      }
      if (tried.size >= 256) {
        tried.delete(tried.values().next().value);
      }
      tried.add(request.requestId);
      return { authCredentials: { username: next.username, password: next.password } };
    };
    WebRequest.onAuthRequired.addListener(answer, null, ["blocking"]);
    aniPadDetach = () => WebRequest.onAuthRequired.removeListener(answer);
  } else if (next.kind === "socks5") {
    const service = Cc["@mozilla.org/network/protocol-proxy-service;1"]
      .getService(Ci.nsIProtocolProxyService);
    const filter = {
      QueryInterface: ChromeUtils.generateQI(["nsIProtocolProxyChannelFilter"]),
      applyFilter(channel, info, callback) {
        let result = info;
        try {
          if (aniPadLogin === next && info?.type === "socks" && matches(info)) {
            result = service.newProxyInfoWithAuth(
              "socks", next.host, next.port, next.username, next.password,
              "", next.id, Ci.nsIProxyInfo.TRANSPARENT_PROXY_RESOLVES_HOST, 10, null
            );
          }
        } finally {
          callback.onProxyFilterResult(result);
        }
      },
    };
    service.registerChannelFilter(filter, 0);
    aniPadDetach = () => service.unregisterChannelFilter(filter);
  } else {
    return;
  }
  aniPadLogin = next;
}
