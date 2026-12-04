(() => {
  // ADR 0013 D329
  const SPEAKING = ["Oaajhc", "HX2H7", "wEsLMd", "OgVli"];
  const SILENT = "gjg47c";
  const boot = self.__meetBoot;
  const options = boot.page;
  let state = null;
  let screen = null;
  let peopleOpen;
  let cameraOff;

  function el(tag, attributes = {}, ...children) {
    const node = document.createElement(tag);
    for (const [name, value] of Object.entries(attributes)) {
      if (name === "onclick") node.addEventListener("click", value);
      else if (value !== null && value !== undefined) node.setAttribute(name, value);
    }
    node.append(...children);
    return node;
  }

  function set(node, name, value) {
    if (value === null) {
      if (node.hasAttribute(name)) node.removeAttribute(name);
    } else if (node.getAttribute(name) !== String(value)) {
      node.setAttribute(name, String(value));
    }
  }

  function write(node, value) {
    if (node.textContent !== value) node.textContent = value;
  }

  function icon(name) {
    return el("i", { class: "google-material-icons", "aria-hidden": "true" }, name);
  }

  function act(kind) {
    fetch(`/__emulator/act?do=${kind}`, { method: "POST" });
  }

  function micButton() {
    return el("button", { class: "round mic", "data-mute-button": "", onclick: () => act(state.self.muted ? "unmute" : "mute") }, icon("mic"));
  }

  function showMic(button, muted) {
    const label = `Turn ${muted ? "on" : "off"} microphone (ctrl + d)`;
    set(button, "data-is-muted", muted);
    set(button, "aria-label", label);
    set(button, "data-tooltip", label);
    write(button.firstChild, muted ? "mic_off" : "mic");
    button.classList.toggle("off", muted);
  }

  function cameraButton() {
    const button = el("button", { class: "round camera" }, icon("videocam"));
    button.addEventListener("click", () => {
      cameraOff = !cameraOff;
      showCamera(button);
    });
    showCamera(button);
    return button;
  }

  function showCamera(button) {
    const label = `Turn ${cameraOff ? "on" : "off"} camera (ctrl + e)`;
    set(button, "data-is-muted", cameraOff);
    set(button, "aria-label", label);
    set(button, "data-tooltip", label);
    write(button.firstChild, cameraOff ? "videocam_off" : "videocam");
    button.classList.toggle("off", cameraOff);
  }

  function leaveButton() {
    return el("button", { class: "round leave", "aria-label": "Leave call", "data-tooltip": "Leave call", onclick: () => act("leave") }, icon("call_end"));
  }

  function avatar(name) {
    return el("div", { class: "avatar", "aria-hidden": "true" }, name.slice(0, 1).toUpperCase());
  }

  function lobby() {
    const mic = micButton();
    const node = el(
      "div",
      { role: "main", class: "lobby" },
      el(
        "div",
        { class: "preview" },
        el("video", { "aria-label": "Your camera preview", muted: "", playsinline: "" }),
        el("div", { class: "preview-name" }, el("span", { class: "notranslate" }, state.self.name)),
        el("div", { role: "toolbar", class: "preview-tools" }, mic, cameraButton(), leaveButton()),
      ),
      el("div", { class: "lobby-side" }, el("h1", {}, "Asking to be let in..."), el("p", {}, "You'll join the call when someone lets you in")),
    );
    return { node, mic };
  }

  function prejoin() {
    const mic = micButton();
    const join = el("button", { class: "text primary", onclick: () => act("join") });
    const node = el(
      "div",
      { role: "main", class: "lobby" },
      el(
        "div",
        { class: "preview" },
        el("video", { "aria-label": "Your camera preview", muted: "", playsinline: "" }),
        el("div", { class: "preview-name" }, el("span", { class: "notranslate" }, state.self.name)),
        el("div", { role: "toolbar", class: "preview-tools" }, mic, cameraButton()),
      ),
      el("div", { class: "lobby-side" }, el("h1", {}, "Ready to join?"), el("div", { class: "actions" }, join)),
    );
    return { node, mic, join };
  }

  function call() {
    const mic = micButton();
    const people = el("button", { class: "round people", "aria-label": "People", "data-tooltip": "People", onclick: togglePeople }, icon("people"), el("span", { class: "count" }));
    const grid = el("div", { class: "grid" });
    const node = el(
      "div",
      { jsname: "BOHaEe", role: "main", class: "call", "data-meeting-title": state.title },
      el("div", { class: "stage" }, grid),
      el(
        "div",
        { class: "bar" },
        el("div", { class: "code" }, state.code),
        el("div", { role: "toolbar", class: "controls" }, mic, cameraButton(), el("button", { class: "round", "aria-label": "Share screen", "data-tooltip": "Share screen" }, icon("present_to_all")), leaveButton()),
        el("div", { class: "side" }, people, el("button", { class: "round", "aria-label": "Chat with everyone", "data-tooltip": "Chat with everyone" }, icon("chat"))),
      ),
    );
    return { node, mic, grid, people, stage: node.firstChild, tiles: new Map(), panel: null };
  }

  function left() {
    return {
      node: el(
        "div",
        { role: "main", class: "left" },
        el("h1", {}, "You left the meeting"),
        el(
          "div",
          { class: "actions" },
          el("button", { class: "text", onclick: () => act("join") }, "Rejoin"),
          el("button", { class: "text primary", onclick: () => location.assign("/") }, "Return to home screen"),
        ),
      ),
    };
  }

  function tile(person) {
    const name = el("span", { class: "notranslate zWGUib" });
    const label = el("div", { class: "label", "data-tooltip-id": `tt-${person.participantId.split("/").pop()}`, "data-tooltip-anchor-boundary-type": "" }, name);
    const wrap = el("div", { class: "name" }, label);
    const ring = el("div", { jscontroller: "ES310d", class: `ring ${SILENT}`, "data-audio-level": "0" });
    const node = el("div", { class: "tile", "data-participant-id": person.participantId, "data-requested-participant-id": person.participantId }, avatar(person.name), wrap, ring);
    return { node, wrap, name, ring, micOff: null };
  }

  function showTile(view, person) {
    // ADR 0013 D330
    set(view.node, "data-self-name", person.self ? person.name : null);
    set(view.wrap, "data-self-name", person.self || options.selfNameOnEveryTile ? state.self.name : null);
    write(view.name, person.self ? "You" : person.name);
    for (const name of SPEAKING) view.ring.classList.toggle(name, person.speaking);
    view.ring.classList.toggle(SILENT, !person.speaking);
    set(view.ring, "data-audio-level", person.speaking ? 3 : 0);
    if (person.muted && !view.micOff) {
      view.micOff = el("div", { class: "mic-off" }, icon("mic_off"));
      view.node.append(view.micOff);
    } else if (!person.muted && view.micOff) {
      view.micOff.remove();
      view.micOff = null;
    }
  }

  function row(person) {
    const node = el(
      "div",
      { role: "listitem", "aria-label": person.name, "data-participant-id": person.participantId },
      avatar(person.name),
      el("div", { class: "who" }, el("span", { class: "zWGUib notranslate" }, person.name), person.self ? el("span", { class: "you" }, "(You)") : ""),
    );
    return { node, micOff: null };
  }

  function showRow(view, person) {
    if (person.muted && !view.micOff) {
      view.micOff = icon("mic_off");
      view.node.append(view.micOff);
    } else if (!person.muted && view.micOff) {
      view.micOff.remove();
      view.micOff = null;
    }
  }

  function reconcile(views, parent, people, make, show) {
    const present = new Set(people.map((person) => person.participantId));
    for (const [id, view] of views) {
      if (present.has(id)) continue;
      view.node.remove();
      views.delete(id);
    }
    let previous = null;
    for (const person of people) {
      let view = views.get(person.participantId);
      if (!view) {
        view = make(person);
        views.set(person.participantId, view);
      }
      show(view, person);
      const place = previous ? previous.nextSibling : parent.firstChild;
      if (view.node !== place) parent.insertBefore(view.node, place);
      previous = view.node;
    }
  }

  function togglePeople() {
    peopleOpen = !peopleOpen;
    render(state);
  }

  function showPeople(view) {
    set(view.people, "aria-pressed", peopleOpen);
    write(view.people.lastChild, String(state.people.length));
    if (peopleOpen && !view.panel) {
      const list = el("div", { role: "list", "aria-label": "Participants" });
      view.panel = { node: el("aside", { class: "panel", "aria-label": "People" }, el("h2", {}, "People"), list), list, rows: new Map() };
      view.stage.append(view.panel.node);
    } else if (!peopleOpen && view.panel) {
      view.panel.node.remove();
      view.panel = null;
    }
    if (view.panel) reconcile(view.panel.rows, view.panel.list, state.people, row, showRow);
  }

  function render(next) {
    const fresh = state === null || next.resets !== state.resets;
    state = next;
    if (fresh) {
      peopleOpen = options.peoplePanel;
      cameraOff = true;
    }
    if (fresh || screen.phase !== state.phase) {
      const built = { prejoin, lobby, call, left }[state.phase]();
      built.phase = state.phase;
      if (screen) screen.node.replaceWith(built.node);
      else document.body.prepend(built.node);
      screen = built;
    }
    if (screen.mic) showMic(screen.mic, state.self.muted);
    if (screen.join) write(screen.join, state.joinButton);
    if (state.phase === "call") {
      reconcile(screen.tiles, screen.grid, state.people, tile, showTile);
      showPeople(screen);
    }
    const title = state.phase === "left" ? "Meet" : `Meet - ${state.code}`;
    if (document.title !== title) document.title = title;
    self.__meetEmulator = { time: state.time, phase: state.phase, revision: state.revision };
  }

  render(boot.state);
  new EventSource("/__emulator/events").addEventListener("message", (event) => render(JSON.parse(event.data)));
})();
