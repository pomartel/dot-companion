# Changelog

Notable changes to Dot Companion. The version follows
[Semantic Versioning](https://semver.org/) and matches `version` in
`manifest.json`; each release is tagged `vX.Y.Z`.

## Unreleased

## 1.0.2 — 2026-12-12

- A Codex that stalls during a session renewal is stopped within a few
  seconds, so it can't hold up later renewals.

## 1.0.1 — 2026-12-12

- Codex renews an expired session itself: the plugin no longer writes
  Codex's `auth.json`, so it can't overwrite a login or renewal in progress.

## 1.0.0 — 2026-12-11

First public version.

- The conversation with your ChatGPT Dot in a panel under the bar: messages
  with images, links, files and reactions, and earlier messages on scroll.
- Write or dictate a message, and add photos, files or screenshots from **+**.
- Web addresses pasted into a message are clickable in the conversation.
- Dictation from anywhere with a recorded Hyprland shortcut, toggled or held.
- A notification when the Dot replies, in the panel or on the desktop.
- The Dot's Codex pet, animated in the panel and optionally on the bar.
- Settings in the panel, in English, French, Spanish, Portuguese, German and
  Italian.
- Long drafts scroll inside the message box. The cursor stays in view when
  you add files or change the panel height.
- All ten attachments stay visible alongside Markdown previews.
- The panel uploads up to three attachments at a time and keeps the rest in order.
- External Markdown images show their host and load when clicked.
- A message sent from another device ends local reply notifications for the
  previous exchange. The All messages setting still covers both.
- A verified account change or sign-out clears private media. An hourly
  local check removes expired files across conversations.
- The panel explains send, file, reaction and dictation errors in its
  selected language. The command line reports missing option values.
- The marketplace preview keeps the name, tagline and pet visible on wide cards.
  It highlights the pet and shows a sound wave for dictation.
- The README uses the same 16:9 image as the Sudomarchy post.
- The Sunset demo and a getting started guide show how to dictate a message,
  change notifications and put the Dot’s pet on the bar.
- After the Dot's first reply, the plugin checks every five seconds for
  follow-ups, such as an answer that arrives after the Dot restates the question.
- Messages appear without waiting for pictures, the avatar or its animation.
  A failed picture no longer holds up the rest.
- Scrolling back through a long conversation takes less work. Closed panels
  defer list updates, and reaction choices load when the menu opens.
- A file selection, screenshot or download that finishes after a change
  of account or conversation is ignored.
- An unreadable session hides the conversation and keeps the draft until
  the same account and conversation are verified again.
- A message refused at sign-in returns to the box with its files. A refused
  upload can be retried or removed after signing back in.
- Dictation stops on the bar where it started, even after switching monitors.
