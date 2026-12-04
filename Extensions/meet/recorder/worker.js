importScripts("background.js");

// ADR 0018 D13
const RECORDER = "com.razah.awaaz.meet.recorder";
let log = null;
let gone = false;

function record(entry) {
  if (gone) return;
  if (log === null) {
    log = chrome.runtime.connectNative(RECORDER);
    log.onDisconnect.addListener(() => {
      void chrome.runtime.lastError;
      gone = true;
      log = null;
    });
  }
  log.postMessage(entry);
}

chrome.runtime.onConnect.addListener((page) => {
  if (page.name === "meet-recorder") {
    page.onMessage.addListener((entry) => record(entry));
    page.onDisconnect.addListener(() => void chrome.runtime.lastError);
  } else if (page.name === "meet") {
    record({ t: Date.now(), kind: "port", event: "opened" });
    page.onMessage.addListener((message) => record({ t: Date.now(), kind: "sent", message }));
    page.onDisconnect.addListener(() => {
      void chrome.runtime.lastError;
      record({ t: Date.now(), kind: "port", event: "closed" });
    });
  }
});
