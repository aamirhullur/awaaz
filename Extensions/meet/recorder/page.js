(() => {
  // ADR 0018 D13
  let port = null;
  const marker = SELECTORS.selfName.attribute;
  const tileCss = SELECTORS.tile.css.join(", ");
  const micCss = SELECTORS.mic.css.join(", ");
  const aliases = new Map();
  let last = "";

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
    if (code === null) return { path: location.pathname, phase };
    const screen = outsideScreen(document);
    const toggle = micToggle(document);
    return {
      path: location.pathname,
      phase,
      screen: screen && { words: screen.words, tag: screen.element.tagName.toLowerCase(), role: screen.element.getAttribute("role") },
      near: nearMisses(document),
      tiles: participantTiles(document).map((tile) => ({
        p: alias(tile.getAttribute("data-participant-id") ?? ""),
        drawn: drawn(tile),
        self: tile.getAttribute(marker),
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

  function note(event, records = []) {
    const code = meetingCode(location.pathname);
    const started = performance.now();
    const phase = pagePhase(document, code);
    const ms = Math.round((performance.now() - started) * 10) / 10;
    record({ kind: event, records: records.length, changes: changes(records), phaseMs: ms });
    const state = page(code, phase);
    const text = JSON.stringify(state);
    if (text === last) return;
    last = text;
    record({ kind: "page", ...state });
  }

  new MutationObserver((records) => note("batch", records)).observe(document, WATCH);
  navigation.addEventListener("currententrychange", () => note("navigate"));
  record({ kind: "start", version: chrome.runtime.getManifest().version });
  note("navigate");
})();
