(() => {
  // ADR 0018 D3
  const SCAN_DELAY_MS = 250;
  const AT_THE_DOOR = { childList: true, subtree: true, attributes: true, attributeFilter: ["data-participant-id"] };
  const IN_CALL = {
    childList: true,
    subtree: true,
    attributes: true,
    attributeFilter: ["class", "aria-label", "data-audio-level", "data-is-muted", "data-self-name", "data-tooltip"],
  };
  const OUTSIDE = { inCall: false };

  const call = new Call();
  const observer = new MutationObserver(() => readAt(Date.now() + SCAN_DELAY_MS));
  let port = null;
  let stopped = false;
  let timer = 0;
  let due = Infinity;
  let watching = null;
  let leftBehind = new Map();

  function readAt(at) {
    if (stopped || at >= due) return;
    clearTimeout(timer);
    due = at;
    timer = setTimeout(scan, Math.max(0, at - Date.now()));
  }

  // ADR 0018 D2
  function scan() {
    timer = 0;
    due = Infinity;
    if (stopped) return;
    const code = meetingCode(location.pathname);
    // ADR 0018 D11
    if (code !== null && leftBehind.size > 0 && !stillDrawn(document, leftBehind)) leftBehind.clear();
    const read = code !== null && leftBehind.size === 0 && admitted(document) ? readCall(document, code) : OUTSIDE;
    for (const message of call.next(read, Date.now())) {
      if (message.type === "left") leftBehind = drawnTiles(document);
      send(message);
      if (stopped) return;
    }
    const wakeAt = call.wakeAt;
    if (wakeAt !== null) readAt(wakeAt);
    watch(code === null ? null : call.code !== null ? IN_CALL : AT_THE_DOOR);
  }

  function watch(options) {
    if (options === watching) return;
    watching = options;
    observer.disconnect();
    if (options) observer.observe(document, options);
  }

  function routed() {
    readAt(Date.now());
  }

  // ADR 0018 D5
  function send(message) {
    if (!port) {
      if (!chrome.runtime?.id) return stop();
      port = chrome.runtime.connect({ name: "meet" });
      port.onDisconnect.addListener(stop);
    }
    port.postMessage(message);
    if (message.type === "left") {
      port.disconnect();
      port = null;
    }
  }

  function stop() {
    stopped = true;
    port = null;
    leftBehind.clear();
    watch(null);
    clearTimeout(timer);
    navigation.removeEventListener("currententrychange", routed);
  }

  navigation.addEventListener("currententrychange", routed);
  scan();
})();
