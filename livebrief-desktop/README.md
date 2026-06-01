# LiveBrief Desktop

LiveBrief Desktop is a native macOS app that captures system audio through macOS Screen & System Audio Recording permission, transcribes it with Gemini, and creates rolling summaries with DeepSeek or Gemini.

This is the desktop alternative to the Chrome extension. It does not inject JavaScript into pages, does not expose a browser extension to websites, and does not try to bypass DRM or website policy controls. Protected media may still be unavailable if macOS or the source app blocks capture.

## Build And Run

```bash
./script/build_and_run.sh
```

The script builds the SwiftPM app, stages `dist/LiveBrief Desktop.app`, signs it ad hoc for local testing, and opens it as a normal Mac app.

## First Use

1. Open LiveBrief Desktop.
2. Add your Google AI Studio key in Settings.
3. Add your DeepSeek key if DeepSeek is the summary provider.
4. Choose a capture mode:
   - System Audio: app playback, such as Chrome, Safari, Spotify, Zoom, Meet, or Teams.
   - Microphone: your own voice through the selected Mac input.
   - Conference: system audio plus microphone, with transcript segments labeled by source.
5. Press Start.
6. If macOS asks for Screen & System Audio Recording or Microphone permission, allow it and restart the app if needed.
7. Turn on Save Recording if you want a local `.m4a` file for audio you are allowed to record.
8. Press Stop, then copy Markdown notes or reveal the saved recording.

If no permission prompt appears, open System Settings → Privacy & Security → Screen & System Audio Recording and enable LiveBrief Desktop.

## Recommended Models

- Transcript model: `gemini-3-flash-lite`
- Summary provider: `DeepSeek`
- Summary model: `deepseek-v4-flash`

## Limits

- This captures Mac system audio, not hidden website data.
- Microphone and Conference modes require macOS Microphone permission.
- Saved recordings are written to `~/Music/LiveBrief Recordings`.
- DRM/protected playback can still be blocked by macOS or the media app.
- Very quiet or silent chunks may produce no transcript.
