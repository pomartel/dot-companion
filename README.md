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

- Omarchy with `cmp` (from `diffutils`) for avatar changes and `flock` (from
  `util-linux`) to coordinate local cache checks and session renewals.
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

Dot Companion uses the ChatGPT session that Codex saves in `auth.json`. When
it expires, the plugin asks Codex to renew it and never writes the file itself. If you aren't signed in, choose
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

Messages and files go through `chatgpt.com`. Adding files queues them for
upload, up to three at a time, even if you never send the message. Removing
a waiting file takes it out of the queue. You can attach up to 10 files of
up to 50 MB each. Codex renews the session with `auth.openai.com`.

The panel shows text first, then downloads up to two pictures at a time.
ChatGPT attachments load automatically. Avatars and downloads can also
come from `*.oaiusercontent.com`, and pet animations from `chatgpt.com`
and `persistent.oaistatic.com`.

Up to four Markdown previews per message appear separately from attachments.
For an external picture, the panel shows the host. Clicking requests that
HTTPS address once, without ChatGPT session headers or redirects. The host
sees your IP address and the requested URL. A failed request needs another
click. The standalone `messages` command skips external pictures. Temporary
image addresses stay out of the saved conversation.

The last 32 messages are cached in `~/.cache/pomartel.dot-companion`.
Private media is grouped by account and conversation. The unsent text is
stored separately in `~/.local/state/pomartel.dot-companion`. A verified
sign-out or account change clears the previous account's conversation,
draft and private media. An unreadable session postpones cleanup. On
upgrade, the last room and screenshots are migrated when the saved account
matches. Other unscoped media caches are discarded.

The running plugin checks locally at startup, when the session changes
and hourly while signed in. It scans all rooms at most once an hour,
removing cached screenshots older than one day, downloaded documents
older than 30 days, and images and avatars older than 60 days. Public
pet animations are shared. Original files you selected are left alone.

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
/usr/lib/qt6/bin/qmllint -I /usr/share/omarchy/shell *.qml
omarchy agent look plugin .  # render the bar widget
```

Use Qt 6 for linting. To resolve Quickshell's `qs.Commons` and `qs.Ui`
imports outside the running shell, add a temporary import root outside
the checkout.

```sh
(
  imports=$(mktemp -d) || exit 1
  trap 'rm -f "$imports/qs" && rmdir "$imports"' EXIT
  ln -s /usr/share/omarchy/shell "$imports/qs" || exit 1
  /usr/lib/qt6/bin/qmllint -I /usr/share/omarchy/shell -I "$imports" *.qml
)
```

`./dot.sh check` tests the real connection and `./dot.sh messages` prints the
latest page as JSON; both are read-only. Run `./dot.sh` without arguments for
the other commands, some of which change the real conversation.

## Releases

Changes are listed in [CHANGELOG.md](CHANGELOG.md). Each release bumps
`version` in `manifest.json` and is tagged `vX.Y.Z`.

## License

MIT. See [LICENSE](LICENSE).
