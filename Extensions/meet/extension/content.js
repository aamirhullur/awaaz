(() => {
  // ADR 0018 D3
  const SCAN_DELAY_MS = 250;
  // ADR 0018 D2
  const WATCH = {
    childList: true,
    subtree: true,
    attributes: true,
    attributeFilter: ["class", "aria-label", "data-audio-level", "data-is-muted", "data-participant-id", "data-self-name", "data-tooltip"],
  };
  const BETWEEN = { people: null, muted: null };

  const call = new Call();
  const observer = new MutationObserver(changed);
  let port = null;
  let stopped = false;
  let timer = 0;
  let due = Infinity;
  let watching = null;
  let lastMic = null;
  let micAtStart = null;
  let micCurrent = false;

  function readAt(at) {
    if (stopped || at >= due) return;
    clearTimeout(timer);
    due = at;
    timer = setTimeout(scan, Math.max(0, at - Date.now()));
  }

  // ADR 0018 D2
  function step() {
    const code = meetingCode(location.pathname);
    const phase = pagePhase(document, code);
    const opening = !call.inCall;
    for (const message of call.enter(code, phase, Date.now())) {
      send(message);
      if (stopped) return null;
    }
    if (opening && call.inCall) {
      micAtStart = lastMic;
      micCurrent = false;
    }
    const toggle = code === null ? null : micToggle(document);
    if (toggle !== null) lastMic = { toggle: new WeakRef(toggle), value: toggle.getAttribute("data-is-muted") };
    watch(code === null ? null : WATCH);
    return phase;
  }

  function changed() {
    if (stopped) return;
    step();
    if (call.inCall) readAt(Date.now() + SCAN_DELAY_MS);
  }

  function scan() {
    timer = 0;
    due = Infinity;
    if (stopped) return;
    const phase = step();
    if (stopped || !call.inCall) return;
    const read = phase === "in" ? readCall(document) : BETWEEN;
    read.muted = currentMute(read.muted);
    for (const message of call.next(read, Date.now())) {
      send(message);
      if (stopped) return;
    }
    const wakeAt = call.wakeAt;
    if (wakeAt !== null) readAt(wakeAt);
  }

  // ADR 0018 D10
  function currentMute(muted) {
    if (muted === null || micCurrent) return muted;
    const toggle = micToggle(document);
    const before = micAtStart;
    if (before !== null && before.toggle.deref() === toggle && before.value === toggle.getAttribute("data-is-muted")) return null;
    micCurrent = true;
    return muted;
  }

  function watch(options) {
    if (options === watching) return;
    watching = options;
    observer.disconnect();
    if (options) observer.observe(document, options);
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
    watch(null);
    clearTimeout(timer);
    navigation.removeEventListener("currententrychange", changed);
  }

  navigation.addEventListener("currententrychange", changed);
  changed();
})();
