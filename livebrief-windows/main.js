const { app, BrowserWindow, ipcMain, desktopCapturer, session } = require("electron");
const path = require("path");
const fs = require("fs/promises");

let selectedDesktopSourceId = null;

function createWindow() {
  const win = new BrowserWindow({
    width: 1200,
    height: 780,
    minWidth: 980,
    minHeight: 640,
    title: "LiveBrief Windows",
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true,
      nodeIntegration: false
    }
  });

  win.loadFile(path.join(__dirname, "src", "index.html"));
}

app.whenReady().then(() => {
  app.setAppUserModelId("com.skyli.livebrief.windows");
  session.defaultSession.setDisplayMediaRequestHandler(async (_request, callback) => {
    const sources = await desktopCapturer.getSources({ types: ["screen", "window"] });
    const selectedSource = sources.find((source) => source.id === selectedDesktopSourceId) || sources[0];
    callback({
      video: selectedSource,
      audio: process.platform === "win32" ? "loopback" : undefined
    });
  });
  createWindow();

  app.on("activate", () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on("window-all-closed", () => {
  if (process.platform !== "darwin") app.quit();
});

ipcMain.handle("api:gemini-transcribe", async (_event, payload) => {
  const { apiKey, model, mimeType, bytes, outputLanguage } = payload;
  assertPresent(apiKey, "Add a Google AI Studio key for Gemini transcription.");
  const base64Audio = Buffer.from(bytes).toString("base64");
  const prompt = [
    "Transcribe this desktop audio chunk.",
    "Return only the spoken words, with no markdown and no explanation.",
    "The speech may include Cantonese, Mandarin, English, meetings, lectures, livestreams, podcasts, and place names.",
    outputLanguage === "English"
      ? "Keep the transcript in the original spoken language unless the audio is English."
      : "Use Traditional Chinese characters for Chinese speech when possible."
  ].join(" ");

  const data = await geminiGenerateContent({
    apiKey,
    model: model || "gemini-3-flash-lite",
    parts: [
      { text: prompt },
      { inline_data: { mime_type: mimeType || "audio/webm", data: base64Audio } }
    ],
    temperature: 0.1
  });

  return extractGeminiText(data).trim();
});

ipcMain.handle("capture:list-sources", async () => {
  const sources = await desktopCapturer.getSources({ types: ["screen", "window"] });
  return sources.map((source) => ({ id: source.id, name: source.name }));
});

ipcMain.handle("capture:select-source", async (_event, sourceId) => {
  selectedDesktopSourceId = sourceId || null;
  return true;
});

ipcMain.handle("api:gemini-summarize", async (_event, payload) => {
  const { apiKey, model, prompt } = payload;
  assertPresent(apiKey, "Add a Google AI Studio key for Gemini summaries.");
  const data = await geminiGenerateContent({
    apiKey,
    model: model || "gemini-3-flash-lite",
    parts: [{ text: prompt }],
    temperature: 0.2
  });
  return extractGeminiText(data).trim();
});

ipcMain.handle("api:deepseek-summarize", async (_event, payload) => {
  const { apiKey, model, prompt } = payload;
  assertPresent(apiKey, "Add a DeepSeek key for DeepSeek summaries.");

  const response = await fetch("https://api.deepseek.com/chat/completions", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${apiKey}`
    },
    body: JSON.stringify({
      model: model || "deepseek-v4-flash",
      messages: [
        {
          role: "system",
          content: "You summarize live meeting and desktop audio transcripts accurately and concisely. Do not invent facts."
        },
        { role: "user", content: prompt }
      ],
      temperature: 0.2
    })
  });

  if (!response.ok) {
    throw new Error(await apiError(response, "DeepSeek summary request failed"));
  }

  const data = await response.json();
  return (data.choices?.[0]?.message?.content || "").trim();
});

ipcMain.handle("recording:save", async (_event, payload) => {
  const { fileName, bytes } = payload;
  const folder = path.join(app.getPath("documents"), "LiveBrief Recordings");
  await fs.mkdir(folder, { recursive: true });
  const safeName = sanitizeFileName(fileName || `LiveBrief Recording ${Date.now()}.webm`);
  const outputPath = await uniquePath(path.join(folder, safeName));
  await fs.writeFile(outputPath, Buffer.from(bytes));
  return outputPath;
});

async function geminiGenerateContent({ apiKey, model, parts, temperature }) {
  const safeModel = encodeURIComponent(model || "gemini-3-flash-lite");
  const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${safeModel}:generateContent`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": apiKey
    },
    body: JSON.stringify({
      contents: [{ role: "user", parts }],
      generationConfig: { temperature }
    })
  });

  if (!response.ok) {
    throw new Error(await apiError(response, "Gemini request failed"));
  }

  return response.json();
}

function extractGeminiText(data) {
  return data.candidates?.[0]?.content?.parts
    ?.map((part) => part.text || "")
    .filter(Boolean)
    .join("\n") || "";
}

async function apiError(response, fallback) {
  try {
    const data = await response.json();
    return data.error?.message || `${fallback} with HTTP ${response.status}.`;
  } catch {
    return `${fallback} with HTTP ${response.status}.`;
  }
}

function assertPresent(value, message) {
  if (!String(value || "").trim()) throw new Error(message);
}

function sanitizeFileName(value) {
  return value.replace(/[<>:"/\\|?*\x00-\x1f]/g, "_").slice(0, 160);
}

async function uniquePath(candidate) {
  const parsed = path.parse(candidate);
  let current = candidate;
  let copy = 2;
  while (true) {
    try {
      await fs.access(current);
      current = path.join(parsed.dir, `${parsed.name} ${copy}${parsed.ext}`);
      copy += 1;
    } catch {
      return current;
    }
  }
}
