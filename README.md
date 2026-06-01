# LiveBrief

LiveBrief is a set of local-first tools for capturing permitted live audio, transcribing it, and turning the transcript into rolling Markdown notes.

The project currently includes:

- `livebrief-desktop`: a native macOS Swift app with system audio, microphone, conference, transcription, summarization, and local recording export support.
- `livebrief-windows`: an Electron app for Windows audio capture, transcription, summarization, and imported audio files.
- `livebrief-youtube-extension`: an unpacked Chrome extension that captures active-tab audio or YouTube captions and writes a rolling brief in the side panel.
- `livebrief-ios`: an iOS prototype for LiveBrief workflows.

Each app is designed around bring-your-own API keys. User keys are stored locally by the app or browser extension during local testing, and no hosted backend is included in this repository.

## Project Status

LiveBrief is an early prototype. It is useful for local testing and iteration, but it is not yet production hardened or packaged for app stores.

Before publishing this repository publicly, choose and add an open source license.

## Safety And Consent

Use LiveBrief only for audio you are allowed to record, transcribe, and summarize. LiveBrief is not a DRM bypass and does not attempt to extract hidden site data. Protected media, browser pages, or apps may block capture.

## Components

### macOS Desktop

See [`livebrief-desktop/README.md`](livebrief-desktop/README.md).

```bash
cd livebrief-desktop
./script/build_and_run.sh
```

### Windows Desktop

See [`livebrief-windows/README.md`](livebrief-windows/README.md).

```bash
cd livebrief-windows
npm install
npm start
```

### Chrome Extension

See [`livebrief-youtube-extension/README.md`](livebrief-youtube-extension/README.md).

Load the folder as an unpacked extension from `chrome://extensions`.

### iOS Prototype

Open `livebrief-ios/LiveBrief.xcodeproj` in Xcode.

## Applying To OpenAI Codex For Open Source

The application asks for a public GitHub repository URL and a short explanation of why the project is useful to open source maintainers or developers.

Suggested summary:

> LiveBrief is an open source, local-first prototype that turns permitted livestream, meeting, and browser audio into rolling Markdown notes. It includes macOS, Windows, Chrome extension, and iOS experiments, with privacy-conscious local key storage and clear consent limits. Codex would help maintain the multi-platform codebase, improve packaging, add tests, and harden accessibility and security.
