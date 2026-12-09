# Omarchy Dot Companion

Your ChatGPT Dot in the Omarchy bar: read the conversation, write or dictate a
message, and see the reply arrive.

- The conversation as chatgpt.com draws it, with images, links and calls.
- A Dot that is a Codex pet moves: it waves, listens, works and cheers.
- Under its name, that the Dot is paused.
- A message box with Omarchy's dictation behind the microphone.
- A reply to a message sent from here opens the panel by itself, or sends a
  desktop notification.
- Dictation with the panel closed, from a key of your choice.
- Everything follows your Omarchy theme.

This plugin is not made or endorsed by OpenAI. It talks to the same private
interface the ChatGPT web app uses, which can change without notice.

## Requirements

- Omarchy with its Quickshell shell and Hyprland.
- A ChatGPT account with a Dot.
- [Codex](https://developers.openai.com/codex/cli), signed in with that
  ChatGPT account (`codex login`). An API key is not enough.
- `curl`, `jq` and `file`, which Omarchy includes.

## Install

```sh
omarchy plugin add https://github.com/pomartel/dot-companion.git --enable
```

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
| `Escape` | Close the panel, or drop a dictation |

The microphone starts a dictation and ends it on the next click; what was said
lands in the message box, to read over before sending. The send button during
a dictation ends it and sends. The microphone is there only when a dictation is
chosen in Omarchy (Setup > Defaults > Dictation).

Scroll up to load earlier messages. Click an image to open it, and the
Dot's name for the full conversation in ChatGPT.

## Commands and keys

```sh
omarchy-shell pomartel.dot-companion toggle    # open or close the panel (also open, close)
omarchy-shell pomartel.dot-companion dictate   # panel closed: start a dictation, then send it
omarchy-shell pomartel.dot-companion cancel    # drop the dictation going on
omarchy-shell pomartel.dot-companion refresh   # read the conversation again
```

`dictate` with the panel closed sends what was said without showing it. The bar
icon is lit while it records and fades in and out until the message is sent;
should sending fail, the panel opens with the text still there.

Bind them in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + period", "Dictate to the Dot", "omarchy-shell pomartel.dot-companion dictate")
o.bind("SUPER + SHIFT + period", "Dot", { panel = "pomartel.dot-companion" })
```

## Settings

The gear in the panel's header changes them; they are kept in the widget's
entry of `~/.config/omarchy/shell.json`:

```json
{ "id": "pomartel.dot-companion", "replyNotifications": "plugin", "replyTimeout": 8 }
```

| Setting | Default | What it does |
| --- | --- | --- |
| `replyNotifications` | `"plugin"` | How a reply to a message sent from here shows: `"plugin"` opens the panel, `"system"` sends a desktop notification, `"off"` neither |
| `replyTimeout` | `8` | How many seconds the panel a reply opened, or its notification, stays, up to 600; `0` leaves it |
| `barIcon` | | `"pet"` shows the Dot's own avatar on the bar, in its colors, when it is a Codex pet; the cloud otherwise |
| `language` | | The panel's language, as `"fr"`: one of the catalogs in `i18n`; Omarchy's language unless set |
| `panelWidth` | `380` | The panel's width, from 360 to 1000 |
| `panelHeight` | `560` | The most the panel grows to before the conversation scrolls, from 280 to 1200 |

The Dot's name opens the ChatGPT desktop app when it is running.

## How it reads the conversation

The conversation is read when the panel opens, every five seconds while it is
open, and for five minutes after a message is sent from here. Nothing runs
otherwise: a message sent from the web or a phone is there the next time the
panel opens.

## Privacy

The plugin talks only to `chatgpt.com`, to `auth.openai.com` when the session
needs renewing, and to OpenAI's file hosts for the Dot's avatar and, when it is a Codex pet,
the frames that animate it. The session is
never put in a command's arguments or its output. Images of the conversation
are kept in `~/.cache/pomartel.dot-companion/files` for two months.

## Development

```sh
node tests/model.test.js   # the message model and the Markdown it draws
bash tests/dot.test.sh     # dot.sh against a pretend ChatGPT
omarchy plugin validate .
```

`dot.sh` can be used by itself: `dot.sh send "hello"`, `dot.sh messages`,
`dot.sh check`.

## License

MIT. See [LICENSE](LICENSE).
