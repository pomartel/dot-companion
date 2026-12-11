# Agent guidelines

Dot Companion (`pomartel.dot-companion`) is an Omarchy shell plugin,
in QML, listed on the Omarchy plugin marketplace. `dot.sh` talks to ChatGPT
through the private interface of the web app, with the session Codex keeps.

## Working on the plugin

- After changing a file, run `omarchy-restart-shell`: hot reload keeps the
  old QML in cache.
- Before committing, run the checks in the README's **Development** section:
  `node tests/model.test.js`, `bash tests/dot.test.sh`,
  `bash tests/panel.test.sh`, `omarchy plugin validate .` and
  `/usr/lib/qt6/bin/qmllint -I /usr/share/omarchy/shell *.qml`. Use the
  temporary import root in the README to resolve the shell's `qs.*` modules.
  For a visual change, check the result with a screenshot or
  `omarchy agent look plugin .`.
- `./dot.sh check` and `./dot.sh messages` are read-only. Other `dot.sh`
  commands change the user's real conversation: never run them to test.
- The interface is in English. Every user-facing string goes through
  `Strings.qml` and must exist in all six catalogs in `i18n/` (`en`, `fr`,
  `es`, `pt`, `de`, `it`), with the same keys.

## Marketplace rules

Every commit may become a marketplace snapshot, so keep it publishable:

- `manifest.json`, `README.md`, `LICENSE` and `preview.png` stay at the root.
  `preview.png` is rendered from `screenshots/preview.html` (the command is
  in its first lines), which frames `screenshots/panel.png`: render it again
  when either changes.
- The ID `pomartel.dot-companion` is permanent: never change it.
- No symlinks in the repository.
- No download piped to a shell, no unpinned remote code, no `sudo`, `pkexec`,
  sudoers rule or PID file in `/tmp`. Runtime state goes under
  `$XDG_RUNTIME_DIR`, `~/.cache/pomartel.dot-companion` or
  `~/.local/state/pomartel.dot-companion`.
- Never write the user's configuration files without explicit consent:
  settings go through the widget's `shell.json` entry, and the dictation
  shortcut is bound at run time with `hyprctl`, never in `bindings.lua`.
- The README documents every external dependency, installation, removal and
  what leaves the machine (**Privacy**). Update it with any such change.

## Versions and changelog

- The version follows Semantic Versioning and is `version` in
  `manifest.json`.
- Every user-visible change adds a line under `## Unreleased` in
  `CHANGELOG.md`, in the README's style.
- A release renames `Unreleased` to `X.Y.Z — YYYY-MM-DD`, adds an empty
  `Unreleased` above it, sets `version` in `manifest.json`, then tags the
  commit `vX.Y.Z` (annotated) and pushes the tag.
- The marketplace does not pick up a release by itself: submit its full
  commit SHA through the **Verify and publish a newer upstream commit** form
  (`verify-plugin.yml` in `omacom/omarchy-plugin-marketplace`). Until then the
  listing shows "Update unverified".

## Commits

Commit messages are in English and state the result as a sentence, such as
"The dictation shortcut can be held down to dictate, rather than pressed
twice".
