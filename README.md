# Omarchy Dot Companion

Read your ChatGPT Dot’s conversation, write or dictate a message, and see its
reply from the Omarchy bar.

- View messages, inline images, links, file names and call durations.
- Send photos, files and screenshots from the **+** beside the message box,
  as on chatgpt.com.
- See reactions on the corner of each message, and react with ChatGPT's six:
  point at a message and click the button beside it, or click a reaction. In
  the six, your current reaction takes it back.
- See when the Dot is paused, and three dots while it prepares a reply. If its
  avatar is a Codex pet, it waves when the panel opens and animates while
  listening, waiting for a reply or celebrating. Once the pointer has been
  over it, it follows it with its eyes across the panel until you send a message, as it
  does on chatgpt.com.
- Get notified of the Dot’s replies, of every new message or of nothing, in the
  panel or as a desktop notification.

This plugin is not made or endorsed by OpenAI. It talks to the same private
interface the ChatGPT web app uses, which can change without notice.

## Requirements

- Omarchy with its Quickshell shell and Hyprland.
- A ChatGPT account with a Dot.
- [Codex](https://developers.openai.com/codex/cli), signed in with that
  ChatGPT account (`codex login`). An API key is not enough.
- `curl`, `jq` and `file`, which Omarchy includes, and Omarchy's file chooser
  (`omarchy-file-select`) and screenshot tool (`omasnap`) to add files.

## Install

```sh
omarchy plugin add https://github.com/pomartel/dot-companion.git --enable
```

## Remove

```sh
omarchy plugin remove pomartel.dot-companion
```

This disables the plugin and deletes its folder. Then
remove any bindings you added for it in `~/.config/hypr/bindings.lua`, and
its cached conversation, images and saved draft:

```sh
rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/pomartel.dot-companion"
rm -rf "${XDG_STATE_HOME:-$HOME/.local/state}/pomartel.dot-companion"
```

The Codex sign-in and your conversation on chatgpt.com are left as they are.

## Signing in

The plugin has no sign-in of its own: it borrows the ChatGPT session Codex
keeps in `auth.json`, in `$CODEX_HOME`, else in the home of the account Omarchy
runs Codex as, else in `~/.codex`. Without a session, the panel shows a
**Sign in with Codex** button that runs `codex login` in a terminal.

When ChatGPT refuses the session because it has expired, the plugin renews it
the way Codex does and writes it back to `auth.json`, so Codex need not be
running. A Codex set up to keep its session in the system keyring instead of
`auth.json` is not supported.

## Using it

Click the bar icon to open the conversation.

| Key | In the message box |
| --- | --- |
| `Enter` | Send |
| `Shift+Enter` | New line |
| `Escape` | Close the panel |
| `Ctrl+.` | Open or close the settings |

Your outgoing bubble appears immediately, dimmed while the conversation
refreshes. Two messages with the same text are confirmed independently, using
the message IDs returned by ChatGPT. If the send fails, the panel restores the text for editing.

The text in the message box comes back after a restart, for the same ChatGPT
account and conversation. The plugin clears the saved text when you erase it
or ChatGPT confirms the send. Review any text restored after an interrupted
send before trying again.

Scroll up to load earlier messages. A timestamp appears above the first message
and after a gap of at least 15 minutes. “Today” and “Yesterday” follow the panel
language. Older messages show the month and day, plus the year for previous
years. Dates and times use the system locale.

Click **+** beside the message box to add to the next message, as on
chatgpt.com. **Add photos and files** opens the desktop's file chooser; the
panel stays open and lets it have the keyboard. **Take a screenshot** closes
the panel for Omarchy's screenshot tool: drag a region, click a window, or
click open space for the whole screen, then the panel opens again with the
picture. Each file goes into the conversation as soon as it is added, as
chatgpt.com does, with a spinner on its tile until it is in; point at a tile
and click its **×** to take it back out. A message can carry up to 10 files of
up to 50 MB each, with or without text. The arrow keys and Enter choose in
the menu, Escape closes it.

Click an image to open it in your image viewer, or a file to open it in the
app your desktop uses for its kind; a file is fetched from ChatGPT the first
time, as chatgpt.com does. Click the Dot or its name to
open its menu. **Open in ChatGPT** shows the full conversation in the running
ChatGPT desktop app, or in your browser.

## Commands and keys

```sh
omarchy-shell pomartel.dot-companion toggle    # open or close the panel (also open, close)
omarchy-shell pomartel.dot-companion dictate        # press once to start, again to finish
omarchy-shell pomartel.dot-companion dictateStart   # start a dictation (none if one is going on)
omarchy-shell pomartel.dot-companion dictateStop    # finish the dictation going on
omarchy-shell pomartel.dot-companion dictateCancel  # drop the dictation going on
omarchy-shell pomartel.dot-companion refresh   # read the conversation again
```

Choose a dictation backend in Omarchy under **Setup → Defaults → Dictation**,
then use the shortcut twice.

- **Panel open.** The second press leaves the transcription in the message box.
  Review it and press Enter or click Send when ready.
- **Panel closed.** The second press sends the transcription directly. The bar
  icon indicates recording and delivery. If delivery fails, the panel opens
  with the text ready to retry.

Bind them in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + period", "Dictate to the Dot", "omarchy-shell pomartel.dot-companion dictate")
-- Or hold the key while speaking:
-- o.bind_hold("SUPER + period", "Dictate to the Dot", "omarchy-shell pomartel.dot-companion dictateStart",
--   "Send the dictation to the Dot", "omarchy-shell pomartel.dot-companion dictateStop")
o.bind("SUPER + SHIFT + period", "Dot", { panel = "pomartel.dot-companion" })
```

## Settings

Choose **Settings** in the Dot’s menu to change the settings. The arrow beside
the name, or **Back to the conversation** in the menu, returns to the
conversation. Omarchy saves them in the
widget entry in `~/.config/omarchy/shell.json`. This example opens the panel
for eight seconds when the Dot sends a new message.

```json
{ "id": "pomartel.dot-companion", "notifications": "always", "replyIn": "plugin", "replyTimeout": 8 }
```

| Setting | Default | What it does |
| --- | --- | --- |
| `notifications` | `"replies"` | What shows by itself: `"replies"` the reply to a message sent from here, `"always"` every new message from the Dot, `"off"` nothing |
| `replyIn` | `"plugin"` | Where it shows: `"plugin"` opens the panel, `"system"` sends a desktop notification |
| `replyTimeout` | `8` | Seconds before automatic dismissal. Choose 1–600 for the panel or 8–30 for a notification. Choose `0` to keep either open until dismissed. |
| `barIcon` | Cloud | Choose `"pet"` to show a Codex pet avatar on the bar when available. |
| `language` | Automatic | Follow Omarchy or choose English (`"en"`) or French (`"fr"`). Only in `shell.json`, not in the panel’s settings. |
| `panelWidth` | `380` | The panel's width, from 360 to 1000 |
| `panelHeight` | `560` | The most the panel grows to before the conversation scrolls, from 280 to 1200 |

## How it reads the conversation

Opening the panel refreshes the conversation. While open, it checks every five
seconds. With the panel closed and **Notify me of** set to **Nothing**, it waits
until you open the panel again. Otherwise, after a send, it checks for replies
for up to five minutes, every two seconds in the first minute and every five
seconds thereafter. Set to **Replies to the plugin**, it stops as soon as you
write to the Dot from the web or your phone before it answers, since its next
message answers that one. Set to **All messages**, it also checks once a minute
with the panel closed, so messages the Dot sends by itself show up. Failed
reads can delay the next attempt. Otherwise, messages from the web or phone
appear the next time you open the panel.

Without a network, the panel keeps the conversation it has and shows
**Offline** beside the Dot’s name. It tries again after 5 seconds, then waits
longer each time, up to a minute, and as soon as the network changes. A message
that cannot be sent stays in the message box. When it was dictated with the
panel closed, a notification says so.

## Privacy and local storage

The plugin reads and sends messages through `chatgpt.com`. It renews expired
sessions at the Codex token endpoint (normally `auth.openai.com`). Avatar and pet
images come from OpenAI’s file hosts. An image the Dot writes in its text, as
`![name](https://…)`, is downloaded from its own site, over HTTPS and without
the session. Authentication headers are passed to curl
through standard input.

For a Codex pet, the plugin also looks once a week for the sheet of frames
chatgpt.com draws it from, which has the frames where the pet looks around.
Its address changes with each release of the site, so the plugin reads the
`chatgpt.com` home page and its scripts to find it, without the session. Until
it is found, or if it cannot be, the pet tilts toward the pointer instead.

A file you add is sent to `chatgpt.com` at once, before you send the
message, as the web app does; one you take back out stays there unsent.
Screenshots are saved under `outgoing/` in the cache folder below, and
deleted a day later. Files you open are kept under `downloads/` there for
30 days.

The plugin keeps up to 600 messages in memory. Under
`$XDG_CACHE_HOME/pomartel.dot-companion` (normally
`~/.cache/pomartel.dot-companion`), `conversation.json` holds up to 32 recent
messages in plain text, tagged with the local Codex account identity. The panel
checks that identity before restoring the cache. Signing out or switching
accounts clears the previous conversation and draft. A session ChatGPT
refuses, or one that cannot be renewed while offline, keeps the conversation.
`$XDG_STATE_HOME/pomartel.dot-companion/draft.json` (normally under
`~/.local/state`) holds the draft text in a directory accessible only to the
local user. Switching conversations clears it as well.
Older, untagged caches are rebuilt on the next read, and the shared `files/`
and `avatar` of older versions are removed.

Each conversation has its own avatar and attachment directory under
`rooms/<room-id>/`. When the plugin tries to download a new conversation image,
it also removes image files older than 60 days from that room’s `files/`
directory. Public Codex pet artwork is shared.

## Development

```sh
node tests/model.test.js   # the message model and the Markdown it draws
bash tests/dot.test.sh     # dot.sh against a pretend ChatGPT
bash tests/panel.test.sh   # QML integration tests with a headless Sway display
omarchy plugin validate .
omarchy agent look plugin .  # render the bar widget in the current theme
```

The panel tests require Sway and use a temporary Codex session and a simulated
ChatGPT server.

From the plugin directory, run `./dot.sh check` to verify the real connection
or `./dot.sh messages` to read the latest page as JSON. Both are read-only
with respect to the conversation. `./dot.sh send "hello"` sends a real
message, `./dot.sh upload FILE` puts a file in the conversation for
`./dot.sh send --attach FILE_ID` to send, `./dot.sh file ROOM FILE_ID`
downloads a sent file and prints where, and `./dot.sh react ROOM MESSAGE 👍` or `./dot.sh unreact ROOM MESSAGE` changes a
real reaction.

## License

MIT. See [LICENSE](LICENSE).
