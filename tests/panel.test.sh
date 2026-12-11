#!/bin/bash
# Run the installed Omarchy QML components on a private, headless Wayland display.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
compositor=''
cleanup() {
  if [[ -n $compositor ]]; then kill "$compositor" 2>/dev/null || true; wait "$compositor" || true; fi
  rm -rf -- "$work"
}
trap cleanup EXIT
export XDG_RUNTIME_DIR=$work/run XDG_CACHE_HOME=$work/cache XDG_CONFIG_HOME=$work/xdg XDG_STATE_HOME=$work/state
export CODEX_HOME=$work/codex OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}
unset WAYLAND_DISPLAY DISPLAY SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE DOT_COMPANION_ACCOUNT
umask 077
mkdir -p "$work"/{config,bin,run,cache,codex}
for file in "$OMARCHY_PATH"/shell/*; do
  [[ ${file##*/} == shell.qml ]] || ln -s "$file" "$work/config/"
done
ln -s "$repo" "$work/config/Dot"
cp "$repo/tests/PanelTest.qml" "$work/config/shell.qml"
mkdir -p "$XDG_CACHE_HOME/pomartel.dot-companion"
printf '%s\n' '{"account":"prior-login","room":"old","member":"dot","items":[{"id":"old","text":"old"}]}' >"$XDG_CACHE_HOME/pomartel.dot-companion/conversation.json"
mkdir -p "$XDG_STATE_HOME/pomartel.dot-companion"
printf '%s\n' '{"account":"prior-login","room":"old","member":"dot","text":"private draft"}' >"$XDG_STATE_HOME/pomartel.dot-companion/draft.json"
printf '%s\n' '{"tokens":{"account_id":"A","access_token":"fixture"}}' >"$CODEX_HOME/auth.json"

# Delay an older page past logout. Newly posted messages appear on the next
# page only when the test supplies their receipt IDs, as with a lagging read.
cat >"$work/bin/curl" <<'STUB'
#!/bin/bash
set -eu
account=$(sed -n 's/^ChatGPT-Account-Id: //p')
printf '%s\n' "${*: -1}" >>"$XDG_RUNTIME_DIR/requests"
if [[ -s $XDG_RUNTIME_DIR/deny && ( ${*: -1} == */messages || ${*: -1} == */files ) ]]; then
  printf '{}\n401'
  exit 0
fi
case ${*: -1} in
  */rooms/"$account"/files/shared)
    jq -nc --arg a "$account" '{download_url:("https://files.oaiusercontent.com/test/" + $a), name:"test.txt"}' ;;
  https://files.oaiusercontent.com/test/*)
    while [[ $1 != --output ]]; do shift; done
    wait-release "${*: -1}"
    echo fixture >"$2"
    exit 0 ;;
  https://pics.test/preview)
    [[ -z $account ]] || exit 22
    while [[ $1 != --output ]]; do shift; done
    cp "$TEST_PICTURE" "$2"
    exit 0 ;;
  */backend-api/test-picture/*)
    [[ ${*: -1} == */late ]] || exit 22
    # This picture cannot finish before the test sees the text.
    for _ in {1..100}; do
      [[ ! -e $XDG_RUNTIME_DIR/release-picture ]] || break
      sleep 0.05
    done
    [[ -e $XDG_RUNTIME_DIR/release-picture ]] || exit 22
    while [[ $1 != --output ]]; do shift; done
    cp "$TEST_PICTURE" "$2"
    exit 0 ;;
  */tbo/primary)
    jq -nc --arg a "$account" '{selection:{available:true,messaging_room_id:$a,aeon_id:"aeon"},profile:{display_name:$a}}' ;;
  */messaging/rooms/"$account")
    jq -nc --arg a "$account" '{type:"DM",id:$a,app_source:"chatgpt:messaging",aeon_id:"aeon",members:[{aeon_id:"aeon",account_user_id:"dot"}]}' ;;
  */rooms/"$account"/messages\?*)
    if [[ ${*: -1} == *before=* ]]; then sleep 1.5; fi
    stage=0
    if [[ -s $XDG_RUNTIME_DIR/reply-stage ]]; then stage=$(<"$XDG_RUNTIME_DIR/reply-stage"); fi
    if [[ $stage == 3 ]]; then
      jq -nc '{items:[{id:"photos", account_user_id:"dot",created_at:"2026-01-01T00:00:03Z",
        content:{text:"Pictures follow ![Preview](https://pics.test/preview)",attachments:[("a","b","c","d","late") as $id |
          {type:"file",attachment_id:$id,file:{name:$id,mime_type:"image/png",
            download_url:("https://chatgpt.com/backend-api/test-picture/" + $id)}}]}}]}'
      printf '\n200'
      exit 0
    fi
    jq -nc --arg a "$account" --argjson stage "$stage" '
      def reply($id; $at; $text): {id:$id, account_user_id:"dot", created_at:$at, content:{text:$text}};
      {items: ([{id:$a, account_user_id:"me",created_at:"2026-01-01T00:00:00Z",content:{text:"same"}}] +
        ([reply("rephrase"; "2026-01-01T00:00:01Z"; "Rephrased question."),
          reply("final"; "2026-01-01T00:00:02Z"; "Final answer.")][:$stage]))}' ;;
  */rooms/"$account"/messages)
    body=$(cat <&3)
    if [[ $(jq -r .content.text <<<"$body") == "Retry this draft" ]]; then exit 6; fi
    jq -r .content.text <<<"$body" >>"$XDG_RUNTIME_DIR/sent"
    jq -c '.content.attachments // empty' <<<"$body" >>"$XDG_RUNTIME_DIR/attached"
    jq -c '{request_id,id:("sent-"+.request_id)}' <<<"$body" ;;
  */rooms/"$account"/files)
    id=CalpicoFile_t
    if [[ $* =~ (batch[0-9]+)\.txt ]]; then
      id=${BASH_REMATCH[1]}
      wait-release "$id"
    fi
    jq -nc --arg id "$id" '{file_id:$id}' ;;
  */rooms/"$account"/messages/*/reactions)
    method=POST
    for arg in "$@"; do if [[ ${previous:-} == --request ]]; then method=$arg; fi; previous=$arg; done
    printf '%s %s %s\n' "$method" "${*: -1}" "$(cat <&3)" >>"$XDG_RUNTIME_DIR/reactions"
    # The reaction to "refused" is not saved.
    [[ ${*: -1} != */refused/reactions ]] || exit 22
    echo '{}' ;;
  *) exit 22 ;;
esac
printf '\n200'
STUB
# What the plugin would show on the desktop.
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"$XDG_RUNTIME_DIR/notifications"\n' >"$work/bin/notify-send"
# Omarchy's dictation, set to Hex: it notes each call, and fails to start
# once the test asks it to.
cat >"$work/bin/omarchy-dictation" <<'STUB'
#!/bin/bash
printf '%s\n' "$1" >>"$XDG_RUNTIME_DIR/dictation"
if [[ $1 == start && -e $XDG_RUNTIME_DIR/dictation-fails ]]; then echo 'No microphone.' >&2; exit 1; fi
STUB
# Hold the picker, screenshot and both downloads until the test changes
# accounts. No file chooser, screen capture or desktop app runs for real.
cat >"$work/bin/wait-release" <<'STUB'
#!/bin/bash
name=${1##*/}
echo "$name started" >>"$XDG_RUNTIME_DIR/events"
for _ in {1..200}; do
  if [[ -e $XDG_RUNTIME_DIR/release-$name ]]; then
    echo "$name finished" >>"$XDG_RUNTIME_DIR/events"
    exit 0
  fi
  sleep 0.05
done
exit 1
STUB
cat >"$work/bin/omarchy-file-select" <<'STUB'
#!/bin/bash
wait-release picker && echo "$XDG_RUNTIME_DIR/fixture.txt"
STUB
cat >"$work/bin/omasnap" <<'STUB'
#!/bin/bash
wait-release shot && cp "$TEST_PICTURE" "$OMASNAP_SCREENSHOT_DIR/test.png"
STUB
cat >"$work/bin/xdg-open" <<'STUB'
#!/bin/bash
echo "opened $1" >>"$XDG_RUNTIME_DIR/events"
STUB
echo fixture >"$XDG_RUNTIME_DIR/fixture.txt"
for i in {1..16}; do echo fixture >"$XDG_RUNTIME_DIR/batch$i.txt"; done
chmod +x "$work/bin/"*
mkdir -p "$XDG_CONFIG_HOME/omarchy/defaults"
echo hex >"$XDG_CONFIG_HOME/omarchy/defaults/dictation"
export PATH="$work/bin:$PATH" TEST_PICTURE="$repo/reactions/check.png"
printf '%s\n' 'output * mode 1200x800' >"$work/sway.conf"
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 sway -c "$work/sway.conf" >"$work/sway.log" 2>&1 &
compositor=$!
for _ in {1..100}; do
  for socket in "$XDG_RUNTIME_DIR"/wayland-*; do
    if [[ -S $socket ]]; then export WAYLAND_DISPLAY=${socket##*/}; break 2; fi
  done
  sleep 0.05
done
[[ -n ${WAYLAND_DISPLAY:-} ]] || { cat "$work/sway.log"; exit 1; }
export QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME='' QT_STYLE_OVERRIDE=''
if ! timeout 45s qs -p "$work/config" --no-color >"$work/qs.log" 2>&1 || ! grep -q 'PANEL TEST PASSED' "$work/qs.log"; then
  cat "$work/qs.log"; exit 1
fi
cp "$XDG_RUNTIME_DIR/sent" "$work/sent-before-restart"
rm "$XDG_CACHE_HOME/pomartel.dot-companion/conversation.json"
if ! DOT_COMPANION_TEST_RESTART=1 timeout 15s qs -p "$work/config" --no-color >"$work/qs.log" 2>&1 \
    || ! grep -q 'DRAFT RESTART TEST PASSED' "$work/qs.log"; then
  cat "$work/qs.log"; exit 1
fi
cmp "$XDG_RUNTIME_DIR/sent" "$work/sent-before-restart"
printf '%s\n' '{"tokens":{"account_id":"A","access_token":"fixture"}}' >"$CODEX_HOME/auth.json"
rm -f "$XDG_RUNTIME_DIR/dictation-fails"
: >"$XDG_RUNTIME_DIR/requests"
: >"$XDG_RUNTIME_DIR/dictation"
if ! DOT_COMPANION_TEST_SESSION=1 timeout 30s qs -p "$work/config" --no-color >"$work/qs.log" 2>&1 \
    || ! grep -q 'SESSION TEST PASSED' "$work/qs.log"; then
  cat "$work/qs.log"; exit 1
fi
cmp "$XDG_RUNTIME_DIR/sent" "$work/sent-before-restart"
test -s "$XDG_RUNTIME_DIR/fixture.txt"
test -z "$(find "$XDG_CACHE_HOME/pomartel.dot-companion/accounts" -path '*/outgoing/*.png' -print -quit)"
echo 'Panel tests passed.'
