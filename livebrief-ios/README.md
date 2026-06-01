# LiveBrief iOS

LiveBrief iOS is a SwiftUI version of the Chrome extension. It records microphone audio or imports an audio file, transcribes speech with Gemini, and builds a rolling summary with DeepSeek or Gemini.

## Platform note

iOS does not allow a normal App Store app to capture arbitrary audio from Chrome, Safari, YouTube, or another app in the same way a Chrome extension can capture a browser tab. This app uses the iOS-safe routes instead:

- record microphone audio in the foreground
- import an audio file from Files
- send the chosen audio to Gemini for transcription
- summarize the transcript with DeepSeek or Gemini

## Open in Xcode

1. Open `livebrief-ios/LiveBrief.xcodeproj`.
2. Select the `LiveBrief` target.
3. In Signing & Capabilities, choose your Apple developer team if you want to run on an iPhone.
4. Run on an iOS 17+ simulator or device.

This workspace currently has Apple Command Line Tools but not the full Xcode app selected, so Codex could not run `xcodebuild` here.

## Settings

Recommended starting values:

- Transcript model: `gemini-3-flash-lite`
- Summary provider: `DeepSeek`
- Summary model: `deepseek-v4-flash`
- Output: `Traditional Chinese` or `English`
- Chunk length: `30s`

API keys are stored in iOS Keychain. Non-secret preferences and saved notes are stored in app defaults.

## Use

1. Add your Google AI Studio key in Settings.
2. Add your DeepSeek key if DeepSeek is the summary provider.
3. Tap Record to capture microphone audio, then Stop to finish the final chunk.
4. Or tap Import to summarize an audio file from Files.
5. Use the share button to export the current note as Markdown.

For long imported recordings, prefer compressed audio such as `.m4a`. Very large files may exceed model or request limits; live recording avoids this by sending shorter chunks.
