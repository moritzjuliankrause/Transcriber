# Changelog

Shown in the app under Settings → General → Show Changes. `scripts/release.sh` adds a
section for every release; keep entries short, one bullet per user-visible change.

## 0.6.5 (2026-12-11)
- Fixed your side of the call going missing when transcripts are saved in OneDrive (or another synced folder): the sync client could swap out the half-written microphone recording, and the after-call pass then threw away all your lines. Recordings are now kept out of sync until they're finished, and a swapped file is taken back.
- The after-call re-pass keeps a channel's live lines if its audio file is shorter than its transcript.
- New "Boost quiet microphone" (Settings › Audio, on by default): the MacBook's built-in microphone is raised to a steady speaking level, so your waveform moves and the echo gate no longer mutes your words while the other side talks.

## 0.6.4 (2026-11-25)
- New "Transcribe Audio File…" in the menu bar menu (right-click the icon): drop an audio or video file (WAV, M4A, MP3, AIFF, MP4, MOV) into a small window, and copy the transcript as plain text, text with timestamps or Markdown. Videos are transcribed from their sound. The file is also saved under Recordings.

## 0.6.3 (2026-10-13)
- Fixed calls that recorded nothing from the far end when Transcriber started together with the call (FaceTime): the call's audio was never picked up, and the waveform stayed flat. System audio is now watched: when something plays but nothing arrives, the capture is rebuilt on its own within seconds.
- New "Reconnect Audio" in the menu bar menu while recording: restarts microphone and system audio without stopping the recording.
- The far-end voices are told apart live: the transcript card shows "Speaker 1", "Speaker 2", … in their own colours, also when two people talk in one breath, and a remembered voice is named right away.
- Naming is per voice now: the card's bottom bar shows who is talking, type the name next to it and Enter. Every line of that voice gets the name, earlier ones too, and no one else does. Click a name in the transcript to name that voice instead.

## 0.6.2 (2026-10-13)
- When auto-paste into your AI tool fails because the Accessibility permission is missing, the dialog now explains why (a switch that looks on can still belong to an older version) and opens the right settings with one click.

## 0.6.1 (2026-10-12)
- Recording flags given at launch (--record-test, --capture-test, --start, --cycle) now ask "Start a recording?" first, so no other program can record through Transcriber's microphone permission.
- Auto-paste into your AI tool only happens while that app or browser is still in front; if you switched away, the text stays on the clipboard instead of landing in the wrong window.

## 0.6.0 (2026-10-12)
- The floating pill is back on by default and much smaller: a waveform shows that audio arrives, with a mute button on the left and pause on the right. The menu bar icon simply turns red while recording; clicking it stops.
- Mute your own microphone from the pill (or the menu) to talk to someone in the room: only the computer's audio is recorded and transcribed until you unmute.
- Hover the pill to read the live transcript: a scrollable card unfolds below it with the whole conversation so far. The pill and its buttons stay put. Click the waveform to keep the card open.
- More accurate live text: speech is recognised in whole sentences with a few seconds of context, and the newest words stay blurred (sometimes several lines) until the model is sure of them.
- Name whoever is speaking: type a name at the bottom of the transcript card (best for longer turns like a talk). After the call that voice gets the name across the whole recording, also where it was not named. When the card opens on hover the cursor is already in the name field, so you can type straight away. Replaces the "Speaker 1 / 2" naming pills (live and in the save prompt) and the experimental live speaker separation.
- Meetings with many participants are now split into speakers properly. Before, anyone with less than 15 % of the talk time was merged away, so a 20-person call came out as a single "Speaker 1".
- Fixed system audio recorded at double speed and half length on AirPods (and other devices that change their sample rate mid-call), which also ruined speaker separation and echo removal for those calls.
- Transcriber remembers voices: once you name a speaker in the pill, they are recognised and named automatically in later recordings. Remembered voices (voice prints only, no audio) can be forgotten one by one or all at once in Settings → Transcription.
- New Recordings section (Settings, or "Recordings…" in the menu): every past recording with its audio status. Re-transcribe a recording with the current settings, or drop an audio file to transcribe it as a new recording.
- Raw audio is now kept for 7 days by default and then deleted automatically (or choose: delete when saved, 30 days, until you delete it). The transcript always stays.
- Phases with your microphone muted are marked in the transcript.
- Your side and the other side stay in sync: when one channel briefly delivers no audio (system audio starting late, a device switch), the gap is filled with silence instead of shifting everything after it.
- More languages to choose from (Settings → Transcription); the setting now explains what it can and cannot do.
- Echo removal works during the call again: without headphones, the far end coming out of your speakers no longer shows up as your own (blurred) text in the live transcript. The gate never locked on before, because it aligned the two channels by a clock that could be off by more than it searched.
- Your microphone now moves the waveform as much as the computer's audio does; before it barely moved unless you spoke very loudly.
- The live transcript card opens right at the latest line instead of visibly scrolling down from the top, and the "Latest" button appears whenever you are not at the end and is easy to read over the text.

## 0.5.0 (2026-09-09)
- Name speakers from the floating bar. Hover the bar during a call and small pills zoom out beneath it, one per remote speaker; type a name straight from the keyboard (no matter which app is in front), Enter confirms, Tab moves between them. The name is used for the rest of that recording, in the bar and the saved transcript. The same pills appear under the "Name this recording" prompt at the end so you can still name (or rename) speakers before saving.
- The naming pill is now available from the moment a recording starts, so you can name the other side before they have spoken (it used to appear only after the far end's first line).
- A name typed into a pill is kept even if you press Stop straight away: it is saved the instant you type it instead of only when the pills close.
- Experimental live speaker separation (Settings → Speakers): tells remote speakers apart during the call and labels them Speaker 1, 2, … as they appear, so you can name them live. Less accurate than the after-call pass and downloads a diarization model on first use; when on, it replaces the after-call pass.
- The other side of a call is now labelled "Speaker 1" by default (then "Speaker 2", … when several remote voices are detected), instead of just "Speaker".
- Copy and paste (⌘C / ⌘V, plus ⌘X / ⌘A / ⌘Z) now work in the Settings text fields and the naming fields.
- Auto-paste into the AI tool no longer asks for Accessibility permission on every paste. It requests it at most once per launch and otherwise falls back to a manual paste, so a stale permission left over from the old app name can't cause a prompt loop. If the dialog keeps appearing, toggle Transcriber off and on under System Settings › Privacy & Security › Accessibility once.

## 0.4.0 (2026-09-09)
- Your side of a call no longer goes silent after a mid-call audio-device switch: the microphone is restarted automatically when it stops delivering audio, not only when it delivers silence.
- Better microphone level on multi-channel input devices (e.g. aggregate devices): when the voice sits on one channel, that channel is used instead of an average that buried it.
- New "Re-transcribe after the call" option (Settings → Transcription, off by default): re-runs the speech model over the recorded audio in long context windows and replaces the live transcript. More accurate on quick back-and-forth speech.

## 0.3.10 (2026-09-09)
- Floating bar now appears every time you start a recording with the setting enabled, including when the first recording after launch has to load the speech model.

## 0.3.9 (2026-09-08)
- Floating bar: no more faint rectangle behind the paused pill; the capsule shadow stays

## 0.3.8 (2026-09-08)
- Fixed the recording start failure (Core Audio error -10868) after Apple voice processing falls back to plain capture. The fix announced in 0.3.3 had not made it into the build.

## 0.3.7 (2026-09-08)
- The close button of the Settings and What's New windows sits on the left, like the traffic lights.

## 0.3.6 (2026-09-08)
- System audio capture now works when the output device is a USB audio interface with its own inputs (e.g. Focusrite Scarlett): the tap's stream is read instead of the interface's silent input channels.

## 0.3.5 (2026-09-08)
- What's New window (Settings → General → Show Changes) listing every version and its changes

## 0.3.4 (2026-09-08)
- About section in Settings → General with links to the GitHub repository, issue reporting and GitHub Sponsors

## 0.3.3 (2026-09-08)
- Fixed a recording start failure (Core Audio error -10868) after Apple voice processing falls back to plain capture
- Removed the dark rectangle that could linger behind the floating bar after the save prompt

## 0.3.2 (2026-09-08)
- Copy Prompt no longer resizes the template field and shows a short "Prompt copied" pill

## 0.3.1 (2026-09-08)
- Copy Prompt button below the prompt template in Settings → AI

## 0.3.0 (2026-09-08)
- Redesigned Settings window with light and dark mode; new Theme setting under General
- The recording title is entered directly in the floating bar, which morphs into a save prompt after stopping
- All floating bar buttons are pill-shaped

## 0.2.4 (2026-09-07)
- Verified updates: a downloaded update must be signed by the same identity as the installed app
- Private clipboard hand-off: transcripts handed to the AI tool are marked concealed and cleared after pasting
- Hardened runtime; logs no longer contain transcript fragments or guessed speaker names
- Relaunch after an update no longer goes through a shell

## 0.2.3 (2026-09-07)
- First launch offers to download the speech models right away
- Configurable automatic update check: never, every launch, daily, weekly or monthly

## 0.2.2 (2026-09-07)
- New update window with app icon, versions, full release notes and Install and Relaunch

## 0.2.1 (2026-09-07)
- The Name-this-recording dialog no longer gets stuck when a recording starts while the previous one is still saving
- The floating bar no longer shows a faint rectangular backing on some Macs
- Menu bar icon is white on a dark menu bar; quitting during a recording no longer hangs

## 0.2.0 (2026-09-07)
- The app is now called Transcriber (formerly AnyRecord); existing installs keep updating
- Live transcript bar: calm, stable text, no jumping lines, speaker names only on speaker change, echo taken back
- The bar morphs between a compact pill, the full transcript and the stop confirmation
- Models are loaded at launch, so recording starts immediately
- Menu bar glyph pulses red while recording; stop confirmation instead of stopping on a stray click
- AI hand-off attaches transcript.md as a file; new default prompt with summary, to-dos and open questions
- Open Last Transcript reveals the file in Finder with Quick Look
- Experimental guessing of remote speakers' names from the conversation
- Options for Dock icon and app-wide sound effects

## 0.1.1 (2026-09-07)
- First tagged release: local call transcription with echo gate, pause button and in-app updates
