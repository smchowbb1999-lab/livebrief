const els = {
  navButtons: document.querySelectorAll(".nav-button"),
  views: document.querySelectorAll(".view"),
  captureMode: document.querySelector("#captureMode"),
  desktopSource: document.querySelector("#desktopSource"),
  refreshSourcesBtn: document.querySelector("#refreshSourcesBtn"),
  startBtn: document.querySelector("#startBtn"),
  stopBtn: document.querySelector("#stopBtn"),
  saveRecording: document.querySelector("#saveRecording"),
  importBtn: document.querySelector("#importBtn"),
  audioFileInput: document.querySelector("#audioFileInput"),
  copyBtn: document.querySelector("#copyBtn"),
  sessionTitle: document.querySelector("#sessionTitle"),
  statusText: document.querySelector("#statusText"),
  statusBadge: document.querySelector("#statusBadge"),
  modeMetric: document.querySelector("#modeMetric"),
  segmentsMetric: document.querySelector("#segmentsMetric"),
  chunkMetric: document.querySelector("#chunkMetric"),
  recordingMetric: document.querySelector("#recordingMetric"),
  summaryBox: document.querySelector("#summaryBox"),
  transcriptBox: document.querySelector("#transcriptBox"),
  geminiKey: document.querySelector("#geminiKey"),
  deepSeekKey: document.querySelector("#deepSeekKey"),
  transcriptModel: document.querySelector("#transcriptModel"),
  summaryProvider: document.querySelector("#summaryProvider"),
  summaryModel: document.querySelector("#summaryModel"),
  outputLanguage: document.querySelector("#outputLanguage"),
  chunkSeconds: document.querySelector("#chunkSeconds"),
  summaryEvery: document.querySelector("#summaryEvery"),
  saveSettingsBtn: document.querySelector("#saveSettingsBtn"),
  notesBox: document.querySelector("#notesBox")
};

const state = {
  status: "idle",
  transcript: [],
  summary: "",
  recorders: [],
  streams: [],
  recordingBlobs: new Map(),
  chunkNumbers: new Map(),
  processingChain: Promise.resolve(),
  savedRecordings: [],
  notes: loadJSON("livebrief.windows.notes", [])
};

init();

async function init() {
  restoreSettings();
  bindEvents();
  renderAll();
  await refreshSources();
}

function bindEvents() {
  els.navButtons.forEach((button) => {
    button.addEventListener("click", () => showView(button.dataset.view));
  });

  els.captureMode.addEventListener("change", () => {
    saveSettings();
    updateModeUI();
  });
  els.desktopSource.addEventListener("change", () => {
    window.liveBrief.selectSource(els.desktopSource.value);
  });
  els.refreshSourcesBtn.addEventListener("click", refreshSources);
  els.startBtn.addEventListener("click", startCapture);
  els.stopBtn.addEventListener("click", stopCapture);
  els.importBtn.addEventListener("click", () => els.audioFileInput.click());
  els.audioFileInput.addEventListener("change", importAudio);
  els.copyBtn.addEventListener("click", copyMarkdown);
  els.saveSettingsBtn.addEventListener("click", () => {
    saveSettings();
    setStatus("Settings saved.", "idle");
  });
  els.summaryProvider.addEventListener("change", () => {
    if (els.summaryProvider.value === "deepseek") els.summaryModel.value = "deepseek-v4-flash";
    if (els.summaryProvider.value === "gemini") els.summaryModel.value = "gemini-3-flash-lite";
    saveSettings();
  });

  [
    els.geminiKey,
    els.deepSeekKey,
    els.transcriptModel,
    els.summaryModel,
    els.outputLanguage,
    els.chunkSeconds,
    els.summaryEvery,
    els.saveRecording
  ].forEach((element) => element.addEventListener("change", saveSettings));
}

function showView(viewName) {
  els.navButtons.forEach((button) => button.classList.toggle("active", button.dataset.view === viewName));
  els.views.forEach((view) => view.classList.toggle("active", view.id === `${viewName}View`));
  if (viewName === "notes") renderNotes();
}

async function refreshSources() {
  try {
    const sources = await window.liveBrief.listSources();
    els.desktopSource.innerHTML = "";
    for (const source of sources) {
      const option = document.createElement("option");
      option.value = source.id;
      option.textContent = source.name;
      els.desktopSource.appendChild(option);
    }
    if (els.desktopSource.value) await window.liveBrief.selectSource(els.desktopSource.value);
    updateModeUI();
  } catch (error) {
    setStatus(error.message, "error");
  }
}

async function startCapture() {
  if (!settings().geminiKey) {
    showView("settings");
    setStatus("Add a Google AI Studio key for Gemini transcription.", "error");
    return;
  }

  resetSession();
  setStatus("Starting capture...", "processing");
  setControls(true);

  try {
    const mode = els.captureMode.value;
    if (mode === "system" || mode === "conference") {
      await startSystemAudio();
    }
    if (mode === "microphone" || mode === "conference") {
      await startMicrophone();
    }

    setStatus(statusMessageForMode(mode), "recording");
  } catch (error) {
    await stopEverything();
    setControls(false);
    setStatus(error.message, "error");
  }
}

async function startSystemAudio() {
  window.liveBrief.selectSource(els.desktopSource.value);
  const displayStream = await navigator.mediaDevices.getDisplayMedia({
    video: true,
    audio: true
  });
  state.streams.push(displayStream);

  const audioTracks = displayStream.getAudioTracks();
  if (!audioTracks.length) {
    throw new Error("No system audio track was captured. On Windows, choose a source that can share audio.");
  }

  const audioStream = new MediaStream(audioTracks);
  startRecorder(audioStream, "System");
}

async function startMicrophone() {
  const micStream = await navigator.mediaDevices.getUserMedia({
    audio: {
      echoCancellation: true,
      noiseSuppression: true,
      autoGainControl: true
    },
    video: false
  });
  state.streams.push(micStream);
  startRecorder(micStream, "Mic");
}

function startRecorder(stream, source) {
  const mimeType = preferredMimeType();
  const recorder = new MediaRecorder(stream, mimeType ? { mimeType } : undefined);
  const stopPromise = new Promise((resolve) => {
    recorder.addEventListener("stop", resolve, { once: true });
  });

  state.recordingBlobs.set(source, []);
  state.chunkNumbers.set(source, 0);
  recorder.addEventListener("dataavailable", (event) => {
    if (!event.data || event.data.size === 0) return;
    if (els.saveRecording.checked) state.recordingBlobs.get(source).push(event.data);
    enqueueChunk(event.data, source);
  });

  recorder.start(clamp(Number(els.chunkSeconds.value || 30), 10, 90) * 1000);
  state.recorders.push({ recorder, stopPromise });
}

async function stopCapture() {
  setStatus("Stopping capture...", "processing");
  setControls(false, true);

  try {
    await stopEverything();
    await state.processingChain;
    await updateSummary(true);
    await saveRecordings();
    saveNote();
    setStatus(state.savedRecordings.length ? "Stopped. Notes and recordings are ready." : "Stopped. Notes are ready.", "idle");
  } catch (error) {
    setStatus(error.message, "error");
  } finally {
    setControls(false);
  }
}

async function stopEverything() {
  for (const { recorder } of state.recorders) {
    if (recorder.state !== "inactive") recorder.stop();
  }
  const stopPromises = state.recorders.map(({ stopPromise }) => stopPromise);
  state.streams.forEach((stream) => stream.getTracks().forEach((track) => track.stop()));
  await Promise.allSettled(stopPromises);
  state.recorders = [];
  state.streams = [];
}

function enqueueChunk(blob, source) {
  const number = (state.chunkNumbers.get(source) || 0) + 1;
  state.chunkNumbers.set(source, number);
  const startedAt = new Date();
  state.processingChain = state.processingChain.then(() => transcribeChunk(blob, source, number, startedAt));
}

async function transcribeChunk(blob, source, number, startedAt) {
  setStatus(`Transcribing ${source} chunk ${number}...`, "processing");
  try {
    const bytes = await blob.arrayBuffer();
    const text = await window.liveBrief.transcribeGemini({
      apiKey: settings().geminiKey,
      model: settings().transcriptModel,
      outputLanguage: settings().outputLanguage,
      mimeType: blob.type || "audio/webm",
      bytes
    });

    if (text.trim()) {
      state.transcript.push({ source, number, startedAt, text: text.trim() });
      state.transcript.sort((a, b) => a.startedAt - b.startedAt);
      renderTranscript();
      if (state.transcript.length % settings().summaryEvery === 0) await updateSummary(false);
      setStatus(`${source} chunk ${number} transcribed.`, state.recorders.length ? "recording" : "processing");
    } else {
      setStatus(`${source} chunk ${number} had no speech.`, state.recorders.length ? "recording" : "processing");
    }
  } catch (error) {
    setStatus(error.message, "error");
  }
}

async function importAudio() {
  const file = els.audioFileInput.files?.[0];
  if (!file) return;

  if (!settings().geminiKey) {
    showView("settings");
    setStatus("Add a Google AI Studio key for Gemini transcription.", "error");
    return;
  }

  resetSession(`Imported audio: ${file.name}`);
  setStatus("Transcribing imported audio...", "processing");
  try {
    const text = await window.liveBrief.transcribeGemini({
      apiKey: settings().geminiKey,
      model: settings().transcriptModel,
      outputLanguage: settings().outputLanguage,
      mimeType: file.type || mimeTypeFromName(file.name),
      bytes: await file.arrayBuffer()
    });
    if (text.trim()) {
      state.transcript = [{ source: "Import", number: 1, startedAt: new Date(), text: text.trim() }];
      renderTranscript();
      await updateSummary(true);
      saveNote();
    }
    setStatus("Imported audio notes are ready.", "idle");
  } catch (error) {
    setStatus(error.message, "error");
  } finally {
    els.audioFileInput.value = "";
  }
}

async function updateSummary(force) {
  if (!force && !state.transcript.length) return;
  if (!state.transcript.length) return;

  const prompt = [
    `Output language: ${settings().outputLanguage}.`,
    "Create a concise rolling summary of this live desktop audio transcript.",
    "Use source labels to distinguish the user's microphone from system audio.",
    "Keep it current, merge repeated points, and do not invent facts not present in the transcript.",
    "Use these sections: Summary, Key points, Names/topics, What changed recently.",
    "",
    state.transcript
      .map((segment) => `[${formatTime(segment.startedAt)}] [${segment.source}] ${segment.text}`)
      .join("\n\n")
      .slice(-12000)
  ].join("\n");

  setStatus("Updating summary...", "processing");
  const provider = settings().summaryProvider;
  const apiKey = provider === "gemini" ? settings().geminiKey : settings().deepSeekKey;
  if (!apiKey) {
    setStatus(`Transcript updated. Add a ${provider === "gemini" ? "Google AI Studio" : "DeepSeek"} key to summarize.`, "idle");
    return;
  }

  state.summary = provider === "gemini"
    ? await window.liveBrief.summarizeGemini({ apiKey, model: settings().summaryModel, prompt })
    : await window.liveBrief.summarizeDeepSeek({ apiKey, model: settings().summaryModel, prompt });
  renderSummary();
}

async function saveRecordings() {
  state.savedRecordings = [];
  if (!els.saveRecording.checked) return;

  for (const [source, blobs] of state.recordingBlobs.entries()) {
    if (!blobs.length) continue;
    const merged = new Blob(blobs, { type: blobs[0].type || "audio/webm" });
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    const path = await window.liveBrief.saveRecording({
      fileName: `LiveBrief ${source} ${stamp}.webm`,
      bytes: await merged.arrayBuffer()
    });
    state.savedRecordings.push(path);
  }
}

function resetSession(title = sourceNameForMode(els.captureMode.value)) {
  state.transcript = [];
  state.summary = "";
  state.recorders = [];
  state.streams = [];
  state.recordingBlobs = new Map();
  state.chunkNumbers = new Map();
  state.processingChain = Promise.resolve();
  state.savedRecordings = [];
  els.sessionTitle.textContent = title;
  renderAll();
}

function saveNote() {
  if (!state.transcript.length && !state.summary && !state.savedRecordings.length) return;
  const note = {
    id: crypto.randomUUID(),
    title: `${els.sessionTitle.textContent} - ${new Date().toLocaleString()}`,
    createdAt: new Date().toISOString(),
    summary: state.summary,
    transcript: state.transcript,
    recordings: state.savedRecordings
  };
  state.notes.unshift(note);
  state.notes = state.notes.slice(0, 30);
  localStorage.setItem("livebrief.windows.notes", JSON.stringify(state.notes));
}

function copyMarkdown() {
  navigator.clipboard.writeText(markdownText());
  setStatus("Markdown copied.", state.status);
}

function markdownText() {
  const transcript = state.transcript
    .map((segment) => `[${formatTime(segment.startedAt)}] [${segment.source}] ${segment.text}`)
    .join("\n\n");
  const recordings = state.savedRecordings.length ? state.savedRecordings.map((item) => `- ${item}`).join("\n") : "Not saved";
  return [
    `# ${els.sessionTitle.textContent}`,
    "",
    `Created: ${new Date().toLocaleString()}`,
    "",
    "## Recordings",
    "",
    recordings,
    "",
    "## Rolling Summary",
    "",
    state.summary || "No summary generated.",
    "",
    "## Transcript",
    "",
    transcript || "No transcript captured."
  ].join("\n");
}

function renderAll() {
  updateModeUI();
  renderSummary();
  renderTranscript();
  renderNotes();
}

function renderSummary() {
  els.summaryBox.textContent = state.summary || "No summary yet.";
  els.summaryBox.classList.toggle("muted", !state.summary);
}

function renderTranscript() {
  els.segmentsMetric.textContent = String(state.transcript.length);
  els.copyBtn.disabled = !state.transcript.length && !state.summary;

  if (!state.transcript.length) {
    els.transcriptBox.textContent = "No transcript yet.";
    els.transcriptBox.classList.add("muted");
    return;
  }

  els.transcriptBox.classList.remove("muted");
  els.transcriptBox.innerHTML = "";
  for (const segment of state.transcript) {
    const row = document.createElement("div");
    row.className = "segment";
    const meta = document.createElement("div");
    meta.className = "segment-meta";
    meta.textContent = `${formatTime(segment.startedAt)} - ${segment.source} chunk ${segment.number}`;
    const body = document.createElement("div");
    body.textContent = segment.text;
    row.append(meta, body);
    els.transcriptBox.appendChild(row);
  }
}

function renderNotes() {
  if (!state.notes.length) {
    els.notesBox.textContent = "No saved sessions yet.";
    els.notesBox.classList.add("muted");
    return;
  }

  els.notesBox.classList.remove("muted");
  els.notesBox.innerHTML = "";
  for (const note of state.notes) {
    const row = document.createElement("div");
    row.className = "segment";
    const meta = document.createElement("div");
    meta.className = "segment-meta";
    meta.textContent = `${new Date(note.createdAt).toLocaleString()} - ${note.transcript.length} segments`;
    const title = document.createElement("strong");
    title.textContent = note.title;
    const summary = document.createElement("div");
    summary.textContent = note.summary || "No summary generated.";
    row.append(meta, title, summary);
    els.notesBox.appendChild(row);
  }
}

function updateModeUI() {
  const mode = els.captureMode.value;
  const needsSource = mode === "system" || mode === "conference";
  els.desktopSource.hidden = !needsSource;
  els.refreshSourcesBtn.hidden = !needsSource;
  els.modeMetric.textContent = modeTitle(mode);
  els.chunkMetric.textContent = `${clamp(Number(els.chunkSeconds.value || 30), 10, 90)}s`;
  els.recordingMetric.textContent = els.saveRecording.checked ? "On" : "Off";
  if (!state.transcript.length && state.status === "idle") els.sessionTitle.textContent = sourceNameForMode(mode);
}

function setStatus(message, status) {
  state.status = status;
  els.statusText.textContent = message;
  els.statusBadge.textContent = status === "recording" ? "Capturing" : status === "processing" ? "Processing" : status === "error" ? "Error" : "Idle";
  els.statusBadge.className = `badge ${status}`;
}

function setControls(isRecording, isStopping = false) {
  els.startBtn.disabled = isRecording || isStopping;
  els.stopBtn.disabled = !isRecording || isStopping;
  els.importBtn.disabled = isRecording || isStopping;
  els.captureMode.disabled = isRecording || isStopping;
  els.desktopSource.disabled = isRecording || isStopping;
  els.refreshSourcesBtn.disabled = isRecording || isStopping;
}

function settings() {
  return {
    geminiKey: els.geminiKey.value.trim(),
    deepSeekKey: els.deepSeekKey.value.trim(),
    transcriptModel: els.transcriptModel.value.trim() || "gemini-3-flash-lite",
    summaryProvider: els.summaryProvider.value,
    summaryModel: els.summaryModel.value.trim() || (els.summaryProvider.value === "deepseek" ? "deepseek-v4-flash" : "gemini-3-flash-lite"),
    outputLanguage: els.outputLanguage.value,
    chunkSeconds: clamp(Number(els.chunkSeconds.value || 30), 10, 90),
    summaryEvery: clamp(Number(els.summaryEvery.value || 2), 1, 8)
  };
}

function saveSettings() {
  const data = {
    captureMode: els.captureMode.value,
    saveRecording: els.saveRecording.checked,
    geminiKey: els.geminiKey.value,
    deepSeekKey: els.deepSeekKey.value,
    transcriptModel: els.transcriptModel.value,
    summaryProvider: els.summaryProvider.value,
    summaryModel: els.summaryModel.value,
    outputLanguage: els.outputLanguage.value,
    chunkSeconds: els.chunkSeconds.value,
    summaryEvery: els.summaryEvery.value
  };
  localStorage.setItem("livebrief.windows.settings", JSON.stringify(data));
  updateModeUI();
}

function restoreSettings() {
  const data = loadJSON("livebrief.windows.settings", {});
  if (data.captureMode) els.captureMode.value = data.captureMode;
  if (typeof data.saveRecording === "boolean") els.saveRecording.checked = data.saveRecording;
  if (data.geminiKey) els.geminiKey.value = data.geminiKey;
  if (data.deepSeekKey) els.deepSeekKey.value = data.deepSeekKey;
  if (data.transcriptModel) els.transcriptModel.value = data.transcriptModel;
  if (data.summaryProvider) els.summaryProvider.value = data.summaryProvider;
  if (data.summaryModel) els.summaryModel.value = data.summaryModel;
  if (data.outputLanguage) els.outputLanguage.value = data.outputLanguage;
  if (data.chunkSeconds) els.chunkSeconds.value = data.chunkSeconds;
  if (data.summaryEvery) els.summaryEvery.value = data.summaryEvery;
}

function loadJSON(key, fallback) {
  try {
    return JSON.parse(localStorage.getItem(key)) || fallback;
  } catch {
    return fallback;
  }
}

function preferredMimeType() {
  const candidates = [
    "audio/webm;codecs=opus",
    "audio/webm",
    "audio/mp4"
  ];
  return candidates.find((type) => MediaRecorder.isTypeSupported(type)) || "";
}

function mimeTypeFromName(name) {
  const lower = name.toLowerCase();
  if (lower.endsWith(".mp3")) return "audio/mpeg";
  if (lower.endsWith(".wav")) return "audio/wav";
  if (lower.endsWith(".m4a") || lower.endsWith(".mp4")) return "audio/mp4";
  if (lower.endsWith(".webm")) return "audio/webm";
  if (lower.endsWith(".flac")) return "audio/flac";
  return "audio/webm";
}

function modeTitle(mode) {
  if (mode === "system") return "System Audio";
  if (mode === "microphone") return "Microphone";
  return "Conference";
}

function sourceNameForMode(mode) {
  if (mode === "system") return "System audio";
  if (mode === "microphone") return "Microphone";
  return "Conference";
}

function statusMessageForMode(mode) {
  if (mode === "system") return "Capturing system audio.";
  if (mode === "microphone") return "Capturing microphone audio.";
  return "Capturing system audio and microphone audio.";
}

function formatTime(value) {
  return new Date(value).toLocaleTimeString();
}

function clamp(value, min, max) {
  return Math.min(max, Math.max(min, Number.isFinite(value) ? value : min));
}
