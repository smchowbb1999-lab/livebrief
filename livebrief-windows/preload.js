const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("liveBrief", {
  listSources: () => ipcRenderer.invoke("capture:list-sources"),
  selectSource: (sourceId) => ipcRenderer.invoke("capture:select-source", sourceId),
  transcribeGemini: (payload) => ipcRenderer.invoke("api:gemini-transcribe", payload),
  summarizeGemini: (payload) => ipcRenderer.invoke("api:gemini-summarize", payload),
  summarizeDeepSeek: (payload) => ipcRenderer.invoke("api:deepseek-summarize", payload),
  saveRecording: (payload) => ipcRenderer.invoke("recording:save", payload)
});
