#!/bin/bash
# Talks to the primary ChatGPT Dot's conversation for the pomartel.dot-companion plugin.
#   dot.sh send [--room ROOM] [--attach FILE_ID]... TEXT | -
#                                   send a message (- reads standard input),
#                                   with files `upload` put in the room; ROOM
#                                   is one `messages` gave, already checked
#   dot.sh upload [--room ROOM] PATH
#                                   put a file in the conversation, for a
#                                   message to carry: prints its ID as JSON
#   dot.sh messages [ROOM MEMBER [BEFORE]]
#                                   print the latest messages as JSON, or the
#                                   ones before the message BEFORE; without
#                                   ROOM, also the Dot's name, its avatar and
#                                   the frames that animate it
#   dot.sh file ROOM FILE_ID        download a file sent in the conversation,
#                                   to open it: prints where it was put
#   dot.sh react ROOM MESSAGE EMOJI react to a message with one of the six
#                                   reactions, in place of the one there was
#   dot.sh unreact ROOM MESSAGE     take back the reaction to a message
#   dot.sh check                    verify the connection
# For the plugin itself:
#   dot.sh send-receipt ...         as send, but prints {id, room} of the
#                                   message sent, and does not tell the shell
#   dot.sh context                  print the signed-in account, hashed, and
#                                   where Codex keeps its session, as JSON,
#                                   without a request
#   dot.sh gaze PET                 look for the sheet that lets PET follow
#                                   the pointer, in the background
# Exits with 3 when Codex is not signed in to ChatGPT.
set +x
set -euo pipefail
umask 077

fail() {
  printf 'Dot: %s\n' "$*" >&2
  exit 1
}

# Codex keeps its ChatGPT session here: in CODEX_HOME, else in the home of
# the account Omarchy runs Codex as, else in ~/.codex.
auth_file=${CODEX_HOME:-}
if [[ -z $auth_file ]]; then auth_file=$(omarchy-agent-account-home codex 2>/dev/null) || auth_file=''; fi
auth_file=${auth_file:-$HOME/.codex}/auth.json
if [[ -L $auth_file ]]; then auth_file=$(realpath -- "$auth_file"); fi
cache=${XDG_CACHE_HOME:-$HOME/.cache}/pomartel.dot-companion

# Read identity and headers from the same snapshot. A workspace can have
# several users, so include the signed-in subject when Codex supplies it.
expected_account=${DOT_COMPANION_ACCOUNT:-}
read_session() {
  local snapshot identity
  snapshot=$(jq -er 'def subject: try (split(".")[1] | gsub("-"; "+") | gsub("_"; "/") | @base64d | fromjson | .sub) catch null;
    .tokens | select((.access_token // "") != "" and (.account_id // "") != "") |
    ((.id_token | subject) // (.access_token | subject) // "") as $user |
    ([.account_id, $user] | tojson), "Authorization: Bearer \(.access_token)\nChatGPT-Account-Id: \(.account_id)\nX-OpenAI-Expected-Account-Id: \(.account_id)"' \
    "$auth_file" 2>/dev/null) || return 3
  identity=$(sha256sum <<<"${snapshot%%$'\n'*}")
  account=${identity%% *}
  headers=${snapshot#*$'\n'}
  [[ -z $expected_account || $account == "$expected_account" ]] || return 4
  expected_account=$account
}

# Renews the session ChatGPT refused, the way Codex does, and writes it back
# for Codex to find. $1 is the session that was refused: when the file holds
# another by now, Codex or another request has renewed it already.
renew() {
  local lock ask reply fresh
  ask=$(jq -ce '{client_id: "app_EMoamEEZ73f0CkXaXp7hrann", grant_type: "refresh_token",
    refresh_token: (.tokens.refresh_token | strings | select(length > 0))}' "$auth_file" 2>/dev/null) || return 1
  mkdir -p "$cache" || return 1
  exec {lock}>>"$cache/renew.lock"
  flock -w 30 "$lock" || return 1
  read_session || { exec {lock}>&-; return 1; }
  if [[ $headers != "$1" ]]; then exec {lock}>&-; return 0; fi
  reply=$(curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 20 --max-filesize 1048576 \
    --header 'Content-Type: application/json' --data-binary @- \
    "${CODEX_REFRESH_TOKEN_URL_OVERRIDE:-https://auth.openai.com/oauth/token}" <<<"$ask") || {
    local code=$?
    exec {lock}>&-
    # Offline, the session is not refused: it is renewed once back.
    if unreached "$code"; then return 5; fi
    return 1
  }
  read_session || { exec {lock}>&-; return 1; }
  if [[ $headers != "$1" ]]; then exec {lock}>&-; return 0; fi
  fresh=$(umask 077 && mktemp -- "$auth_file.XXXXXX") || { exec {lock}>&-; return 1; }
  # The reply goes in on a descriptor: it holds the new session.
  if jq -e --slurpfile reply /dev/fd/3 --arg now "$(date -u +%Y-%m-%dT%H:%M:%S.%NZ)" '
      ($reply[0] | select(type == "object" and (.access_token | type == "string" and length > 0))) as $new |
      .tokens.access_token = $new.access_token |
      .tokens.id_token = ($new.id_token // .tokens.id_token) |
      .tokens.refresh_token = ($new.refresh_token // .tokens.refresh_token) |
      .last_refresh = $now' "$auth_file" 3<<<"$reply" >"$fresh" 2>/dev/null && mv -f -- "$fresh" "$auth_file"; then
    exec {lock}>&-
    return 0
  fi
  rm -f -- "$fresh"
  exec {lock}>&-
  return 1
}

# Whether curl's exit `code` says the request never reached OpenAI: the name
# did not resolve (6), nothing answered (7) or no secure connection was made
# (35). A read takes a timeout or a dropped connection the same way; a send
# does not, as its message may have gone out.
unreached() {
  case $1 in
    6|7|35) return 0 ;;
    28|52|56) [[ -z $request_body && ${#request_form[@]} -eq 0 ]] ;;
    *) return 1 ;;
  esac
}

# Prints the reply to a request; `request_body`, when set, is posted with it,
# and `request_form`, when set, as a form, a file's upload.
# Returns 3 when Codex holds no ChatGPT session or ChatGPT refuses the one it
# holds and a renewed one too, 5 without a network, 1 for any other failure.
request_body=''
request_form=()
request_time=15
# Set once the session is read up front: the first request goes out with it,
# without reading the file again.
session_read=''
request() {
  local reply try time=$request_time
  local -a body=()
  if [[ -n $request_body ]]; then body=(--header 'Content-Type: application/json' --data-binary @/dev/fd/3); fi
  if ((${#request_form[@]})); then body=("${request_form[@]}"); time=300; fi
  for try in 1 2; do
    if [[ -n $session_read ]]; then session_read=''; else read_session || return $?; fi
    # Standard input carries the session, another descriptor the message.
    reply=$(curl -q --silent --proto '=https' --max-redirs 0 --max-time "$time" --max-filesize 4194304 --header @- \
      --write-out '\n%{http_code}' "${body[@]}" "$@" <<<"$headers" 3<<<"$request_body") || {
      local code=$?
      if unreached "$code"; then return 5; fi
      return 1
    }
    case ${reply##*$'\n'} in
      2??) printf '%s\n' "${reply%$'\n'*}"; return 0 ;;
      401)
        ((try == 1)) || return 3
        renew "$headers" || { local renewal=$?; ((renewal == 5)) && return 5; return 3; } ;;
      *) return 1 ;;
    esac
  done
}

# Ends on a failed request: with status 3 when it was for want of a session.
stop() {
  if (( $1 == 4 )); then
    printf '%s\n' 'Dot: The active Codex account changed.' >&2
    exit 4
  fi
  if (( $1 == 3 )); then
    printf 'Dot: %s\n' 'Sign in to ChatGPT with Codex.' >&2
    exit 3
  fi
  if (( $1 == 5 )); then
    printf 'Dot: %s\n' 'No network connection.' >&2
    exit 5
  fi
  fail "$2"
}

api=https://chatgpt.com/backend-api
id_pattern='^[a-zA-Z0-9_~-]+$'

# Sets room and dot_member after checking the room is the primary Dot's DM,
# and from the Dot's profile, read at once: dot_name, avatar_url, pet_id and
# presence (whether it is paused and when it last checked in, as JSON).
find_room() {
  local primary identity details dot profile
  primary=$(request "$api/tbo/primary") ||
    stop $? 'The ChatGPT account of Codex could not be reached.'
  identity=$(jq -er '.selection | select(.available == true) |
    [.messaging_room_id, .aeon_id] | select(all(.[]; type == "string" and length > 0)) | @tsv' <<<"$primary") ||
    fail 'This account has no primary Dot available.'
  IFS=$'\t' read -r room dot <<<"$identity"
  # One line each, what would break a line made a space.
  profile=$(jq -r 'def line: tostring | gsub("[\u0000-\u001f\u007f]"; " ");
    .profile | (.display_name // "" | line), (.avatar_url // "" | line),
    (if .avatar_type == "codex-pet" then (.avatar_manifest.pet_id? // "" | line) else "" end),
    ({paused: (.is_paused == true or .is_admin_paused == true), seen: (.last_check_in_at // "" | tostring | .[:40])} | tojson)' \
    <<<"$primary" 2>/dev/null) || profile=''
  dot_name='' avatar_url='' pet_id='' presence=''
  { IFS= read -r dot_name; IFS= read -r avatar_url; IFS= read -r pet_id; IFS= read -r presence; } <<<"$profile" || true
  [[ $presence == '{'*'}' ]] || presence='{"paused":false,"seen":""}'
  [[ $room =~ $id_pattern ]] || fail 'Unexpected conversation identifier.'
  details=$(request "$api/messaging/rooms/$room") || stop $? 'The conversation with the Dot could not be verified.'
  dot_member=$(jq -er --arg room "$room" --arg dot "$dot" '
    select(.type == "DM" and .app_source == "chatgpt:messaging" and .id == $room and .aeon_id == $dot) |
    first(.members[]? | select(.aeon_id == $dot and (.account_user_id // "") != "") | .account_user_id)
  ' <<<"$details") || fail 'The conversation does not belong to the primary Dot.'
}

# Prints the path of the Dot's avatar, downloaded again since its address is
# temporary; prints nothing when there is none. The address comes from the
# network: only an image from OpenAI's file host is kept, and the ChatGPT
# session is never sent to that host.
fetch_avatar() {
  local url=$avatar_url dir file
  [[ $url =~ ^https://[a-z0-9.-]+\.oaiusercontent\.com/[^[:space:]]*$ ]] || return 0
  dir=$cache/rooms/$room
  file=$dir/avatar
  mkdir -p "$dir" || return 0
  if curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 10 --max-filesize 2097152 \
      --output "$file.$$" -- "$url" </dev/null 2>/dev/null &&
    [[ $(file --brief --mime-type "$file.$$") =~ ^image/(png|jpeg|webp|gif)$ ]]; then
    mv -f -- "$file.$$" "$file"
  else
    rm -f -- "$file.$$"
  fi
  if [[ -f $file ]]; then printf '%s\n' "$file"; fi
}

# Prints the path of the sheet of frames that animates the Dot, when its
# avatar is one of Codex's pets; prints nothing otherwise. OpenAI publishes the
# sheets for anyone: the session is not sent along. The sheet chatgpt.com
# draws, with two more rows where the pet looks around, is preferred once
# found: it is looked for in the background, once a week.
fetch_pet() {
  local pet=$pet_id file gaze checked due=''
  [[ $pet =~ ^[a-z0-9][a-z0-9-]{0,40}$ ]] || return 0
  file=$cache/pet-$pet.webp
  gaze=$cache/pet-$pet.gaze.webp
  checked=$cache/pet-$pet.gaze.checked
  mkdir -p "$cache" || return 0
  if [[ -z $(find "$checked" -mmin -10080 2>/dev/null) ]] && touch -- "$checked"; then due=1; fi
  if [[ -f $gaze ]]; then
    if [[ -n $due ]]; then setsid -f "$0" gaze "$pet" </dev/null >/dev/null 2>&1 || true; fi
    printf '%s\n' "$gaze"
    return 0
  fi
  if [[ ! -f $file ]]; then
    if curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 20 --max-filesize 8388608 \
        --output "$file.$$" -- "https://persistent.oaistatic.com/codex/pets/v1/$pet-spritesheet-v4.webp" </dev/null 2>/dev/null &&
      [[ $(file --brief --mime-type "$file.$$") == image/webp ]]; then
      mv -f -- "$file.$$" "$file"
    else
      rm -f -- "$file.$$"
    fi
  fi
  if [[ -n $due ]]; then
    if [[ -f $file ]]; then
      setsid -f "$0" gaze "$pet" </dev/null >/dev/null 2>&1 || true
    else
      # A pet Codex has no sheet for, the owl among them, is looked for at
      # once: without it, it would not move until the next read.
      "$0" gaze "$pet" </dev/null >/dev/null 2>&1 || true
      if [[ -f $gaze ]]; then printf '%s\n' "$gaze"; return 0; fi
    fi
  fi
  if [[ -f $file ]]; then printf '%s\n' "$file"; fi
}

# Prints the size of a WebP image as "width height", or nothing.
webp_size() {
  local -a b
  read -ra b < <(od -An -tu1 -v -N30 -- "$1" 2>/dev/null | tr -s ' \n' ' ')
  ((${#b[@]} == 30)) || return 0
  local chunk=${b[12]},${b[13]},${b[14]},${b[15]} v
  case $chunk in
    86,80,56,76) # VP8L
      v=$((b[21] | b[22] << 8 | b[23] << 16 | b[24] << 24))
      printf '%d %d\n' $(((v & 16383) + 1)) $((((v >> 14) & 16383) + 1)) ;;
    86,80,56,88) # VP8X
      printf '%d %d\n' $(((b[24] | b[25] << 8 | b[26] << 16) + 1)) $(((b[27] | b[28] << 8 | b[29] << 16) + 1)) ;;
    86,80,56,32) # VP8
      printf '%d %d\n' $(((b[26] | b[27] << 8) & 16383)) $(((b[28] | b[29] << 8) & 16383)) ;;
  esac
}

# Finds the sheet chatgpt.com draws `pet` from, eleven rows of frames where
# the last two have it look in sixteen directions, and keeps it. Its address
# changes with every release of the site: the page names its scripts, one of
# them the sheets. Only addresses on chatgpt.com are followed, without the
# session. Whatever fails leaves the sheet kept before, if any.
find_gaze() {
  local pet=$1
  local site=https://chatgpt.com page script asset base found='' file=$cache/pet-$1.gaze.webp
  local remembered=$cache/pet-gaze.script
  local -a scripts=()
  [[ $pet =~ ^[a-z0-9][a-z0-9-]{0,40}$ ]] || return 1
  mkdir -p "$cache" || return 1
  get() { curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 20 --max-filesize 16777216 "$@" </dev/null 2>/dev/null; }
  page=$(get -- "$site/") || return 1
  mapfile -t scripts < <(grep -oE '/cdn/assets/[A-Za-z0-9_./-]{1,200}\.js' <<<"$page" | awk '!seen[$0]++' | head -n 60)
  # The script that held the sheets last time is read first.
  if [[ -f $remembered ]]; then
    script=$(head -c 300 -- "$remembered")
    if printf '%s\n' "${scripts[@]}" | grep -qxF -- "$script"; then scripts=("$script" "${scripts[@]}"); fi
  fi
  for script in "${scripts[@]}"; do
    [[ $script =~ ^/cdn/assets/[A-Za-z0-9_./-]+\.js$ && $script != *..* ]] || continue
    asset=$(get -- "$site$script" | grep -oE "assets/$pet-spritesheet-v[0-9]{1,4}\.[0-9a-f]{6,40}\.webp" | head -n 1) || true
    [[ -n $asset ]] || continue
    # The sheets' paths start where the script's folder of assets does.
    base=${script%assets/*}
    found=$site$base$asset
    printf '%s\n' "$script" >"$remembered"
    break
  done
  [[ -n $found ]] || return 1
  if get --output "$file.$$" -- "$found" && [[ $(file --brief --mime-type "$file.$$") == image/webp &&
      $(webp_size "$file.$$") == '1536 2288' ]]; then
    mv -f -- "$file.$$" "$file"
  else
    rm -f -- "$file.$$"
    return 1
  fi
}

# Downloads the images listed in `images`, one "ID<tab>address" a line, not
# downloaded yet, a few at a time: the
# next read gets the rest. Sent ones come from ChatGPT with the session, those
# written in the text from their site without it. They are kept only when they
# are images, and leave after two months.
fetch_images() {
  local dir=$cache/rooms/$room/files id url count=0 got
  while IFS=$'\t' read -r id url; do
    [[ $id =~ $id_pattern && $url =~ ^https://[^[:space:]]+$ ]] || continue
    # Only an image written in the text is asked of another site.
    [[ $url =~ ^https://chatgpt\.com/backend-api/ || $id =~ ~md[0-3]$ ]] || continue
    [[ ! -f $dir/$id ]] || continue
    ((++count <= 4)) || break
    mkdir -p "$dir" || return 0
    if [[ $url =~ ^https://chatgpt\.com/backend-api/ ]]; then
      read_session || return 0
      curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 15 --max-filesize 8388608 \
        --header @- --output "$dir/$id.$$" -- "$url" 2>/dev/null <<<"$headers" && got=1 || got=0
    else
      curl -q --silent --fail --proto '=https' --proto-redir '=https' --location --max-redirs 3 --max-time 15 \
        --max-filesize 8388608 --output "$dir/$id.$$" -- "$url" </dev/null 2>/dev/null && got=1 || got=0
    fi
    if ((got)) && [[ $(file --brief --mime-type "$dir/$id.$$") =~ ^image/(png|jpeg|webp|gif)$ ]]; then
      mv -f -- "$dir/$id.$$" "$dir/$id"
    else
      rm -f -- "$dir/$id.$$"
    fi
  done <<<"$images"
  if ((count > 0)); then find "$dir" -maxdepth 1 -type f -mtime +60 -delete 2>/dev/null || true; fi
}

# The commands that speak to ChatGPT read the session first: the first
# request uses what was read here.
need_session() {
  read_session || stop $? 'Cannot read the Codex session.'
  session_read=1
}

case ${1:-} in
  # The shell can check the local identity before restoring the message cache.
  context)
    mkdir -p -- "$cache" && chmod 700 -- "$cache"
    state=${XDG_STATE_HOME:-$HOME/.local/state}/pomartel.dot-companion
    { mkdir -p -- "$state" && chmod 700 -- "$state"; } || true
    # Images and the avatar were once shared by every conversation.
    rm -rf -- "${cache:?}/files" "${cache:?}/avatar"
    account=''
    read_session || account=''
    jq -cn --arg account "$account" --arg path "$auth_file" '{account:$account, path:$path}'
    ;;
  # In the background, after a read: a search that failed is tried again the
  # next day rather than the next week.
  gaze)
    [[ ${2:-} =~ ^[a-z0-9][a-z0-9-]{0,40}$ ]] || exit 1
    find_gaze "$2" || { touch -d '6 days ago' -- "$cache/pet-$2.gaze.checked" 2>/dev/null; exit 1; }
    ;;
  check)
    need_session
    find_room
    printf '%s\n' 'Connection to the Dot verified.'
    ;;
  messages)
    need_session
    # The plugin passes back the room it was given, to poll with one request.
    name='' avatar='' pet='' presence=null
    if [[ ${2:-} =~ $id_pattern && ${3:-} =~ $id_pattern ]]; then
      room=$2 dot_member=$3
    else
      find_room
      name=$dot_name
      avatar=$(fetch_avatar)
      pet=$(fetch_pet)
    fi
    before=''
    if [[ ${4:-} =~ $id_pattern ]]; then before="&before=$4"; fi
    page=$(request "$api/messaging/rooms/$room/messages?limit=32$before") ||
      stop $? 'The conversation with the Dot could not be read.'
    # Each message with what came with it: images, files, links and calls,
    # read in one pass that also prints, after the plugin's line, the images
    # to download.
    picture='!\[([^]\n]{0,200})\]\(<?(https://[^\s()<>"]{1,2000})>?\)'
    reply=$(jq -er --arg dot "$dot_member" --arg id "$id_pattern" --arg picture "$picture" \
      --arg room "$room" --arg name "$name" --arg avatar "$avatar" --arg pet "$pet" \
      --argjson presence "$presence" --arg files "$cache/rooms/$room/files" '
      # The oldest raw entry and page size include deleted and hidden entries.
      (.items | {oldest: (map(.created_at) | min // ""), full: (length >= 32),
        deleted: [.[] | select(.deleted_at != null) | .id]}) as $window | [
      .items | sort_by(.created_at)[] |
      select(.deleted_at == null and (.id | type == "string" and test($id))) |
      .id as $mid | (.content.text // "" | tostring | .[:8000]) as $text |
      {id, dot: (.account_user_id == $dot), at: (.created_at | tostring | .[:40]),
        # One reaction a member, the Dot or the user.
        reactions: [(.reactions // {}) | objects | to_entries[] | select(.value | type == "string") |
          {emoji: (.value | .[:8]), mine: (.key != $dot)}][:4],
        text: ($text | gsub($picture; "")),
        # An image in the text, written ![name](https://…), shows as one sent.
        files: ([[$text | match($picture; "g")][:4] | to_entries[] |
          {kind: "image", id: "\($mid)~md\(.key)", name: (.value.captures[0].string // "" | .[:120]),
            url: .value.captures[1].string, w: 0, h: 0}] +
          [(.content.attachments // [])[] | select(.attachment_id | type == "string" and test($id)) |
          if .type == "file" then
            {kind: (if (.file.mime_type // "" | tostring | startswith("image/")) then "image" else "file" end),
              id: .attachment_id, name: (.file.name // "" | tostring | .[:120]),
              file: (.file_id // .file.file_id // "" | tostring | select(test($id)) // ""),
              url: (.file.download_url // "" | tostring),
              w: (.file.image_metadata.width? // 0), h: (.file.image_metadata.height? // 0)}
          elif .type == "link" then
            {kind: "link", id: .attachment_id, name: (.title // .url // "" | tostring | .[:120]),
              url: (.url // "" | tostring | .[:2000])}
          elif .type == "call" then
            {kind: "call", id: .attachment_id, name: "", seconds: ((.duration_ms // 0) / 1000 | floor)}
          else empty end]) | .[:6]} |
      select((.text | test("\\S")) or (.files | length > 0))] |
      # The plugin gets where an image was put, never where it came from.
      ({window: $window, room: $room, member: $dot, name: $name,
        avatar: $avatar, pet: $pet, presence: $presence, items: map(
        .files |= map(if .kind == "image" then del(.url) + {path: "\($files)/\(.id)"}
          elif .kind == "file" then del(.url) else . end))} | tojson),
      (.[].files[] | select(.kind == "image") | [.id, .url] | @tsv)' <<<"$page") || fail 'Unexpected reply from the Dot.'
    images=''
    if [[ $reply == *$'\n'* ]]; then images=${reply#*$'\n'}; fi
    fetch_images
    printf '%s\n' "${reply%%$'\n'*}"
    ;;
  upload)
    need_session
    shift
    room=''
    if [[ ${1:-} == --room ]]; then room=${2:-}; shift 2 || true; fi
    path=${1:-}
    [[ -f $path && -r $path ]] || fail 'Give a file to send.'
    size=$(stat -L --format %s -- "$path") || fail 'The file could not be read.'
    ((size > 0)) || fail 'The file is empty.'
    ((size <= 52428800)) || fail 'The file is larger than 50 MB.'
    mime=$(file --brief --mime-type -- "$path") || mime=''
    [[ $mime =~ ^[a-z0-9.+-]+/[a-zA-Z0-9.+-]+$ ]] || mime=application/octet-stream
    # The name ChatGPT shows, without what a form or a line would take apart.
    name=${path##*/}
    name=$(printf '%s' "$name" | tr -d '\000-\037\177"\\' | head -c 200)
    [[ -n $name ]] || name=file
    [[ $room =~ $id_pattern ]] || find_room
    # chatgpt.com puts a file in the room as it is added to a message, in a
    # form whose one field is the file.
    quoted=${path//\\/\\\\}
    quoted=${quoted//\"/\\\"}
    request_form=(--form "file=@\"$quoted\";filename=\"$name\";type=$mime")
    reply=$(request "$api/messaging/rooms/$room/files") || stop $? 'The file could not be sent.'
    request_form=()
    jq -ce --arg room "$room" --arg pattern "$id_pattern" '
      (.file_id // .id) | strings | select(test($pattern)) | {id: ., room: $room}' <<<"$reply" ||
      fail 'The file could not be sent.'
    ;;
  send|send-receipt)
    need_session
    mode=$1
    shift
    room=''
    attached=()
    while [[ ${1:-} == --room || ${1:-} == --attach ]]; do
      if [[ $1 == --room ]]; then room=${2:-}
      else
        [[ ${2:-} =~ $id_pattern ]] || fail 'Unexpected file identifier.'
        attached+=("$2")
      fi
      shift 2 || true
    done
    ((${#attached[@]} <= 10)) || fail 'A message carries up to 10 files.'
    if [[ ${1:-} == - ]]; then message=$(cat); else message="$*"; fi
    [[ $message =~ [^[:space:]] || ${#attached[@]} -gt 0 ]] || fail 'Give a message.'
    # The plugin passes back the room it read the conversation from.
    [[ $room =~ $id_pattern ]] || find_room
    read -r request_id </proc/sys/kernel/random/uuid
    request_body=$(printf '%s' "$message" | jq -Rs --arg id "$request_id" --args '
      {content: ({text: .} + if $ARGS.positional | length > 0
        then {attachments: [$ARGS.positional[] | {type: "file", file_id: .}]} else {} end),
        request_id: $id, idempotency_token: $id}' "${attached[@]}")
    # ChatGPT takes longer over a message that carries files.
    if ((${#attached[@]})); then request_time=90; fi
    sent_id=''
    if response=$(request "$api/messaging/rooms/$room/messages"); then
      sent_id=$(jq -er --arg id "$request_id" --arg pattern "$id_pattern" '
        select(.request_id == $id) | .id | strings | select(test($pattern))' <<<"$response") || sent_id=''
    else
      code=$?
      # Never sent, or sent without a session: nothing to look for.
      if ((code != 1)); then stop "$code" 'Sending was not confirmed. Check the conversation before trying again.'; fi
    fi
    # No answer, or not the one expected: the message may have gone out all
    # the same. The conversation says so, as its messages keep the request's
    # ID; a message still on its way is given a few seconds.
    request_body='' request_time=15
    for wait in 0 2 4; do
      [[ -z $sent_id ]] || break
      sleep "$wait"
      page=$(request "$api/messaging/rooms/$room/messages?limit=10") || break
      sent_id=$(jq -er --arg id "$request_id" --arg pattern "$id_pattern" '
        first(.items[]? | select(.request_id == $id) | .id | strings | select(test($pattern)))' <<<"$page") || sent_id=''
    done
    [[ -n $sent_id ]] || fail 'Sending was not confirmed. Check the conversation before trying again.'
    if [[ $mode == send-receipt ]]; then
      jq -cn --arg id "$sent_id" --arg room "$room" '{id:$id, room:$room}'
      exit
    fi
    # The plugin then watches for the reply and shows it.
    omarchy-shell pomartel.dot-companion sent </dev/null >/dev/null 2>&1 &
    printf '%s\n' 'Message sent to the Dot.'
    ;;
  file)
    need_session
    room=${2:-} file_id=${3:-}
    [[ $room =~ $id_pattern && $file_id =~ $id_pattern ]] || fail 'Give a conversation and a file.'
    # The file's address changes: ChatGPT gives the current one, as it does
    # chatgpt.com when a file is opened there.
    info=$(request "$api/messaging/rooms/$room/files/$file_id") || stop $? 'The file could not be opened.'
    IFS=$'\t' read -r url name < <(jq -r '[(.download_url // "" | tostring), (.name // "" | tostring)] | @tsv' <<<"$info") || true
    [[ ${url:-} =~ ^https://([a-z0-9.-]+\.oaiusercontent\.com|chatgpt\.com/backend-api)/[^[:space:]]*$ ]] ||
      fail 'The file could not be opened.'
    # Its own name, so that it opens with what opens its kind, in a folder
    # of its own.
    name=$(printf '%s' "${name:-}" | tr -d '\000-\037\177/' | sed 's/^[. ]*//' | head -c 200)
    [[ -n $name ]] || name=file
    find "$cache/rooms/$room/downloads" -mindepth 1 -maxdepth 1 -type d -mtime +30 -exec rm -rf -- {} + 2>/dev/null || true
    dir=$cache/rooms/$room/downloads/$file_id
    mkdir -p "$dir" || fail 'The file could not be opened.'
    if [[ ! -s $dir/$name ]]; then
      session=()
      # Only ChatGPT itself is given the session.
      if [[ $url == https://chatgpt.com/* ]]; then session=(--header @-); else headers=''; fi
      curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 120 --max-filesize 52428800 \
        "${session[@]}" --output "$dir/$name.$$" -- "$url" <<<"$headers" 2>/dev/null ||
        { rm -f -- "$dir/$name.$$"; fail 'The file could not be downloaded.'; }
      mv -f -- "$dir/$name.$$" "$dir/$name"
    fi
    printf '%s\n' "$dir/$name"
    ;;
  react|unreact)
    need_session
    room=${2:-} message_id=${3:-}
    [[ $room =~ $id_pattern && $message_id =~ $id_pattern ]] || fail 'Give a conversation and a message.'
    url="$api/messaging/rooms/$room/messages/$message_id/reactions"
    if [[ $1 == react ]]; then
      case ${4:-} in '❤️'|'👍'|'👎'|'‼️'|'😂'|'✅') ;; *) fail 'Give one of ❤️ 👍 👎 ‼️ 😂 ✅.' ;; esac
      request_body=$(jq -cn --arg reaction "$4" '{reaction: $reaction}')
      request "$url" >/dev/null || stop $? 'The reaction was not saved.'
    else
      request --request DELETE "$url" >/dev/null || stop $? 'The reaction was not taken back.'
    fi
    ;;
  *)
    printf '%s\n' "Usage: ${0##*/} send [--room ROOM] [--attach FILE_ID]... TEXT | send - | upload [--room ROOM] PATH | file ROOM FILE_ID | messages | react ROOM MESSAGE EMOJI | unreact ROOM MESSAGE | check" >&2
    exit 2
    ;;
esac
