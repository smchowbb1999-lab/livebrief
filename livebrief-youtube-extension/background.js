const PENDING_CAPTURE_KEY = "pendingCapture";

chrome.sidePanel
  .setPanelBehavior({ openPanelOnActionClick: false })
  .catch((error) => console.warn("Unable to set side panel behavior", error));

chrome.action.onClicked.addListener(async (tab) => {
  if (!tab?.windowId) return;

  const openPanel = chrome.sidePanel.open({ windowId: tab.windowId }).catch((error) => {
    console.warn("Unable to open LiveBrief side panel", error);
  });

  const capture = {
    createdAt: Date.now(),
    tab: {
      id: tab.id,
      title: tab.title,
      url: tab.url,
      windowId: tab.windowId
    }
  };

  try {
    if (!isCapturablePage(tab)) {
      throw new Error("Select a normal website tab with audio before starting LiveBrief.");
    }

    const streamId = chrome.tabCapture.getMediaStreamId({ targetTabId: tab.id });
    await openPanel;
    capture.streamId = await streamId;
    await chrome.storage.session.set({ [PENDING_CAPTURE_KEY]: capture });
    chrome.runtime.sendMessage({ type: "LIVEBRIEF_CAPTURE_READY", capture }).catch(() => {});
  } catch (error) {
    const failedCapture = {
      ...capture,
      error: error?.message || String(error)
    };
    await openPanel;
    await chrome.storage.session.set({ [PENDING_CAPTURE_KEY]: failedCapture });
    chrome.runtime.sendMessage({ type: "LIVEBRIEF_CAPTURE_ERROR", capture: failedCapture }).catch(() => {});
  }
});

function isCapturablePage(tab) {
  if (!tab?.id || !tab.url) return false;
  return tab.url.startsWith("http://") || tab.url.startsWith("https://");
}
