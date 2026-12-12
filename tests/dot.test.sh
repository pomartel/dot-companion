#!/bin/bash
# bash tests/dot.test.sh
# Runs dot.sh against a pretend ChatGPT: a `curl` that answers from here.
set -uo pipefail
dot=$(cd "$(dirname "$0")/.." && pwd)/dot.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/codex"
export PATH=$work/bin:$PATH CODEX_HOME=$work/codex XDG_CACHE_HOME=$work/cache LOG=$work/log STATUS=$work/status
export XDG_STATE_HOME=$work/state
export RENEWAL=$work/renewal RENEWED=$work/renewed REACTED=$work/reacted POSTED=$work/posted FORM=$work/form

cat >"$work/bin/curl" <<'STUB'
#!/bin/bash
url=${*: -1}
input=$(cat) # the session's headers
printf '%s %s\n' "$url" "$(sed -n 's/^Authorization: Bearer //p' <<<"$input")" >>"$LOG"
output='' method=GET
while (($# > 1)); do
  if [[ $1 == --output ]]; then output=$2; fi
  if [[ $1 == --data-binary && $method == GET ]]; then method=POST; fi
  if [[ $1 == --request ]]; then method=$2; fi
  if [[ $1 == --form ]]; then method=POST; printf '%s\n' "$2" >"$FORM"; fi
  shift
done
# One status a line, the last one for every request after it.
status=$(head -n 1 "$STATUS")
if (($(wc -l <"$STATUS") > 1)); then sed -i 1d "$STATUS"; fi
# "exit N": curl fails as it does offline.
if [[ $status == exit* ]]; then exit "${status#exit}"; fi
# Codex has no sheet for the owl.
if [[ $url == */codex/pets/v1/hoots-* ]]; then exit 22; fi
if [[ -n $output && $url == */assets/@(fireball|hoots)-spritesheet-v*.webp ]]; then
  # The header of a WebP as large as chatgpt.com's sheets: 1536 by 2288.
  printf 'RIFF\x1a\x00\x00\x00WEBPVP8L\x0d\x00\x00\x00\x2f\xff\xc5\x3b\x02\x00\x00\x00\x00\x00' >"$output"
  exit 0
fi
if [[ -n $output && $url == *.webp ]]; then
  # The smallest WebP there is.
  base64 -d <<<'UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==' >"$output"
  exit 0
fi
if [[ -n $output ]]; then
  # The smallest PNG there is.
  base64 -d <<<'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==' >"$output"
  exit 0
fi
case $url in
  */tbo/primary) body='{"selection":{"available":true,"messaging_room_id":"room1","aeon_id":"aeon1"},"profile":{"display_name":"Dac","avatar_url":"","avatar_type":"codex-pet","avatar_manifest":{"pet_id":"'"${PET:-fireball}"'"},"is_paused":false,"last_check_in_at":"2026-12-08T23:20:22.262108Z"}}' ;;
  */messaging/rooms/room1) body='{"type":"DM","app_source":"chatgpt:messaging","id":"'"${DOT_ROOM:-room1}"'","aeon_id":"aeon1","members":[{"aeon_id":"aeon1","account_user_id":"dot1"}]}' ;;
  # A send whose answer was lost is found in the conversation by its request.
  */messages\?limit=10) body=$(jq -c '{items: [{id: "found1", request_id: (if env.LOST == "yes" then .request_id else "other" end)}]}' "$POSTED") ;;
  */messages\?*)
    if [[ -n ${ROUNDTRIP:-} ]]; then
      body=$(jq -c '{items:[{id:"echo", account_user_id:"me",created_at:"2026-01-01T00:00:00Z",
        content:(.content | .attachments |= map(. + {attachment_id:.file_id,file:{name:.file_id}}))}]}' "$POSTED")
    else
      body='{"items":[
    {"id":"m2","account_user_id":"dot1","created_at":"2026-01-01T00:00:02Z","content":{"text":"hello\n\n![A bear](<https://pics.test/bear.jpg>)"},
      "reactions":{"me":"👍","dot1":"❤️","x":5}},
    {"id":"m1","account_user_id":"me","created_at":"2026-01-01T00:00:01Z","content":{"text":"hi"}},
    {"id":"m3","account_user_id":"me","created_at":"2026-01-01T00:00:03Z","deleted_at":"x","content":{"text":"gone"}},
    {"id":"m4","account_user_id":"me","created_at":"2026-01-01T00:00:04Z","content":{"text":"  "}},
    {"id":"m5","account_user_id":"dot1","created_at":"2026-01-01T00:00:05Z","content":{"text":"","attachments":[
      {"attachment_id":"att1","type":"file","file":{"name":"a.png","mime_type":"image/png","download_url":"https://chatgpt.com/backend-api/estuary/x","image_metadata":{"width":4,"height":2}}},
      {"attachment_id":"att2","type":"file","file_id":"CalpicoFile_a","file":{"name":"a.pdf","mime_type":"application/pdf","download_url":"https://chatgpt.com/backend-api/estuary/y"}},
      {"attachment_id":"att3","type":"link","url":"https://a.test/","title":"A"},
      {"attachment_id":"att4","type":"call","duration_ms":93040},
      {"attachment_id":"att5","type":"file","file":{"name":"b.png","mime_type":"image/png","download_url":"https://elsewhere.test/b.png"}},
      {"attachment_id":"bad id","type":"link","url":"https://a.test/"}]}}]}'
    fi ;;
  */messages) tee "$POSTED" </dev/fd/3 >/dev/null; body=$(jq -c '{request_id, id: "sent1"}' "$POSTED")
    if [[ ${LOST:-} ]]; then body='{}'; fi ;;
  # Where a sent file is now, as chatgpt.com asks when it opens one.
  */files/CalpicoFile_a) body='{"download_url":"https://files.oaiusercontent.com/f/raw?sig=x","name":"../.My\u0007 notes","mime_type":"text/plain"}' ;;
  */files/CalpicoFile_evil) body='{"download_url":"https://evil.test/raw","name":"x"}' ;;
  */files) body='{"id":"CalpicoFile_abc","file_id":"CalpicoFile_abc","status":"UPLOADED"}' ;;
  */reactions)
    if [[ $method == POST ]]; then printf '%s %s\n' "$method" "$(cat /dev/fd/3)"; else echo "$method"; fi >>"$REACTED"
    body='{}' ;;
  https://chatgpt.com/) body='<script src="/cdn/assets/x/assets/1.a.js"></script><script src="/cdn/assets/x/assets/2.b.js"></script><script src="/cdn/assets/../evil.js"></script>' ;;
  */assets/2.b.js) body='d={fireball:c.p+"assets/fireball-spritesheet-v5.864d94523f.webp",hoots:c.p+"assets/hoots-spritesheet-v8.52075ad356.webp",rocky:c.p+"assets/rocky-spritesheet-v5.03e1d8b0f2.webp"}' ;;
  *) body='{}' ;;
esac
printf '%s\n%s' "$body" "$status"
STUB
printf '#!/bin/bash\n' >"$work/bin/omarchy-shell"
# The search for chatgpt.com's sheet goes on in the background: here it is
# run on its own.
printf '#!/bin/bash\necho "$*" >>"%s/spawned"\n' "$work" >"$work/bin/setsid"
chmod +x "$work/bin/curl" "$work/bin/omarchy-shell" "$work/bin/setsid"

# A pretend Codex app server: asked to renew, it writes the tokens in RENEWED
# to its own file. RENEWED holding "offline" keeps the session, as Codex does
# without a network; missing, Codex holds none. STUCK=yes renews, then
# ignores both the end of its input and SIGTERM.
cat >"$work/bin/codex" <<'STUB'
#!/bin/bash
[[ $1 == app-server ]] || exit 2
[[ ${STUCK:-} == yes ]] && trap '' TERM
while IFS= read -r line; do
  [[ $(jq -r .id <<<"$line") == 2 ]] || continue
  jq -c '{home: env.CODEX_HOME} + .params' <<<"$line" >"$RENEWAL"
  account='{"type":"chatgpt"}'
  if [[ $(cat "$RENEWED" 2>/dev/null) == offline ]]; then :
  elif [[ -s $RENEWED ]]; then
    jq --slurpfile new "$RENEWED" '.tokens += $new[0] | .last_refresh = "2026-12-12T00:00:00Z"' \
      "$CODEX_HOME/auth.json" >"$CODEX_HOME/auth.new" && mv "$CODEX_HOME/auth.new" "$CODEX_HOME/auth.json"
  else account=null; fi
  printf '{"id":2,"result":{"account":%s}}\n' "$account"
done
if [[ ${STUCK:-} == yes ]]; then echo $$ >"$RENEWAL.pid"; while :; do sleep 1; done; fi
STUB
chmod +x "$work/bin/codex"

failed=0
check() { # NAME EXPECTED ACTUAL
  if [[ $2 == "$3" ]]; then return; fi
  printf 'FAIL %s: expected %s, got %s\n' "$1" "$2" "$3"
  failed=1
}
requests() { wc -l <"$LOG" 2>/dev/null || echo 0; }
run() { : >"$LOG"; out=$("$dot" "$@" 2>"$work/err"); rc=$?; }

echo 200 >"$STATUS"
run messages
check "no session" 3 "$rc"
check "no session asks nothing" 0 "$(requests)"
run check
check "check without a session" 3 "$rc"
check "check without a session says so" "Dot: Sign in to ChatGPT with Codex." "$(cat "$work/err")"
for args in '' 'nope' 'messages-all'; do
  run $args
  check "usage for '$args'" "2 0" "$rc $(requests)"
  check "usage for '$args' names the commands" 1 "$(grep -c '^Usage: dot.sh send .* | check$' "$work/err")"
done

signed_in() { printf '{"auth_mode":"chatgpt","tokens":{"access_token":"t","account_id":"a","refresh_token":"r","id_token":"i"}}' >"$CODEX_HOME/auth.json"; }
run context
check "missing session is not proof of logout" 'null true' "$(jq -r '[.account,.missing] | map(tostring) | join(" ")' <<<"$out")"
for bad in '' '{' '[]' '{}{}' '{"tokens":{"account_id":"A"}}' '{"auth_mode":"chatgpt"}'; do
  printf '%s' "$bad" >"$CODEX_HOME/auth.json"
  run context
  check "indeterminate session $bad" 'null' "$(jq -c .account <<<"$out")"
done
echo '{}' >"$CODEX_HOME/auth.json"
run context
check "valid sign-out" '""' "$(jq -c .account <<<"$out")"
signed_in
mkdir -p "$XDG_CACHE_HOME/pomartel.dot-companion/files" "$XDG_CACHE_HOME/pomartel.dot-companion/rooms/r"
touch "$XDG_CACHE_HOME/pomartel.dot-companion/avatar"
run context
check "legacy shared images removed" "accounts" "$(find "$XDG_CACHE_HOME/pomartel.dot-companion" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort | paste -sd' ')"
account=$(jq -er .account <<<"$out")
cache=$XDG_CACHE_HOME/pomartel.dot-companion
private=$cache/accounts/$account
check "local session identity" 64 "${#account}"
check "context makes no requests" 0 "$(requests)"
DOT_COMPANION_ACCOUNT="different" run send-receipt --room room1 hello
check "stale account blocks the send" 4 "$rc"
check "stale account makes no requests" 0 "$(requests)"
run send-receipt --room room1 hello
check "widget receives the server id and room" '{"id":"sent1","room":"room1"}' "$out"
# Different people can sign in under the same workspace account_id.
for who in first second; do
  claim=$(jq -cn --arg who "$who" '{sub:$who}' | base64 -w0)
  jq --arg jwt "test.$claim.test" '.tokens.id_token=$jwt' "$CODEX_HOME/auth.json" >"$work/auth"
  mv "$work/auth" "$CODEX_HOME/auth.json"
  run context
  key=$(jq -er .account <<<"$out")
  if [[ $who == first ]]; then first=$key; else check "distinct users in a workspace" no "$([[ $first == "$key" ]] && echo yes || echo no)"; fi
done
signed_in
run page
check "a new panel page waits only for room and messages" "0 3" "$rc $(requests)"
check "the panel skips unused presence fields" '{"paused":false}' "$(head -n1 <<<"$out" | jq -c .presence)"
check "the conversation does not carry download addresses" 0 "$(head -n1 <<<"$out" | grep -Ec 'pics.test|estuary')"
check "missing media queued separately, excluding the untrusted attachment" \
  'pet:fireball gaze:fireball image:m2~md0 image:att1' "$(tail -n+2 <<<"$out" | cut -f1-2 | tr '\t' ':' | paste -sd' ')"
run page room1 dot1 m1
check "an older page does not wait for images" "0 1 2" "$rc $(requests) $(grep -c '^image' <<<"$out")"
run media room1 image att5 <<<'https://elsewhere.test/b.png'
check "worker rejects a third-party attachment" "1 0" "$rc $(requests)"
DOT_COMPANION_ACCOUNT=different run media room1 image att1 <<<'https://chatgpt.com/backend-api/estuary/x'
check "worker refuses a changed account" "4 0" "$rc $(requests)"
run media room1 avatar avatar <<<'https://files.oaiusercontent.com/avatar'
check "first avatar" "0 changed" "$rc $out"
run media room1 avatar avatar <<<'https://files.oaiusercontent.com/avatar?signature=new'
check "identical avatar, new URL" "0 " "$rc $out"
run messages
check "messages" 0 "$rc"
check "raw page bounds include filtered messages" '{"oldest":"2026-01-01T00:00:01Z","full":false,"deleted":["m3"]}' "$(jq -c .window <<<"$out")"
check "messages reply" '{"room":"room1","member":"dot1","name":"Dac","ids":"m1,m2,m5","dot":[false,true,true]}' \
  "$(jq -c '{room, member, name, ids: ([.items[].id] | join(",")), dot: [.items[].dot]}' <<<"$out")"
check "what came with a message" "[{\"kind\":\"image\",\"id\":\"att1\",\"name\":\"a.png\",\"file\":\"\",\"w\":4,\"h\":2,\"path\":\"$private/rooms/room1/files/att1\"},{\"kind\":\"file\",\"id\":\"att2\",\"name\":\"a.pdf\",\"file\":\"CalpicoFile_a\",\"w\":0,\"h\":0},{\"kind\":\"link\",\"id\":\"att3\",\"name\":\"A\",\"url\":\"https://a.test/\"},{\"kind\":\"call\",\"id\":\"att4\",\"name\":\"\",\"seconds\":93},{\"kind\":\"image\",\"id\":\"att5\",\"name\":\"b.png\",\"file\":\"\",\"w\":0,\"h\":0,\"path\":\"$private/rooms/room1/files/att5\"}]" \
  "$(jq -c '.items[2].files' <<<"$out")"
check "an image in the text comes as one sent" "\"hello\" [{\"kind\":\"image\",\"preview\":true,\"id\":\"m2~md0\",\"name\":\"A bear\",\"w\":0,\"h\":0,\"path\":\"$private/rooms/room1/files/m2~md0\"}]" \
  "$(jq -c '.items[1] | (.text | rtrimstr("\n\n")), .files' <<<"$out" | paste -sd' ')"
check "standalone reads leave external images alone" 0 "$(grep -c pics.test "$LOG")"
check "messages finds the room, then gets the pet and ChatGPT images" 5 "$(requests)"
check "the pet's frames" "$work/cache/pomartel.dot-companion/pet-fireball.webp image/webp" \
  "$(jq -r .pet <<<"$out") $(file --brief --mime-type "$work/cache/pomartel.dot-companion/pet-fireball.webp")"
check "the pet's frames come from OpenAI, without the session" "https://persistent.oaistatic.com/codex/pets/v1/fireball-spritesheet-v4.webp " \
  "$(grep spritesheet "$LOG")"
check "a read starts looking for chatgpt.com's sheet, once a week" "-f $dot gaze fireball" "$(cat "$work/spawned")"
check "chatgpt.com's sheet is looked for without the session, in the script that names it" \
  "https://chatgpt.com/ |https://chatgpt.com/cdn/assets/x/assets/1.a.js |https://chatgpt.com/cdn/assets/x/assets/2.b.js |https://chatgpt.com/cdn/assets/x/assets/fireball-spritesheet-v5.864d94523f.webp " \
  "$(: >"$LOG"; "$dot" gaze fireball; grep -v '^$' "$LOG" | paste -sd'|')"
check "the script that named it is read first next time" "https://chatgpt.com/cdn/assets/x/assets/2.b.js " \
  "$(: >"$LOG"; "$dot" gaze fireball; sed -n 2p "$LOG")"
run messages
check "a read prefers chatgpt.com's sheet once found, and looks no more that week" \
  "$work/cache/pomartel.dot-companion/pet-fireball.gaze.webp 1" "$(jq -r .pet <<<"$out") $(wc -l <"$work/spawned")"
check "a sheet of another size is not kept" 1 "$("$dot" gaze rocky; echo $?)"
check "a sheet not found is looked for again the next day" 1 \
  "$(find "$work/cache/pomartel.dot-companion/pet-rocky.gaze.checked" -mtime +5 | wc -l)"
: >"$work/spawned"
PET=hoots run messages
check "a pet Codex has no sheet for gets chatgpt.com's at once" \
  "$work/cache/pomartel.dot-companion/pet-hoots.gaze.webp 0" "$(jq -r .pet <<<"$out") $(wc -l <"$work/spawned")"
check "an image from ChatGPT is kept" image/png "$(file --brief --mime-type "$private/rooms/room1/files/att1")"
check "an image from elsewhere is not asked for" 0 "$(find "$private/rooms/room1/files" -name att5 | wc -l)"
check "reactions, the user's and the Dot's" '[{"emoji":"👍","mine":true},{"emoji":"❤️","mine":false}]' "$(jq -c '.items[1].reactions' <<<"$out")"
check "how the Dot is doing" '{"paused":false,"seen":"2026-12-08T23:20:22.262108Z"}' "$(jq -c .presence <<<"$out")"
run messages room1 dot1
check "a kept image is not asked for again" 1 "$(requests)"
check "a quick read does not say how the Dot is doing" null "$(jq -c .presence <<<"$out")"

run messages room1 dot1 m1
check "older page" 0 "$rc"
check "older page is one request" 1 "$(requests)"
check "older page asks before" 1 "$(grep -c 'before=m1' "$LOG")"

run messages 'room1;x' dot1
check "a bad room is looked up again" 3 "$(requests)"

run check
check "check" "0 Connection to the Dot verified." "$rc $out"
check "check finds the room and nothing more" "https://chatgpt.com/backend-api/tbo/primary|https://chatgpt.com/backend-api/messaging/rooms/room1" \
  "$(cut -d' ' -f1 "$LOG" | paste -sd'|')"
DOT_ROOM=other run check
check "check of a room that is not the Dot's" 1 "$rc"
check "check of a room that is not the Dot's says so" "Dot: The conversation does not belong to the primary Dot." "$(cat "$work/err")"
run send - <<<"from stdin"
check "send reads standard input" 0 "$rc"
check "standard input is what goes out" "from stdin" "$(jq -r .content.text "$work/posted")"
run send --room room1 hello
check "send to a known room" 0 "$rc"
check "send to a known room is one request" 1 "$(requests)"
run send hello there
check "send" 0 "$rc"
check "send checks the room" 3 "$(requests)"
run send '   '
check "blank message" 1 "$rc"

# Files go into the room first, as chatgpt.com puts them there, and the
# message names them.
printf 'a picture' >"$work/My \"shot\";1.png"
run upload --room room1 "$work/My \"shot\";1.png"
check "upload" '0 {"id":"CalpicoFile_abc","room":"room1"}' "$rc $out"
check "upload is one request" 1 "$(requests)"
check "upload goes to the room's files" "https://chatgpt.com/backend-api/messaging/rooms/room1/files" "$(cut -d' ' -f1 "$LOG")"
check "upload names the file without its quote" "file=@\"$work/My \\\"shot\\\";1.png\";filename=\"My shot;1.png\";type=text/plain" "$(cat "$work/form")"
run upload
check "upload without a file" "1 0" "$rc $(requests)"
: >"$work/empty"
run upload --room room1 "$work/empty"
check "an empty file is not sent" "1 0" "$rc $(requests)"
run send --room room1 --attach CalpicoFile_abc --attach CalpicoFile_def ''
check "files without text" 0 "$rc"
check "the message names its files" '[{"type":"file","file_id":"CalpicoFile_abc"},{"type":"file","file_id":"CalpicoFile_def"}]' \
  "$(jq -c .content.attachments "$work/posted")"
run send --room room1 hello
check "a message without files names none" null "$(jq -c .content.attachments "$work/posted")"
LOST=yes run send-receipt --room room1 --attach CalpicoFile_abc hello
check "a send whose answer was lost is found in the conversation" '0 {"id":"found1","room":"room1"} 2' "$rc $out $(requests)"
LOST=no run send-receipt --room room1 hello
check "a send not found in the conversation" "1 4" "$rc $(requests)"
run file room1 CalpicoFile_a
saved="$private/rooms/room1/downloads/CalpicoFile_a/My notes"
check "a sent file is downloaded under its own name" "0 $saved" "$rc $out"
check "a sent file is asked where it is, then fetched" 2 "$(requests)"
check "the session goes to ChatGPT only" "t|" "$(cut -d' ' -f2- "$LOG" | paste -sd'|')"
check "a sent file is kept" image/png "$(file --brief --mime-type "$saved")"
run file room1 CalpicoFile_a
check "a file already here is not fetched again" "0 1" "$rc $(requests)"
run file room1 CalpicoFile_evil
check "a file from elsewhere is not fetched" "1 1" "$rc $(requests)"
run file room1 '../x'
check "a bad file id is not asked for" "1 0" "$rc $(requests)"
run send --room room1 --attach 'bad id' hello
check "a bad file id" "1 0" "$rc $(requests)"

run react room1 m2 '🦄'
check "a reaction not among the six" "1 0" "$rc $(requests)"
check "a reaction not among the six says which are" "Dot: Give one of ❤️ 👍 👎 ‼️ 😂 ✅." "$(cat "$work/err")"
run react 'room1;x' m2 '👍'
check "a reaction to a bad room" "1 0" "$rc $(requests)"
run react room1 'm2 x' '👍'
check "a reaction to a bad message" "1 0" "$rc $(requests)"
run unreact room1
check "taking back without a message" "1 0" "$rc $(requests)"
: >"$REACTED"
for emoji in '❤️' '👍' '👎' '‼️' '😂' '✅'; do
  run react room1 m2 "$emoji"
  check "react with $emoji" 0 "$rc"
done
check "each reaction is posted" '❤️ 👍 👎 ‼️ 😂 ✅' "$(sed 's/^POST //' "$REACTED" | jq -r .reaction | paste -sd' ')"
check "a reaction goes to its message, with the session" "https://chatgpt.com/backend-api/messaging/rooms/room1/messages/m2/reactions t" "$(cat "$LOG")"
: >"$REACTED"
run unreact room1 m2
check "taking back a reaction" 0 "$rc"
check "taking back deletes, with nothing posted" DELETE "$(cat "$REACTED")"
check "taking back goes to the message" "https://chatgpt.com/backend-api/messaging/rooms/room1/messages/m2/reactions t" "$(cat "$LOG")"

echo 401 >"$STATUS"
run messages room1 dot1
check "refused session, and no renewal" 3 "$rc"

printf '401\n200\n' >"$STATUS"
printf '{"access_token":"t2","refresh_token":"r2","id_token":"i2"}' >"$RENEWED"
run messages room1 dot1
check "renewed session" 0 "$rc"
check "Codex renews its own session" "{\"home\":\"$CODEX_HOME\",\"refreshToken\":true}" "$(cat "$RENEWAL")"
check "Codex keeps the renewed session" '{"access_token":"t2","account_id":"a","refresh_token":"r2","id_token":"i2"}' \
  "$(jq -c .tokens "$CODEX_HOME/auth.json")"
check "the request goes again with it" "t t2" "$(grep '/messages?' "$LOG" | cut -d' ' -f2 | paste -sd' ')"

signed_in
printf '401\n200\n' >"$STATUS"
run page
check "the entire page reuses the renewed session" "0 4 t t2 t2 t2" \
  "$rc $(requests) $(grep '/backend-api/' "$LOG" | cut -d' ' -f2 | paste -sd' ')"
signed_in
printf '401\n200\n' >"$STATUS"
run send --room room1 hello
check "send after a renewal" 0 "$rc"
check "send after a renewal posts the message again" 2 "$(requests)"

signed_in
printf '401\n401\n' >"$STATUS"
run messages room1 dot1
check "renewed session refused too" 3 "$rc"
signed_in
echo 500 >"$STATUS"
run messages room1 dot1
check "server error" 1 "$rc"
run send --room room1 hello
check "unconfirmed send" 1 "$rc"
run react room1 m2 '👍'
check "a reaction refused" 1 "$rc"
check "a reaction refused says so" "Dot: The reaction was not saved." "$(cat "$work/err")"
run unreact room1 m2
check "a reaction not taken back" 1 "$rc"
check "a reaction not taken back says so" "Dot: The reaction was not taken back." "$(cat "$work/err")"

# Offline: a quiet exit 5, without curl's own words.
echo exit6 >"$STATUS"
run messages room1 dot1
check "offline read" 5 "$rc"
check "offline says so" "Dot: No network connection." "$(cat "$work/err")"
run send --room room1 hello
check "offline send" 5 "$rc"
run react room1 m2 '👍'
check "offline reaction" 5 "$rc"
signed_in
printf '401\n200\n' >"$STATUS"
: >"$REACTED"
run react room1 m2 '👍'
check "a reaction after a renewal is posted again" "0 2" "$rc $(grep -c '^POST' "$REACTED")"
signed_in
echo exit6 >"$STATUS"
echo exit28 >"$STATUS"
run messages room1 dot1
check "read timeout counts as offline" 5 "$rc"
run send --room room1 hello
check "send timeout may have gone out" 1 "$rc"
# A session renewed offline is not refused: it is tried again once back.
signed_in
echo 401 >"$STATUS"
echo offline >"$RENEWED"
run messages room1 dot1
check "renewal offline" 5 "$rc"
rm -f "$RENEWED"

# A Codex that will not quit is killed, and the renewal lock released.
signed_in
printf '401\n200\n' >"$STATUS"
printf '{"access_token":"t3"}' >"$RENEWED"
started=$SECONDS
STUCK=yes run messages room1 dot1
check "renewal with a stuck Codex, in under 15 seconds" "0 1" "$rc $(((SECONDS - started) < 15))"
check "a stuck Codex is killed" gone "$(kill -0 "$(cat "$RENEWAL.pid")" 2>/dev/null && echo alive || echo gone)"
check "the renewal lock is released" free "$(flock -n "$XDG_CACHE_HOME/pomartel.dot-companion/renew.lock" true && echo free)"
rm -f "$RENEWED"

echo 200 >"$STATUS"
run media room1 image m2~md0 <<<'https://pics.test/bear.jpg'
check "one requested preview, without the session" "0 https://pics.test/bear.jpg " "$rc $(cat "$LOG")"
for count in 6 7 10; do
  args=()
  for ((i=1; i<=count; i++)); do args+=(--attach "file$i"); done
  for text in 'files' '![a](https://a.test/1) ![b](https://a.test/2) ![c](https://a.test/3) ![d](https://a.test/4)'; do
    run send --room room1 "${args[@]}" "$text"
    check "send $count files" 0 "$rc"
    ROUNDTRIP=1 run page room1 dot1
    files=$(head -n1 <<<"$out" | jq -c '.items[0].files')
    check "read all $count files back" "$(jq -c '[.content.attachments[].file_id]' "$POSTED")" \
      "$(jq -c '[.[] | select(.kind=="file") | .file]' <<<"$files")"
    if [[ $text != files ]]; then check "independent previews" 4 "$(jq '[.[] | select(.preview)] | length' <<<"$files")"; fi
  done
done
DOT_COMPANION_ACCOUNT=$account run send "${args[@]}" --attach extra text
check "translated limit" "1 0 dot-error fileLimit 10" "$rc $(requests) $(cat "$work/err")"
: >"$work/empty"
DOT_COMPANION_ACCOUNT=$account run upload "$work/empty"
check "translated file error" "1 0 dot-error fileEmpty" "$rc $(requests) $(cat "$work/err")"
run upload "$work/empty"
check "standalone file error" "Dot: The file is empty." "$(cat "$work/err")"
for command in send send-receipt upload; do
  : >"$LOG"
  timeout 2 "$dot" "$command" --room 2>"$work/err"
  check "$command requires a room value" "2 0" "$? $(requests)"
done
run send --attach
check "missing attachment" "2 0" "$rc $(requests)"
run send --room --attach other
check "option instead of a value" "2 0" "$rc $(requests)"

# One local check covers every room, with an independent age for each file.
mkdir -p "$cache/rooms/legacy/files" "$cache/outgoing" "$private/rooms/other/downloads/doc"
echo "{\"account\":\"$account\",\"room\":\"legacy\"}" >"$cache/conversation.json"
touch "$cache/rooms/legacy/files/recent" "$cache/outgoing/new.png" "$work/original"
touch -d '2 days ago' "$cache/outgoing/old.png"
touch -d '31 days ago' "$private/rooms/other/downloads/doc/old"
touch -d '61 days ago' "$cache/rooms/legacy/files/old" "$private/rooms/other/avatar"
ln -s "$work/original" "$cache/outgoing/link"
rm -f "$private/.checked"
run context
check "age sweep" 0 "$rc"
check "expired files in all rooms" 0 "$(find "$private" -type f \( -name old -o -name old.png -o -path '*/other/avatar' \) | wc -l)"
for path in "$private/rooms/legacy/files/recent" "$private/outgoing/new.png" "$work/original"; do
  check "recent and original files remain" yes "$([[ -f $path ]] && echo yes)"
done
touch -d '3 days ago' "$private/outgoing/later.png"
run context
check "one sweep per hour" yes "$([[ -f $private/outgoing/later.png ]] && echo yes)"
echo '{' >"$CODEX_HOME/auth.json"
run context
check "uncertain identity keeps cache" yes "$([[ -d $private ]] && echo yes)"
printf '%s' '{"tokens":{"account_id":"B","access_token":"fixture"}}' >"$CODEX_HOME/auth.json"
run context
check "changing accounts removes all private media" yes "$([[ ! -e $private && -f $work/original ]] && echo yes)"
second=$cache/accounts/$(jq -er .account <<<"$out")
touch "$second/rooms/avatar"
echo '{}' >"$CODEX_HOME/auth.json"
run context
check "verified logout" yes "$([[ ! -e $second && -f $work/original ]] && echo yes)"

if ((failed)); then exit 1; fi
echo ok
