const els = {
  transcriptProvider: document.querySelector("#transcriptProvider"),
  transcribeApiKey: document.querySelector("#transcribeApiKey"),
  transcribeModel: document.querySelector("#transcribeModel"),
  summaryProvider: document.querySelector("#summaryProvider"),
  summaryApiKey: document.querySelector("#summaryApiKey"),
  summaryModel: document.querySelector("#summaryModel"),
  sourceLanguage: document.querySelector("#sourceLanguage"),
  outputLanguage: document.querySelector("#outputLanguage"),
  chunkSeconds: document.querySelector("#chunkSeconds"),
  summaryEvery: document.querySelector("#summaryEvery"),
  keepAudio: document.querySelector("#keepAudio"),
  startBtn: document.querySelector("#startBtn"),
  stopBtn: document.querySelector("#stopBtn"),
  enableAudioBtn: document.querySelector("#enableAudioBtn"),
  saveBtn: document.querySelector("#saveBtn"),
  copySummaryBtn: document.querySelector("#copySummaryBtn"),
  copyTranscriptBtn: document.querySelector("#copyTranscriptBtn"),
  downloadBtn: document.querySelector("#downloadBtn"),
  statePill: document.querySelector("#statePill"),
  statusLine: document.querySelector("#statusLine"),
  statsLine: document.querySelector("#statsLine"),
  tabTitle: document.querySelector("#tabTitle"),
  summaryBox: document.querySelector("#summaryBox"),
  transcriptList: document.querySelector("#transcriptList")
};

const STORAGE_KEYS = [
  "transcriptProvider",
  "transcribeApiKey",
  "transcribeModel",
  "summaryProvider",
  "summaryApiKey",
  "summaryModel",
  "sourceLanguage",
  "outputLanguage",
  "chunkSeconds",
  "summaryEvery",
  "keepAudio"
];

const PENDING_CAPTURE_KEY = "pendingCapture";
const CAPTURE_TOKEN_TTL_MS = 9000;

const state = {
  running: false,
  stream: null,
  recorder: null,
  stopTimer: null,
  captionTimer: null,
  lastCaptionText: "",
  audioContext: null,
  audioSource: null,
  activeTab: null,
  segmentNumber: 0,
  completedSegments: 0,
  transcript: [],
  summary: "",
  workQueue: Promise.resolve(),
  summaryInFlight: false
};

init();

async function init() {
  await loadSettings();
  setTranscriptProviderDefaults();
  setProviderDefaults();
  updateStartButtonLabel();
  await refreshActiveTab();
  bindEvents();
  bindRuntimeMessages();
  setUiState("Idle", "idle");
  setStatus("Ready.", "0 transcript segments");
  await consumePendingCapture();
}

function bindEvents() {
  els.saveBtn.addEventListener("click", saveSettings);
  els.startBtn.addEventListener("click", startCapture);
  els.stopBtn.addEventListener("click", stopCapture);
  els.enableAudioBtn.addEventListener("click", () => resumeCapturedAudio());
  els.transcriptProvider.addEventListener("change", setTranscriptProviderDefaults);
  els.summaryProvider.addEventListener("change", setProviderDefaults);
  els.copySummaryBtn.addEventListener("click", () => copyText(state.summary || els.summaryBox.textContent));
  els.copyTranscriptBtn.addEventListener("click", () => copyText(formatTranscript()));
  els.downloadBtn.addEventListener("click", downloadMarkdown);
}

function bindRuntimeMessages() {
  chrome.runtime.onMessage.addListener((message) => {
    if (message?.type === "LIVEBRIEF_CAPTURE_READY") {
      handleCaptureGrant(message.capture);
    }
    if (message?.type === "LIVEBRIEF_CAPTURE_ERROR") {
      handleCaptureGrant(message.capture);
    }
  });
}

async function loadSettings() {
  const values = await chrome.storage.local.get(STORAGE_KEYS);
  for (const key of STORAGE_KEYS) {
    if (typeof values[key] === "undefined") continue;
    const el = els[key];
    if (!el) continue;
    if (el.type === "checkbox") el.checked = Boolean(values[key]);
    else el.value = values[key];
  }
}

async function saveSettings() {
  await chrome.storage.local.set(readSettings());
  setStatus("Settings saved.", statsText());
}

function readSettings() {
  const summaryProvider = els.summaryProvider.value;
  const transcriptProvider = els.transcriptProvider.value;
  return {
    transcriptProvider,
    transcribeApiKey: els.transcribeApiKey.value.trim(),
    transcribeModel: els.transcribeModel.value.trim() || (transcriptProvider === "gemini" ? "gemini-2.5-flash" : "gpt-4o-mini-transcribe"),
    summaryProvider,
    summaryApiKey: els.summaryApiKey.value.trim(),
    summaryModel: els.summaryModel.value.trim() || defaultSummaryModel(summaryProvider),
    sourceLanguage: els.sourceLanguage.value,
    outputLanguage: els.outputLanguage.value,
    chunkSeconds: clamp(Number(els.chunkSeconds.value || 18), 6, 60),
    summaryEvery: clamp(Number(els.summaryEvery.value || 2), 1, 10),
    keepAudio: els.keepAudio.checked
  };
}

function setTranscriptProviderDefaults() {
  if (els.transcriptProvider.value === "gemini" && (!els.transcribeModel.value || els.transcribeModel.value === "gpt-4o-mini-transcribe")) {
    els.transcribeModel.value = "gemini-2.5-flash";
  }
  if (els.transcriptProvider.value === "openai" && (!els.transcribeModel.value || els.transcribeModel.value === "gemini-2.5-flash")) {
    els.transcribeModel.value = "gpt-4o-mini-transcribe";
  }
  updateStartButtonLabel();
}

function updateStartButtonLabel() {
  els.startBtn.textContent = els.transcriptProvider.value === "captions" ? "Start" : "Prepare";
}

function setProviderDefaults() {
  if (els.summaryProvider.value === "deepseek" && (!els.summaryModel.value || els.summaryModel.value === "gpt-5-mini")) {
    els.summaryModel.value = "deepseek-v4-flash";
  }
  if (els.summaryProvider.value === "gemini" && (!els.summaryModel.value || els.summaryModel.value === "deepseek-v4-flash" || els.summaryModel.value === "gpt-5-mini")) {
    els.summaryModel.value = "gemini-2.5-flash";
  }
  if (els.summaryProvider.value === "openai" && (!els.summaryModel.value || els.summaryModel.value === "deepseek-v4-flash" || els.summaryModel.value === "gemini-2.5-flash")) {
    els.summaryModel.value = "gpt-5-mini";
  }
}

function defaultSummaryModel(provider) {
  if (provider === "deepseek") return "deepseek-v4-flash";
  if (provider === "gemini") return "gemini-2.5-flash";
  return "gpt-5-mini";
}

function isCapturablePage(tab) {
  if (!tab?.url) return false;
  return tab.url.startsWith("http://") || tab.url.startsWith("https://");
}

function isYouTubeTab(tab) {
  if (!tab?.url) return false;
  try {
    const url = new URL(tab.url);
    return url.hostname.includes("youtube.com") && url.pathname === "/watch";
  } catch {
    return false;
  }
}

async function refreshActiveTab() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  state.activeTab = tab || null;

  if (!tab?.url) {
    els.tabTitle.textContent = "No active tab found";
    return;
  }

  els.tabTitle.textContent = isCapturablePage(tab) ? tab.title || tab.url : "Open a normal website tab with audio";
}

async function startCapture() {
  await refreshActiveTab();
  const settings = readSettings();

  if (settings.transcriptProvider !== "captions" && !settings.transcribeApiKey) {
    setUiState("Needs key", "error");
    setStatus(
      settings.transcriptProvider === "gemini"
        ? "Paste your Google AI Studio API key for Gemini audio transcription."
        : "Paste an OpenAI platform API key. ChatGPT Plus is separate from API access.",
      statsText()
    );
    els.transcribeApiKey.focus();
    return;
  }

  if (!isCapturablePage(state.activeTab)) {
    setUiState("Wrong tab", "error");
    setStatus("Select a normal website tab with audio, then click the LiveBrief toolbar icon.", statsText());
    return;
  }

  await saveSettings();
  resetSession();

  if (settings.transcriptProvider === "captions") {
    if (!isYouTubeTab(state.activeTab)) {
      setUiState("YouTube only", "error");
      setStatus("YouTube captions mode only works on YouTube video pages. Use Gemini audio for other websites.", statsText());
      return;
    }
    await startCaptionCapture();
    return;
  }

  setUiState("Grant needed", "error");
  setStatus("Settings saved. Now click the LiveBrief toolbar icon once to grant Chrome audio capture access.", statsText());
}

async function startCaptionCapture() {
  setUiState("Starting", "live");
  setStatus("Trying to read YouTube captions from the active tab...", statsText());

  try {
    await chrome.scripting.executeScript({
      target: { tabId: state.activeTab.id },
      func: enableYouTubeCaptions
    });
  } catch (error) {
    setUiState("Error", "error");
    setStatus(`Could not access the YouTube tab: ${error.message}`, statsText());
    return;
  }

  state.running = true;
  els.startBtn.disabled = true;
  els.stopBtn.disabled = false;
  setUiState("Captions", "live");
  setStatus("Watching YouTube captions. If none appear, switch to Gemini audio transcription.", statsText());

  state.captionTimer = window.setInterval(readCaptionSegment, 1200);
  await readCaptionSegment();
}

async function readCaptionSegment() {
  if (!state.running || !state.activeTab?.id) return;

  try {
    const [result] = await chrome.scripting.executeScript({
      target: { tabId: state.activeTab.id },
      func: readVisibleYouTubeCaptions
    });
    const text = (result?.result?.text || "").trim();
    const normalized = text.replace(/\s+/g, " ");

    if (!normalized || normalized === state.lastCaptionText) return;

    state.lastCaptionText = normalized;
    const entry = {
      number: ++state.segmentNumber,
      time: new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit" }),
      text: normalized
    };
    state.transcript.push(entry);
    appendTranscript(entry);
    maybeSummarize();
    setStatus("Caption segment captured.", statsText());
  } catch (error) {
    setStatus(`Caption read failed: ${error.message}`, statsText());
  }
}

async function consumePendingCapture() {
  const values = await chrome.storage.session.get(PENDING_CAPTURE_KEY);
  if (!values[PENDING_CAPTURE_KEY]) return;

  await chrome.storage.session.remove(PENDING_CAPTURE_KEY);
  await handleCaptureGrant(values[PENDING_CAPTURE_KEY]);
}

async function handleCaptureGrant(capture) {
  if (!capture) return;
  if (capture.error) {
    setUiState("Capture error", "error");
    setStatus(explainCaptureError(new Error(capture.error)), statsText());
    return;
  }

  if (!capture.streamId) return;
  if (Date.now() - capture.createdAt > CAPTURE_TOKEN_TTL_MS) {
    setUiState("Grant expired", "error");
    setStatus("Chrome's capture token expired. Click the LiveBrief toolbar icon again while the audio tab is selected.", statsText());
    return;
  }

  await refreshActiveTab();
  if (capture.tab) {
    state.activeTab = capture.tab;
    els.tabTitle.textContent = capture.tab.title || capture.tab.url || "Captured tab";
  }

  const settings = readSettings();
  if (settings.transcriptProvider === "captions") return;

  if (!settings.transcribeApiKey) {
    setUiState("Needs key", "error");
    setStatus("Chrome granted capture access. Add your Google AI Studio key, then click the LiveBrief toolbar icon again.", statsText());
    els.transcribeApiKey.focus();
    return;
  }

  await saveSettings();
  resetSession();
  startAudioCapture(settings, capture.streamId);
}

function startAudioCapture(settings, streamId) {
  setUiState("Starting", "live");
  setStatus("Requesting tab audio capture...", statsText());

  getTargetTabAudioStream(streamId)
    .then((stream) => {
      if (!stream) throw new Error("Chrome did not return an audio stream.");

      state.stream = stream;
      state.running = true;
      els.startBtn.disabled = true;
      els.stopBtn.disabled = false;
      setUiState("Live", "live");
      setStatus("Capturing audio. If you cannot hear it, click Sound.", statsText());

      if (settings.keepAudio) preserveAudioPlayback(stream);
      startNextSegment();
    })
    .catch((error) => {
      console.error(error);
      setUiState("Needs grant", "error");
      setStatus(explainCaptureError(error), statsText());
    });
}

async function getTargetTabAudioStream(streamId) {
  return navigator.mediaDevices.getUserMedia({
    audio: {
      mandatory: {
        chromeMediaSource: "tab",
        chromeMediaSourceId: streamId
      }
    },
    video: false
  });
}

function explainCaptureError(error) {
  const message = error?.message || String(error);
  if (message.includes("not been invoked") || message.includes("activeTab")) {
    return "Chrome has not granted capture access for this tab. Select the audio tab and click the LiveBrief toolbar icon once.";
  }
  if (message.includes("Permission denied")) {
    return "Chrome denied tab audio capture. Select the audio tab and click the LiveBrief toolbar icon once.";
  }
  return message;
}

function resetSession() {
  state.segmentNumber = 0;
  state.completedSegments = 0;
  state.transcript = [];
  state.summary = "";
  state.workQueue = Promise.resolve();
  state.summaryInFlight = false;
  state.lastCaptionText = "";
  els.transcriptList.textContent = "";
  els.summaryBox.textContent = "Listening...";
}

function preserveAudioPlayback(stream) {
  try {
    state.audioContext = new AudioContext();
    state.audioSource = state.audioContext.createMediaStreamSource(stream);
    state.audioSource.connect(state.audioContext.destination);
    els.enableAudioBtn.disabled = false;
    resumeCapturedAudio({ quiet: true });
  } catch (error) {
    console.warn("Audio playback could not be preserved", error);
    els.enableAudioBtn.disabled = false;
    setStatus("Audio capture is running, but replay failed. Check tab mute and Mac output volume.", statsText());
  }
}

async function resumeCapturedAudio(options = {}) {
  if (!state.audioContext) {
    setStatus("No captured audio stream is active yet.", statsText());
    return;
  }

  try {
    await state.audioContext.resume();
    if (state.audioContext.state === "running") {
      if (!options.quiet) setStatus("Sound replay is on. Also make sure the tab and Mac volume are not muted.", statsText());
    } else {
      setStatus("Sound is still suspended. Click Sound once more and check the tab is unmuted.", statsText());
    }
  } catch (error) {
    console.warn("AudioContext resume failed", error);
    setStatus("Chrome blocked audio replay. Click Sound again after selecting the audio tab.", statsText());
  }
}

function startNextSegment() {
  if (!state.running || !state.stream) return;

  const mimeType = pickMimeType();
  const chunks = [];
  const settings = readSettings();
  const segmentNumber = ++state.segmentNumber;
  const startedAt = new Date();

  try {
    state.recorder = mimeType ? new MediaRecorder(state.stream, { mimeType }) : new MediaRecorder(state.stream);
  } catch (error) {
    setUiState("Error", "error");
    setStatus(`MediaRecorder failed: ${error.message}`, statsText());
    stopCapture();
    return;
  }

  state.recorder.addEventListener("dataavailable", (event) => {
    if (event.data?.size) chunks.push(event.data);
  });

  state.recorder.addEventListener("stop", () => {
    const blob = new Blob(chunks, { type: state.recorder.mimeType || "audio/webm" });
    if (state.running) window.setTimeout(startNextSegment, 80);

    if (blob.size < 1000) return;
    state.workQueue = state.workQueue
      .then(() => transcribeSegment(blob, segmentNumber, startedAt))
      .catch((error) => {
        console.error(error);
        setUiState("Error", "error");
        setStatus(error.message || "Transcription failed.", statsText());
      });
  });

  state.recorder.start();
  state.stopTimer = window.setTimeout(() => {
    if (state.recorder?.state === "recording") state.recorder.stop();
  }, settings.chunkSeconds * 1000);
}

async function transcribeSegment(blob, segmentNumber, startedAt) {
  const settings = readSettings();
  setStatus(`Transcribing chunk ${segmentNumber}...`, statsText());

  const text =
    settings.transcriptProvider === "gemini"
      ? await transcribeWithGemini(blob, settings)
      : await transcribeWithOpenAI(blob, segmentNumber, settings);

  state.completedSegments += 1;

  if (text) {
    const entry = {
      number: segmentNumber,
      time: startedAt.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit" }),
      text
    };
    state.transcript.push(entry);
    appendTranscript(entry);
    maybeSummarize();
  }

  setStatus(text ? `Chunk ${segmentNumber} transcribed.` : `Chunk ${segmentNumber} had no speech.`, statsText());
}

async function transcribeWithOpenAI(blob, segmentNumber, settings) {
  const form = new FormData();
  form.append("model", settings.transcribeModel);
  form.append("file", blob, `livebrief-${segmentNumber}.webm`);
  form.append("response_format", "json");
  form.append(
    "prompt",
    "You are transcribing audio from a Chrome tab. The speech may include Cantonese, Mandarin, English, public figures, politics, meetings, lectures, podcasts, and place names. Preserve meaning and names as accurately as possible."
  );
  if (settings.sourceLanguage) form.append("language", settings.sourceLanguage);

  const response = await fetch("https://api.openai.com/v1/audio/transcriptions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${settings.transcribeApiKey}`
    },
    body: form
  });

  if (!response.ok) throw await apiError(response, "Transcription request failed");

  const data = await response.json();
  return (data.text || "").trim();
}

async function transcribeWithGemini(blob, settings) {
  const base64Audio = await blobToBase64(blob);
  const prompt = [
    "Transcribe this Chrome tab audio chunk.",
    "Return only the spoken words, with no markdown and no explanation.",
    "The speech may include Cantonese, Mandarin, English, public figures, politics, meetings, lectures, podcasts, and place names.",
    settings.outputLanguage === "English" ? "Keep the transcript in the original spoken language unless the audio is English." : "Use Traditional Chinese characters for Chinese speech when possible."
  ].join(" ");

  const data = await callGeminiGenerateContent({
    apiKey: settings.transcribeApiKey,
    model: settings.transcribeModel,
    parts: [
      { text: prompt },
      {
        inline_data: {
          mime_type: blob.type || "audio/webm",
          data: base64Audio
        }
      }
    ]
  });

  return extractGeminiText(data).trim();
}

async function maybeSummarize() {
  const settings = readSettings();
  if (state.summaryInFlight) return;
  if (state.transcript.length % settings.summaryEvery !== 0) return;

  state.summaryInFlight = true;
  setStatus("Updating summary...", statsText());

  try {
    const transcriptText = formatTranscript({ tail: 12000 });
    const prompt = [
      `Output language: ${settings.outputLanguage}.`,
      "Create a concise rolling summary of this Chrome tab audio transcript.",
      "Keep it current, merge repeated points, and do not invent facts not present in the transcript.",
      "Use these sections: Summary, Key points, Names/topics, What changed recently.",
      "",
      transcriptText
    ].join("\n");

    state.summary = (await summarizeTranscript(prompt, settings)).trim();
    els.summaryBox.textContent = state.summary || "Summary response was empty.";
  } catch (error) {
    console.error(error);
    setStatus(error.message || "Summary failed.", statsText());
  } finally {
    state.summaryInFlight = false;
  }
}

async function summarizeTranscript(prompt, settings) {
  const apiKey = getSummaryApiKey(settings);
  if (!apiKey) {
    throw new Error(`Add a ${providerLabel(settings.summaryProvider)} API key to generate summaries.`);
  }

  if (settings.summaryProvider === "deepseek") return summarizeWithDeepSeek(prompt, settings, apiKey);
  if (settings.summaryProvider === "gemini") return summarizeWithGemini(prompt, settings, apiKey);
  return summarizeWithOpenAI(prompt, settings, apiKey);
}

function getSummaryApiKey(settings) {
  if (settings.summaryApiKey) return settings.summaryApiKey;
  if (settings.summaryProvider === settings.transcriptProvider) return settings.transcribeApiKey;
  return "";
}

async function summarizeWithDeepSeek(prompt, settings, apiKey) {
  const response = await fetch("https://api.deepseek.com/chat/completions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json"
    },
    body: JSON.stringify({
      model: settings.summaryModel || "deepseek-v4-flash",
      messages: [
        {
          role: "system",
          content: "You summarize livestream transcripts accurately and concisely. Do not invent facts."
        },
        { role: "user", content: prompt }
      ],
      temperature: 0.2
    })
  });

  if (!response.ok) throw await apiError(response, "DeepSeek summary request failed");

  const data = await response.json();
  return extractChatCompletionText(data);
}

async function summarizeWithGemini(prompt, settings, apiKey) {
  const data = await callGeminiGenerateContent({
    apiKey,
    model: settings.summaryModel || "gemini-2.5-flash",
    parts: [{ text: prompt }]
  });

  return extractGeminiText(data);
}

async function summarizeWithOpenAI(prompt, settings, apiKey) {
  const response = await fetch("https://api.openai.com/v1/responses", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json"
    },
    body: JSON.stringify({
      model: settings.summaryModel || "gpt-5-mini",
      input: prompt
    })
  });

  if (!response.ok) throw await apiError(response, "OpenAI summary request failed");

  const data = await response.json();
  return extractResponseText(data);
}

function stopCapture() {
  state.running = false;
  window.clearTimeout(state.stopTimer);
  window.clearInterval(state.captionTimer);

  if (state.recorder?.state === "recording") state.recorder.stop();
  if (state.stream) {
    for (const track of state.stream.getTracks()) track.stop();
  }
  if (state.audioSource) state.audioSource.disconnect();
  if (state.audioContext) state.audioContext.close();

  state.stream = null;
  state.recorder = null;
  state.captionTimer = null;
  state.audioSource = null;
  state.audioContext = null;
  els.startBtn.disabled = false;
  els.stopBtn.disabled = true;
  els.enableAudioBtn.disabled = true;
  setUiState("Stopped", "idle");
  setStatus("Stopped. You can copy or download the notes.", statsText());
}

function appendTranscript(entry) {
  const item = document.createElement("li");
  const time = document.createElement("span");
  const text = document.createElement("span");
  time.className = "time";
  time.textContent = `${entry.time} · chunk ${entry.number}`;
  text.textContent = entry.text;
  item.append(time, text);
  els.transcriptList.append(item);
  item.scrollIntoView({ block: "nearest" });
}

function formatTranscript(options = {}) {
  const all = state.transcript.map((entry) => `[${entry.time}] ${entry.text}`).join("\n\n");
  if (!options.tail || all.length <= options.tail) return all;
  return all.slice(-options.tail);
}

function downloadMarkdown() {
  const title = state.activeTab?.title || "Captured Chrome Audio";
  const body = [
    `# ${title}`,
    "",
    "## Rolling Summary",
    "",
    state.summary || "No summary generated.",
    "",
    "## Transcript",
    "",
    formatTranscript() || "No transcript captured."
  ].join("\n");

  const blob = new Blob([body], { type: "text/markdown;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement("a");
  anchor.href = url;
  anchor.download = `livebrief-${new Date().toISOString().slice(0, 19).replaceAll(":", "-")}.md`;
  anchor.click();
  URL.revokeObjectURL(url);
}

async function copyText(text) {
  await navigator.clipboard.writeText(text || "");
  setStatus("Copied.", statsText());
}

function setUiState(label, variant) {
  els.statePill.textContent = label;
  els.statePill.className = `pill ${variant}`;
}

function setStatus(line, stats) {
  els.statusLine.textContent = line;
  els.statsLine.textContent = stats;
}

function statsText() {
  return `${state.transcript.length} transcript segment${state.transcript.length === 1 ? "" : "s"}`;
}

function pickMimeType() {
  const candidates = ["audio/webm;codecs=opus", "audio/webm", "audio/mp4"];
  return candidates.find((type) => MediaRecorder.isTypeSupported(type)) || "";
}

function clamp(value, min, max) {
  if (Number.isNaN(value)) return min;
  return Math.min(max, Math.max(min, value));
}

function extractResponseText(data) {
  if (data.output_text) return data.output_text;
  const parts = [];
  for (const item of data.output || []) {
    for (const content of item.content || []) {
      if (content.text) parts.push(content.text);
      if (content.type === "output_text" && content.text) parts.push(content.text);
    }
  }
  return parts.join("\n");
}

function extractChatCompletionText(data) {
  return data.choices?.[0]?.message?.content || "";
}

function extractGeminiText(data) {
  const parts = data.candidates?.[0]?.content?.parts || [];
  return parts.map((part) => part.text || "").join("\n");
}

async function callGeminiGenerateContent({ apiKey, model, parts }) {
  const safeModel = encodeURIComponent(model || "gemini-2.5-flash");
  const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${safeModel}:generateContent`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": apiKey
    },
    body: JSON.stringify({
      contents: [
        {
          role: "user",
          parts
        }
      ],
      generationConfig: {
        temperature: 0.1
      }
    })
  });

  if (!response.ok) throw await apiError(response, "Gemini request failed");

  return response.json();
}

function blobToBase64(blob) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.addEventListener("load", () => {
      const result = String(reader.result || "");
      resolve(result.includes(",") ? result.split(",")[1] : result);
    });
    reader.addEventListener("error", () => reject(reader.error || new Error("Could not read audio chunk")));
    reader.readAsDataURL(blob);
  });
}

function providerLabel(provider) {
  if (provider === "deepseek") return "DeepSeek";
  if (provider === "gemini") return "Google AI Studio";
  return "OpenAI";
}

function enableYouTubeCaptions() {
  const button = document.querySelector(".ytp-subtitles-button");
  if (button && button.getAttribute("aria-pressed") !== "true") button.click();
}

function readVisibleYouTubeCaptions() {
  const text = Array.from(document.querySelectorAll(".ytp-caption-segment"))
    .map((node) => node.textContent.trim())
    .filter(Boolean)
    .join(" ")
    .replace(/\s+/g, " ")
    .trim();

  return { text };
}

async function apiError(response, fallback) {
  try {
    const data = await response.json();
    return new Error(data.error?.message || `${fallback}: HTTP ${response.status}`);
  } catch {
    return new Error(`${fallback}: HTTP ${response.status}`);
  }
}
