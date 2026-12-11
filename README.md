# Omarchy Dot Companion

Chat with your ChatGPT Dot from the Omarchy bar: read the conversation, type
or dictate a message, and see the reply.

![The Dot Companion panel open under the Omarchy bar: the Dot's pet above a conversation, a reply on its way, and the message box](screenshots/panel.png)

▶ [Watch the demo](screenshots/demo.mp4) (24 seconds): a question asked out loud, then one typed in the panel.

- Messages with images, links, files and reactions, as on chatgpt.com.
- Photos, files and screenshots from the **+** beside the message box.
- A notification when the Dot replies, in the panel or on the desktop.
- If the Dot's avatar is a Codex pet, it moves and follows your pointer.

This plugin is not made or endorsed by OpenAI. It uses the same private
interface as the ChatGPT web app, which can change without notice.

## Requirements

- Omarchy (Quickshell and Hyprland).
- A ChatGPT account with a Dot.
- [Codex](https://developers.openai.com/codex/cli), signed in with that
  account (`codex login`). An API key is not enough.

## Install

```sh
omarchy plugin add https://github.com/pomartel/omarchy-dot-companion.git --enable
```

The plugin borrows the ChatGPT session Codex keeps in `auth.json` and renews
it when it expires. If there is none, the panel offers **Sign in with Codex**.
A Codex that keeps its session in the system keyring is not supported.

## Use

Click the bar icon to open the conversation; right-click it for the settings. In the message box, `Enter`
sends, `Shift+Enter` adds a line, `Escape` closes the panel and `Ctrl+,`
opens the settings.

Scroll up for earlier messages. Click an image or file to open it, and point
at a message to react. Click the Dot's name for its menu, including **Open in
ChatGPT** and **Settings**.

### Commands and shortcuts

```sh
omarchy-shell pomartel.dot-companion toggle         # open or close the panel
omarchy-shell pomartel.dot-companion settings       # open or close the settings
omarchy-shell pomartel.dot-companion dictate        # start, then finish, a dictation
omarchy-shell pomartel.dot-companion dictateStart   # or start and stop separately
omarchy-shell pomartel.dot-companion dictateStop
omarchy-shell pomartel.dot-companion dictateCancel
omarchy-shell pomartel.dot-companion refresh        # read the conversation again
```

Dictation uses the backend chosen under **Setup → Defaults → Dictation**. With
the panel open, the text lands in the message box for review; with the panel
closed, it is sent right away.

Click **Settings → Dictation → Shortcut**, or its record button, and press
the keys, such as `SUPER + PERIOD` or `F9` alone (Escape or stop cancels,
Backspace removes it), and the plugin binds `dictate` to it in Hyprland while
it runs. Under **Mode**, **Hold** dictates while the key is held down and sends
on release instead. A shortcut already taken by another binding is refused,
never stolen. Other commands go in
`~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + period", "Dot", { panel = "pomartel.dot-companion" })
```

## Settings

Change them from the panel, or in the widget entry of
`~/.config/omarchy/shell.json`:

```json
{ "id": "pomartel.dot-companion", "notifications": "always", "replyIn": "plugin", "replyTimeout": 8 }
```

| Setting | Default | Values |
| --- | --- | --- |
| `notifications` | `"replies"` | `"replies"` to messages sent from here, `"always"` for every Dot message, `"off"` |
| `replyIn` | `"plugin"` | `"plugin"` opens the panel, `"system"` sends a desktop notification |
| `replyTimeout` | `8` | Seconds before it closes: 1–600 (panel), 8–30 (notification), `0` to keep it open |
| `dictationShortcut` | None | Modifiers and one key, such as `"SUPER + PERIOD"`, to start and send a dictation |
| `dictationShortcutMode` | Toggle | `"hold"` dictates while the shortcut is held down |
| `barIcon` | Cloud | `"pet"` shows the Codex pet on the bar |
| `language` | Automatic | `"en"`, `"fr"`, `"es"`, `"pt"`, `"de"` or `"it"` (only in `shell.json`) |
| `panelWidth` | `380` | 360–1000 |
| `panelHeight` | `560` | 280–1200, the maximum height before the conversation scrolls |

## Privacy

Messages and files go through `chatgpt.com`; a file is uploaded as soon as you
add it, as on the web. Session renewal goes to `auth.openai.com`.

Locally, the plugin keeps the last 32 messages, images and downloaded files
in `~/.cache/pomartel.dot-companion`, and the unsent draft in
`~/.local/state/pomartel.dot-companion`. Switching ChatGPT accounts clears
both. Screenshots are deleted after a day, opened files after 30 days and
images after 60.

## Remove

```sh
omarchy plugin remove pomartel.dot-companion
rm -rf ~/.cache/pomartel.dot-companion ~/.local/state/pomartel.dot-companion
```

Also remove any bindings you added. Your Codex sign-in and your ChatGPT
conversation are not touched.

## Development

```sh
node tests/model.test.js     # message model and Markdown
bash tests/dot.test.sh       # dot.sh against a fake ChatGPT
bash tests/panel.test.sh     # QML tests in headless Sway
omarchy plugin validate .
omarchy agent look plugin .  # render the bar widget
```

`./dot.sh check` tests the real connection and `./dot.sh messages` prints the
latest page as JSON; both are read-only. Run `./dot.sh` without arguments for
the other commands, some of which change the real conversation.

## License

MIT. See [LICENSE](LICENSE).
