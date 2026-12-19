// Exercise the exact listener code without opening sockets or using real credentials.
const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
let listener, filter;
const service = {
  registerChannelFilter(value) { assert.ok(!filter); filter = value; },
  unregisterChannelFilter(value) { assert.equal(value, filter); filter = null; },
  newProxyInfoWithAuth(...args) { return args; },
};
const onAuthRequired = {
  addListener(fn, _, options) { assert.equal(options[0], "blocking"); assert.ok(!listener); listener = fn; },
  removeListener(fn) { assert.equal(fn, listener); listener = null; },
};
const observers = new Map();
const [configure, check] = vm.runInNewContext(fs.readFileSync("src/ProxyAuth.js", "utf8") + "\n[configureAniPadProxy, observeAniPadProxyCheck]", {
  Cc: { "@mozilla.org/network/protocol-proxy-service;1": { getService: () => service } },
  Ci: { nsIProxyInfo: { TRANSPARENT_PROXY_RESOLVES_HOST: 1 } },
  ChromeUtils: { generateQI: () => null, importESModule: () => ({ WebRequest: { onAuthRequired } }) },
  Services: { obs: {
    notifyObservers() {},
    addObserver(fn, topic) { if (!observers.has(topic)) observers.set(topic, new Set()); observers.get(topic).add(fn); },
    removeObserver(fn, topic) { assert.ok(observers.get(topic).delete(fn)); },
  } },
});
const endpoint = { host: "proxy.example", port: 3128 };
const login = { ...endpoint, username: "test", password: "fixture", id: "profile", kind: "http" };
const request = { requestId: "1", isProxy: true, challenger: endpoint, proxyInfo: { ...endpoint, type: "http" } };
configure(login);
const original = listener;
configure({ ...login });
assert.equal(listener, original);
for (const change of [{ isProxy: false }, { challenger: { ...endpoint, port: 80 } },
  { challenger: { ...endpoint, host: "other.example" } }, { proxyInfo: null },
  { proxyInfo: { ...endpoint, type: "socks" } }]) {
  assert.equal(listener({ ...request, ...change }), undefined);
}
assert.equal(listener(request).authCredentials.password, login.password);
assert.equal(listener(request).cancel, true);
const special = { ...login, username: "тест+ user", password: 'a:"\\ 🔐' };
configure(special);
assert.equal(original({ ...request, requestId: "stale" }), undefined);
const answer = listener(request).authCredentials;
assert.equal(answer.username, special.username);
assert.equal(answer.password, special.password);
configure({ ...login, kind: "socks5" });
assert.equal(listener, null);
assert.equal(original({ ...request, requestId: "2" }), undefined);
function resolve(info) {
  let result;
  filter.applyFilter(null, info, { onProxyFilterResult(value) { result = value; } });
  return result;
}
const socks = { ...endpoint, type: "socks" };
assert.equal(resolve(null), null);
assert.equal(resolve(request.proxyInfo), request.proxyInfo);
const other = { ...socks, port: 1080 };
assert.equal(resolve(other), other);
assert.deepEqual(resolve(socks), ["socks", endpoint.host, endpoint.port, login.username,
  login.password, "", login.id, 1, 10, null]);
configure({});
assert.equal(filter, null);
console.log("Proxy routing, HTTP challenge isolation, retry and SOCKS5 checks passed");

function response(proxyInfo, spec, topic = "http-on-examine-response") {
  const channel = {
    proxyInfo, URI: { spec }, blockAuthPrompt: true,
    QueryInterface() { return this; },
    setResponseHeader(name, value, merge) {
      assert.equal(name, "X-AniPad-Proxy-Route");
      assert.equal(merge, false);
      this.proof = value;
    },
  };
  for (const fn of observers.get(topic)) fn(channel, topic);
  return channel;
}
const test = { ...endpoint, kind: "http", url: "https://example.org/ru?anipad_check=1", proof: "local-only" };
const http = request.proxyInfo;
configure(login);
check(test);
const prepare = "http-on-modify-request";
assert.equal(response(http, "https://example.org/", prepare).blockAuthPrompt, true);
assert.equal(response(http, test.url, prepare).blockAuthPrompt, false);
assert.equal(response(http, "https://example.org/").proof, undefined);
assert.equal(response(http, test.url).proof, test.proof);
assert.equal(response(http, test.url).proof, undefined);
for (const info of [null, socks, { ...http, port: 80 }, { ...http, host: "other.example" }]) {
  check(test);
  assert.equal(response(info, test.url).proof, undefined);
}
check(test);
const second = { ...test, kind: "socks5", proof: "second", url: test.url + "2" };
check(second);
check({ proof: test.proof });
assert.equal(response(http, test.url).proof, undefined);
assert.equal(response(socks, second.url).proof, second.proof);
for (const callbacks of observers.values()) assert.equal(callbacks.size, 0);
console.log("Proxy check: HTTP, SOCKS5, wrong route, concurrent checks and cleanup passed");
