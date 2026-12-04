(() => {
  // ADR 0018 D13
  let port = null;
  const marker = SELECTORS.selfName.attribute;
  const tileCss = SELECTORS.tile.css.join(", ");
  const micCss = SELECTORS.mic.css.join(", ");
  const aliases = new Map();
  let last = "";
  let firstSelf = null;
  let batches = null;

  function record(entry) {
    if (port === null) {
      if (!chrome.runtime?.id) return;
      port = chrome.runtime.connect({ name: "meet-recorder" });
      port.onDisconnect.addListener(() => {
        void chrome.runtime.lastError;
        port = null;
      });
    }
    port.postMessage({ t: Date.now(), ...entry });
  }

  function token(text) {
    let a = 0xdeadbeef;
    let b = 0x41c6ce57;
    for (let i = 0; i < text.length; i += 1) {
      const c = text.charCodeAt(i);
      a = Math.imul(a ^ c, 2654435761);
      b = Math.imul(b ^ c, 1597334677);
    }
    a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909);
    b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
    return `h:${(b >>> 0).toString(16).padStart(8, "0")}${(a >>> 0).toString(16).padStart(8, "0")}`;
  }

  function selfName(tile) {
    if (!tile.hasAttribute(marker)) return null;
    const name = cleanName(tile.getAttribute(marker));
    if (name === null) return { empty: true, first: false };
    firstSelf ??= name;
    return { name: token(name), empty: false, first: name === firstSelf };
  }

  function alias(id) {
    if (!aliases.has(id)) aliases.set(id, `p${aliases.size + 1}`);
    return aliases.get(id);
  }

  function within(node, css) {
    return node.closest(css) !== null || node.querySelector(css) !== null;
  }

  function inTile(element) {
    for (let tile = element.closest(tileCss); tile; tile = tile.parentElement?.closest(tileCss) ?? null) {
      if (holds(tile, SELECTORS.audio.css)) return true;
    }
    return [...element.querySelectorAll(tileCss)].some((tile) => holds(tile, SELECTORS.audio.css));
  }

  function kind(node, target) {
    const element = node?.nodeType === 1 ? node : (node?.parentElement ?? (target?.nodeType === 1 ? target : target?.parentElement));
    if (!element) return "other";
    if (inTile(element)) return "tile";
    if (within(element, micCss)) return "mic";
    if (within(element, SELECTORS.screen.css)) return "screen";
    return "other";
  }

  function drawn(element) {
    if (!element.checkVisibility({ checkVisibilityCSS: true, visibilityProperty: true })) return "hidden";
    return rendered(element) ? "drawn" : "no box";
  }

  function tileLabelKind(tile) {
    const label = tileLabel(tile);
    if (label === null) return null;
    return SELECTORS.selfLabel.labels.includes(label) ? "self label" : "name";
  }

  function nearMisses(doc) {
    const { css, not, texts } = SELECTORS.screen;
    const found = [];
    for (const element of doc.querySelectorAll(css)) {
      for (const source of ["text", "label"]) {
        const words = screenWords(source === "text" ? element.textContent : element.getAttribute("aria-label"));
        const phrase = texts.find((text) => words.includes(text));
        if (phrase === undefined) continue;
        const panel = element.closest(not) !== null;
        const shown = drawn(element);
        if (words === phrase && !panel && shown === "drawn") continue;
        found.push({ words: phrase, source, extra: words.length - phrase.length, panel, drawn: shown });
      }
    }
    return found;
  }

  function page(code, phase) {
    if (code === null) return { code: null, phase };
    const screen = outsideScreen(document);
    const toggle = micToggle(document);
    return {
      code: token(code),
      phase,
      screen: screen && { words: screen.words, tag: screen.element.tagName.toLowerCase(), role: screen.element.getAttribute("role") },
      near: nearMisses(document),
      tiles: participantTiles(document).map((tile) => ({
        p: alias(tile.getAttribute("data-participant-id") ?? ""),
        drawn: drawn(tile),
        self: selfName(tile),
        selfInside: tile.querySelectorAll(`[${marker}]`).length,
        speaks: holds(tile, SELECTORS.speaking.css),
        label: tileLabelKind(tile),
      })),
      mic: toggle && { muted: toggle.getAttribute("data-is-muted"), drawn: drawn(toggle) },
    };
  }

  function changes(records) {
    const counts = {};
    const count = (key) => {
      counts[key] = (counts[key] ?? 0) + 1;
    };
    for (const change of records) {
      if (change.type === "childList") {
        for (const node of change.addedNodes) count(`added ${kind(node, change.target)}`);
        for (const node of change.removedNodes) count(`removed ${kind(node, change.target)}`);
      } else if (change.type === "attributes") {
        count(`${change.attributeName} ${kind(change.target)}`);
      } else if (change.type === "characterData") {
        count(`text ${kind(null, change.target)}`);
      }
    }
    return counts;
  }

  function timed(work) {
    const started = performance.now();
    const value = work();
    return [value, Math.round((performance.now() - started) * 10) / 10];
  }

  function add(sum, ms) {
    sum.max = Math.max(sum.max, ms);
    sum.total = Math.round((sum.total + ms) * 10) / 10;
  }

  function flush() {
    if (batches === null) return;
    clearTimeout(batches.timer);
    const { timer, ...entry } = batches;
    batches = null;
    record(entry);
  }

  function note(event, records = []) {
    const code = meetingCode(location.pathname);
    const [counts, changesMs] = timed(() => changes(records));
    const [phase, phaseMs] = timed(() => pagePhase(document, code));
    const [state, pageMs] = timed(() => page(code, phase));
    if (event === "batch") {
      batches ??= { kind: "batches", batches: 0, records: 0, changes: {}, phaseMs: { max: 0, total: 0 }, pageMs: { max: 0, total: 0 }, changesMs: { max: 0, total: 0 }, timer: setTimeout(flush, 1000) };
      batches.batches += 1;
      batches.records += records.length;
      for (const [key, n] of Object.entries(counts)) batches.changes[key] = (batches.changes[key] ?? 0) + n;
      add(batches.phaseMs, phaseMs);
      add(batches.pageMs, pageMs);
      add(batches.changesMs, changesMs);
    } else {
      flush();
      record({ kind: event, phaseMs, pageMs });
    }
    const text = JSON.stringify(state);
    if (text === last) return;
    last = text;
    record({ kind: "page", ...state });
  }

  new MutationObserver((records) => note("batch", records)).observe(document, WATCH);
  navigation.addEventListener("currententrychange", () => note("navigate"));
  globalThis.addEventListener?.("pagehide", flush);
  record({ kind: "start", version: chrome.runtime.getManifest().version });
  note("navigate");
})();
