# LiveBrief Windows

LiveBrief Windows is the Windows-compatible sibling of the macOS LiveBrief Desktop app. It runs as an Electron desktop app and can transcribe, summarize, and optionally save audio from:

- System/browser audio chosen through Windows screen sharing.
- Your microphone.
- Conference mode, which captures both system audio and microphone audio as separate labeled transcript sources.
- Imported audio files.

## Install And Run

1. Install Node.js LTS from <https://nodejs.org/>.
2. Extract this folder from the zip.
3. Double-click `run-livebrief.bat`.
4. The first run installs Electron dependencies, then opens LiveBrief.

## First Use

1. Add your Google AI Studio key for transcription.
2. Add your DeepSeek key if DeepSeek is the summary provider.
3. Choose a mode:
   - System Audio: choose a screen/window/tab in the share dialog and enable system audio if Windows/Chrome offers that option.
   - Microphone: captures your selected Windows input device.
   - Conference: captures both system audio and microphone audio, with transcript labels.
4. Press Start.
5. Press Stop when finished.

Saved recordings go to `Documents\LiveBrief Recordings`.

## Limits

- This is not a DRM bypass. Protected media may be muted, blocked, or unavailable.
- Screen/system audio capture depends on Windows and Chromium's sharing dialog. You must select an audio-sharing option when prompted.
- Use it only where you have permission or consent to record/transcribe.
- API keys are stored locally in this app's browser storage on that Windows PC.
