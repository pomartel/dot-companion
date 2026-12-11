# Dot Companion

Chat with your ChatGPT Dot from the Omarchy bar. Type in the panel,
dictate from anywhere with a keyboard shortcut, and get notified when
your Dot replies.

![Dot Companion on the Omarchy bar, with an animated pet above a conversation about what's for dinner.](screenshots/readme.png)

- Send messages, follow links, and react to replies.
- Use **+** beside the message box to share photos, files, or screenshots.
- Choose whether replies appear in the panel or as desktop notifications.
- If your Dot has a Codex pet, it waves when you open the panel and cheers
  when a reply arrives. You can also put the pet on your bar.

## Demo

[![Watch the Sunset demo (18 seconds)](screenshots/sunset.jpg)](https://sudomarchy.com/assets/video/2026/a-chatgpt-dot-plugin-for-your-omarchy-bar/demo.mp4)

[Watch the Sunset demo](https://sudomarchy.com/assets/video/2026/a-chatgpt-dot-plugin-for-your-omarchy-bar/demo.mp4) (18 seconds).
I dictate “Give me a color for the sun,” then type “And for the sky?” in the
same conversation.

## Requirements

- Omarchy with `cmp` (from `diffutils`) to detect changes to the avatar.
- A ChatGPT account with a Dot.
- [Codex](https://developers.openai.com/codex/cli) signed in to that account
  with `codex login`. An API key alone won't work.
- For voice input, set up dictation in Omarchy under
  **Setup → Defaults → Dictation**.

OpenAI does not make or endorse this plugin. It uses the same private
interface as the ChatGPT web app, which can change without notice.

## Install

```sh
omarchy plugin add https://github.com/pomartel/omarchy-dot-companion.git --enable
```

Dot Companion uses the ChatGPT session that Codex saves in `auth.json` and
renews it when it expires. If you aren't signed in, choose
**Sign in with Codex** in the panel. The plugin can't use a session stored in the system keyring.

## Getting started

1. Click the cloud icon on the bar to open your conversation. Type a message
   and press <kbd>Enter</kbd> to send it.
2. Right-click the icon to open **Settings**. You can also press <kbd>Ctrl</kbd> + <kbd>,</kbd>
   in the panel.
3. Under **Notifications → Show in**, choose **Panel** or **System notification**.
4. If your Dot has a pet, select **Panel and bar → Bar icon → The Dot's pet**
   to replace the cloud.

### Dictate from anywhere

In **Settings → Dictation**, click the **Shortcut** field and press the keys you
want to use. If you don't see **Dictation**, set it up in Omarchy first.

- **Toggle** (default) — Press the shortcut to start, then press it again to stop.
- **Hold** — Hold the shortcut while you speak and release it to stop.

**With the panel open**, you can review and edit the text before sending it.
**With the panel closed**, the plugin sends your message as soon as you
finish dictating.

## Settings

Right-click the bar icon to change settings, or edit the widget entry in
`~/.config/omarchy/shell.json`. This example shows all messages in the panel
for eight seconds.

```json
{ "id": "pomartel.dot-companion", "notifications": "always", "replyIn": "plugin", "replyTimeout": 8 }
```

| Setting | Default | Values |
| --- | --- | --- |
| `notifications` | `"replies"` | `"replies"` to messages sent from here, `"always"` for every Dot message, `"off"` |
| `replyIn` | `"plugin"` | `"plugin"` opens the panel, `"system"` sends a desktop notification |
| `replyTimeout` | `8` | 1–600 seconds for the panel, 8–30 for system notifications, `0` to keep open |
| `dictationShortcut` | None | A key combination such as `"SUPER + PERIOD"` or a function key such as `"F9"` |
| `dictationShortcutMode` | Toggle | `"hold"` dictates while the shortcut is held down |
| `barIcon` | Cloud | `"pet"` shows the Codex pet on the bar |
| `language` | Automatic | `"en"`, `"fr"`, `"es"`, `"pt"`, `"de"` or `"it"` (only in `shell.json`) |
| `panelWidth` | `380` | 360–1000 |
| `panelHeight` | `560` | 280–1200, the maximum height before the conversation scrolls |

## Commands and shortcuts

```sh
omarchy-shell pomartel.dot-companion toggle         # open or close the panel
omarchy-shell pomartel.dot-companion settings       # open or close the settings
omarchy-shell pomartel.dot-companion dictate        # start or stop dictation
omarchy-shell pomartel.dot-companion dictateStart   # or start and stop separately
omarchy-shell pomartel.dot-companion dictateStop
omarchy-shell pomartel.dot-companion dictateCancel
omarchy-shell pomartel.dot-companion refresh        # read the conversation again
```

## Privacy

Messages and files go through `chatgpt.com`; a file is uploaded as soon as you
add it, as on the web. Session renewal goes to `auth.openai.com`.

The panel shows text first, then downloads up to two images at a time.
Images embedded in Markdown are requested directly from their HTTPS sites
without the ChatGPT session. Avatars and animations may also come from
`*.oaiusercontent.com` and `persistent.oaistatic.com`. Temporary download
addresses stay out of the conversation cache.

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

## Releases

Changes are listed in [CHANGELOG.md](CHANGELOG.md). Each release bumps
`version` in `manifest.json` and is tagged `vX.Y.Z`.

## License

MIT. See [LICENSE](LICENSE).
