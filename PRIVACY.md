# Privacy

Remora has no servers and no account system of its own. This page describes what the app reads,
where it keeps it, and what leaves your Mac.

## What Remora reads

- **The frontmost window's text**, through the macOS Accessibility API, while you work in it.
- **Text you copy** to the clipboard. When you submit an edit in Google Docs and Accessibility
  exposes only a selection range, Remora can temporarily copy the passage in Chromium browsers.
  It checks the document URL, restores the previous clipboard after a verified copy, and applies
  the same privacy settings as other edits.
- **Meeting app audio and your microphone** when you enable automatic meeting recording.
  Remora checks supported clients’ accessible meeting controls, including when another app is
  frontmost. Camera and microphone activity can trigger a check. Remora does not acquire camera images.
- **Meeting transcripts and generated notes** from sources you connect in Settings › Meeting
  sources. Remora reads meeting identifiers, titles and dates for sync and search.

## Screen and clipboard exclusions

- Password fields, private or incognito browser windows, and password managers.
- Banking and payment sites, and sign-in pages, from a built-in list.
- Clipboard items that apps mark as concealed or transient (as password managers do).
- Background capture skips ignored apps, sites and windows, and stops while capture is paused.
- Some apps and sites are excluded by default (AI chat apps and sites, terminals); you can remove
  them in Settings › Privacy.

Choose **Manual saves only** on an ignored app or site in Settings › Privacy to review and
explicitly save a selection from that source with **Remember**. When a selection is unavailable,
Remember opens a blank note for text you type or paste.

Card numbers, API keys, passwords and other secrets that do appear in captured text are replaced
with `[redacted]` before anything is saved. Remora takes no screenshots, does not record the
screen, and does not log keystrokes.

## Where it is stored, and for how long

Everything is stored on your Mac, in `~/Library/Application Support/Remora/remora.sqlite`.

- Raw captures are kept for 30 days by default (Settings › Memory), then deleted once summarized,
  unless a wiki fact or open item cites them.
- Derived memory (summaries, wiki, open items, your profile) is kept until you delete it. Memory
  derived before you added an exclusion stays until you forget it; forgetting a capture also
  removes what was derived only from it.
- Routine discovery scans recent focus history on your Mac when you ask in chat. The chat request
  can include matching window titles, app or site names, dates, and focus times. Confirmed names and
  dismissals are saved locally and cleared when you forget a capture or delete all data. New scans
  follow your current exclusions. Earlier replies follow the chat history rules for replay.
- When Background memory and Proactive messages are on, Remora also scans for routines weekly on
  your Mac. Automatic findings stay in the inbox and are excluded from model replay and chat
  summaries. Adding an exclusion, forgetting a capture, or deleting all data removes these entries.
- Locally recorded meetings are searchable in the Meetings window until you forget them or
  delete all data. Remora keeps the client, date, redacted window title and available source URL or
  path so later exclusions can filter the recording. Remora holds audio in memory and discards it
  after use. An available on-device model generates notes, decisions and action items.
- Imported meetings have a separate local search index. Forgetting a meeting removes its local
  copy and records a fingerprint to skip it on future syncs. Disconnecting removes the source's
  imported meetings. Forgetting or disconnecting also prevents earlier chat from being reused.
- Saved notes are redacted and indexed locally when you save them. Search or delete them in
  Settings › Memory › Notes. Disabling chat access or deleting a note while chat access is on
  prevents earlier chat from being sent again. Earlier replies stay visible until you clear chat.
- **Delete all data** (Settings › Privacy) removes captures, activity history, derived memory,
  writing history, chat history, reminders, recorded and imported meetings, and saved notes. It
  disconnects meeting sources, switches off recording access for chat and MCP, and switches off chat
  access to imported meetings and saved notes. It keeps:
  - your ignore list and other preferences, including the last dictation language used in each app;
  - time rules you added, including their project names, apps, sites and title text;
  - the log of model calls (times, job types, models, token counts, status and estimated costs),
    which holds no prompts or answers;
  - your ChatGPT sign-in, any saved OpenAI transcription key, MCP client connections and
    diagnostic logs.
- **Time Machine backups** include Remora's memory. Deleting data in Remora doesn't remove copies
  already in your backups.

## What leaves your Mac

- **Model requests to `api.openai.com`, and sign-in at `auth.openai.com`**, under your own ChatGPT
  account. A request holds the input and excerpts that task needs, such as a writing prompt, the
  text around the caret, and relevant memory. OpenAI's terms for your plan apply to it. In excluded,
  private or unverifiable contexts, any text Remora reads stays on-device. If you submit a Draft
  prompt in a supported field there, a cloud request contains only your typed or reviewed spoken prompt.
  Field text, app and site information, and memory stay on your Mac. While capture is paused in an
  otherwise allowed context, writing requests use only the field text and any prompt you enter.
  If you enable meeting access in Settings › Meeting sources, interactive chat can send relevant
  imported meeting excerpts to OpenAI. The separate **Use recordings in chat** option allows
  titles, dates, client names and matching transcript and notes excerpts from recorded calls in chat.
  Imported meetings stay local by default. The separate **Use saved notes in chat** option
  allows relevant excerpts from saved notes in interactive chat. It is off by default.
- **Audio transcription at `api.openai.com/v1/audio/transcriptions`** uses the OpenAI API project
  key you save in Dictation settings. With a saved key, eligible writing audio is sent when recording
  finishes, before you review the transcript. With automatic meeting recording enabled, eligible meeting audio is sent after
  the recording ends. Your API project handles usage and billing.
- **Update checks and downloads from GitHub (`github.com` and its release-asset hosts)**, which
  see your IP address and the app version.
- **On-device language models**: dictation models, which macOS downloads from Apple the first
  time you dictate in a language (see Dictation below), and the semantic search model, which macOS
  downloads from Apple if you choose Download in Settings › Memory.
- **Granola**, only if you choose to connect it. Remora signs in through
  `mcp-auth.granola.ai` and sends read requests to `mcp.granola.ai` with the session credential,
  sync filters and identifiers from Granola. Quill and compatible local sources use a loopback
  connection on your Mac.

## Meeting recording

After you enable meeting recording, Remora checks Google Meet in regular Chrome, Zoom Workplace,
and Microsoft Teams. It captures the meeting app’s output. macOS supplies Chrome audio at the
process level. During a Meet call, audio playing in other Chrome tabs can be captured and sent
for transcription, including tabs with different site exclusions. Remora applies its exclusions
to the verified meeting.

Remora samples microphone audio while the meeting controls indicate that you are unmuted. Changes
to mute can take time to appear through Accessibility. Use Stop in the menu bar to end recording.
Without a saved transcription key, Apple Speech transcribes the recording on this Mac in the
selected meeting language. With a key, Remora sends eligible portions of the meeting app audio
and unmuted microphone audio to OpenAI only after the recording ends. During the call, verified
audio is compressed in memory. Quitting Remora discards any unfinished audio. Each request carries the audio, model name and up to 200 spelling hints. Remora selects terms on this Mac from the verified title and captions. With background memory enabled, the shortlist can also include recurring brands and jargon, or terms associated with the meeting topic, from eligible written captures cited by the local wiki. Only the selected words and short phrases are included as hints. The hint list exists only in memory. OpenAI receives speech as recorded and detects the language. Remora redacts
the returned text before saving it and generates meeting notes on the Mac. Removing the key selects Apple Speech for future meetings.

When Remora loses sight of a call, it closes both audio inputs. If the same allowed call and window
are verified again within 30 seconds, capture resumes under the same entry. The gap contains no
audio. A confirmed departure, manual Stop, or expiry of the recovery window ends the recording.
Verifiable speaker-labeled captions can supply remote names. Interruptions can save a partial
transcript ending at the last verified call observation. The final seconds can be omitted when
Remora detects that you have left. Pause, lock, sleep, exclusion of the call, and delete-all
discard pending recordings and stop further uploads. After transcription has started, OpenAI may already have received part of the ended recording. In Settings › Meeting sources › Access to meetings, you can separately allow Remora chat
and connected MCP clients to search existing and future recordings. Both switches default to off.
A search returns up to five dated excerpts and respects current exclusions and pause. Each MCP
client controls how it uses excerpts it has received.

## Dictation

Dictation is off by default. When on, Apple's speech recognition provides the live preview and the
default final transcript. macOS downloads speech models from Apple as needed. The microphone audio
is kept in memory for the session and is never written to disk by Remora.

The mic in the chat composer always transcribes on your Mac, even with a saved OpenAI key.
Stopping adds the words to your draft.
Choosing Send submits the reviewed text as a regular chat message.

**Draft and insert** and **Rewrite** can send the reviewed transcript as text using the writing
privacy rules above. Those actions keep the audio on your Mac.

With a project key saved in **Settings › Dictation**, Remora can send
the completed recording to `api.openai.com/v1/audio/transcriptions` with `gpt-transcribe` when you
release the key or click Stop. This applies to previously saved keys too. The request uses that API project, and
OpenAI detects the language from the audio.
Cloud transcription requires a verifiable, allowed window throughout the dictation. Dictation
audio stays local while capture is paused or if privacy checks fail. Dismissing the draft discards
its audio.
If the request fails, Remora uses Apple's transcript. Optional cleanup of Mac transcripts runs on-device before review. Remove the key in Settings to disable uploads.

## MCP clients

AI apps you connect in Settings › MCP can read your Remora memory through `remora-mcp`. What they
do with it (including sending it to their own model provider) is governed by those apps, not by
Remora.

## Credentials, logs and telemetry

- Your ChatGPT and Granola sign-in tokens and optional OpenAI transcription key are stored in
  separate macOS Keychain items.
- Logs (`~/Library/Logs/Remora/` and the system log) hold events and counts only, never captured
  text, prompts or answers.
- No telemetry, analytics or crash reporting.

## Website

This section covers only the Remora website, not the app. The website measures its audience in
aggregate with [Altertable](https://altertable.ai), in a mode without cookies or identifiers.

- Each page view sends the page address without its query string or fragment, the origin of the
  site that linked to it, and the time. Clicking a link to the Remora disk image sends the same
  page address and time, with the release version. Every event includes the measurement library's
  name and version.
- These events contain no user, session or device identifier. The measurement sets no cookies and
  saves nothing in browser storage.
- Events go from your browser to `api.altertable.ai`. As with any web request, that server sees
  your IP address and browser user agent. Website searches run in your browser, and search terms
  are not sent.
