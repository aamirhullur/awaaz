(() => {
  // ADR 0018 D3
  const SCAN_DELAY_MS = 250;
  const BEFORE_CALL = { childList: true, subtree: true };
  const IN_CALL = {
    childList: true,
    subtree: true,
    attributes: true,
    attributeFilter: ["class", "aria-label", "data-audio-level", "data-is-muted", "data-self-name"],
  };

  const call = new Call();
  const observer = new MutationObserver(schedule);
  let port = null;
  let stopped = false;
  let scanTimer = 0;
  let wakeTimer = 0;
  let inCall = false;

  function schedule() {
    if (stopped || scanTimer) return;
    scanTimer = setTimeout(scan, SCAN_DELAY_MS);
  }

  function scan() {
    scanTimer = 0;
    if (stopped) return;
    const read = readCall(document, location.pathname);
    for (const message of call.next(read, Date.now())) {
      send(message);
      if (stopped) return;
    }
    clearTimeout(wakeTimer);
    const wakeAt = call.wakeAt;
    wakeTimer = wakeAt === null ? 0 : setTimeout(scan, Math.max(0, wakeAt - Date.now()));
    watch(read.inCall);
  }

  function watch(now) {
    if (now === inCall) return;
    inCall = now;
    observer.disconnect();
    observer.observe(document, inCall ? IN_CALL : BEFORE_CALL);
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
    observer.disconnect();
    clearTimeout(scanTimer);
    clearTimeout(wakeTimer);
  }

  observer.observe(document, BEFORE_CALL);
  scan();
})();
