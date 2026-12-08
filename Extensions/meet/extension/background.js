// ADR 0018 D15
const HOST = "com.razah.awaaz.meet";

// ADR 0018 D5
chrome.runtime.onConnect.addListener((page) => {
  if (page.name !== "meet") return;
  const host = chrome.runtime.connectNative(HOST);
  const speaking = new Set();
  let hostOpen = true;
  let pageOpen = true;
  let left = false;

  host.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    hostOpen = false;
    if (!pageOpen) return;
    pageOpen = false;
    page.disconnect();
  });

  page.onMessage.addListener((message) => {
    if (!hostOpen || left) return;
    if (message.type === "speaking") speaking.add(message.name);
    if (message.type === "stopped") speaking.delete(message.name);
    if (message.type === "left") left = true;
    host.postMessage(message);
  });

  // ADR 0018 D6
  page.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    pageOpen = false;
    if (!hostOpen || left) return;
    left = true;
    const end = Date.now();
    for (const name of speaking) host.postMessage({ type: "stopped", name, end });
    host.postMessage({ type: "left" });
  });
});
