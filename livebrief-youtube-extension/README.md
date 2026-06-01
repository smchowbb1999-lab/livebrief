# LiveBrief for Chrome Audio

LiveBrief is an unpacked Chrome extension that captures audio from the active Chrome tab, transcribes short chunks, and keeps a rolling summary in Chrome's side panel.

Transcript sources:

- **Gemini audio**: uses a Google AI Studio API key to transcribe captured tab audio from any normal website tab.
- **OpenAI audio**: uses an OpenAI platform API key to transcribe captured tab audio from any normal website tab.
- **YouTube captions**: uses visible YouTube captions when the active tab is a YouTube watch page.

Summary providers:

- **DeepSeek**: uses your DeepSeek API key.
- **Gemini**: uses your Google AI Studio API key.
- **OpenAI**: uses an OpenAI platform API key.

## Install locally

1. Open Chrome and go to `chrome://extensions`.
2. Turn on **Developer mode**.
3. Click **Load unpacked**.
4. Select the `livebrief-youtube-extension` folder from this repository.

## Use

1. Open a normal website tab that is playing audio.
2. Click the **LiveBrief** extension icon in the Chrome toolbar. If it is hidden, open the puzzle-piece extensions menu and click LiveBrief there.
3. Choose a transcript source. Use **Gemini audio** for general Chrome audio.
4. Paste the matching API key if that source needs one.
5. Choose a summary provider. You can use DeepSeek for summaries and Gemini for transcription.
6. Press **Save settings**.
7. With the audio tab still selected, click the **LiveBrief** toolbar icon again. This grants Chrome tab-audio capture and starts transcription.
8. Wait for the first caption or audio chunk. Transcript text appears first; the rolling summary updates every few chunks.
9. Press **Stop** when finished, then copy or download the Markdown notes.

## Notes

- ChatGPT Plus does not include OpenAI API access. An OpenAI platform key is separate.
- Audio capture starts only after a LiveBrief toolbar-icon click grants Chrome tab-capture access. For API audio transcription, the panel button only prepares settings.
- Chrome may mute the original tab during capture; the extension reconnects the captured stream to your speakers when **Keep tab audio playing while captured** is enabled. Use **Sound** if you cannot hear the tab while capture is running.
- Your API keys are stored in Chrome local extension storage for this unpacked extension. For a published extension, use a backend token service instead of storing user API keys in the browser.
- **YouTube captions** mode only works on YouTube watch pages. Use **Gemini audio** or **OpenAI audio** for other websites.
- LiveBrief captures one active tab at a time. It cannot capture system audio from other apps or protected Chrome pages such as `chrome://extensions`.
- If the panel does not open after an update, reload LiveBrief in `chrome://extensions`, return to the audio tab, and click the LiveBrief toolbar icon again.
