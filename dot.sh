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
#                                   without a request. An empty account means
#                                   signed out, null means an unreadable session.
#   dot.sh page [ROOM MEMBER [BEFORE]]
#                                   like messages, but the first line is
#                                   ready without downloading media. The
#                                   remaining lines are private worker input.
#   dot.sh media ROOM KIND ID       fetch one image (address on stdin)
#   dot.sh gaze PET                 look for the sheet that lets PET follow
#                                   the pointer, in the background
# Exits with 3 when Codex is not signed in to ChatGPT.
set +x
set -euo pipefail
umask 077

file_limit=10
page_size=32
upload_mb=50

# The panel translates keys. A standalone command keeps its diagnostic.
fail() {
  if [[ -n ${DOT_COMPANION_ACCOUNT:-} ]]; then
    printf 'dot-error %s%s\n' "${2:-unreachable}" "${3:+ $3}" >&2
  else
    printf 'Dot: %s\n' "$1" >&2
  fi
  exit 1
}

option_value() {
  if [[ -z ${2:-} || $2 == --* || ( $1 == --room && ! $2 =~ $id_pattern ) ]]; then
    printf 'Usage: %s requires a value.\n' "$1" >&2
    exit 2
  fi
}

# Codex keeps its ChatGPT session here: in CODEX_HOME, else in the home of
# the account Omarchy runs Codex as, else in ~/.codex.
codex_home=${CODEX_HOME:-}
if [[ -z $codex_home ]]; then codex_home=$(omarchy-agent-account-home codex 2>/dev/null) || codex_home=''; fi
codex_home=${codex_home:-$HOME/.codex}
auth_file=$codex_home/auth.json
if [[ -L $auth_file ]]; then auth_file=$(realpath -- "$auth_file"); fi
cache=${XDG_CACHE_HOME:-$HOME/.cache}/pomartel.dot-companion

# Read identity and headers from the same snapshot. A workspace can have
# several users, so include the signed-in subject when Codex supplies it.
expected_account=${DOT_COMPANION_ACCOUNT:-}
read_session() {
  local snapshot identity
  snapshot=$(jq -ser 'def subject: try (split(".")[1] | gsub("-"; "+") | gsub("_"; "/") | @base64d | fromjson | .sub) catch null;
    select(length == 1) | .[0] | select(type == "object") |
    if .tokens == null and .auth_mode != "chatgpt" then "signed-out"
    else .tokens | select((.access_token | strings | length) > 0 and (.account_id | strings | length) > 0) |
    ((.id_token | subject) // (.access_token | subject) // "") as $user |
    ([.account_id, $user] | tojson), "Authorization: Bearer \(.access_token)\nChatGPT-Account-Id: \(.account_id)\nX-OpenAI-Expected-Account-Id: \(.account_id)" end' \
    "$auth_file" 2>/dev/null) || return 3
  if [[ $snapshot == signed-out ]]; then account=''; return 3; fi
  identity=$(sha256sum <<<"${snapshot%%$'\n'*}")
  account=${identity%% *}
  headers=${snapshot#*$'\n'}
  [[ -z $expected_account || $account == "$expected_account" ]] || return 4
  expected_account=$account
}

# Asks Codex to renew its session, in `reply`, within hard deadlines: 30
# seconds for the answer, 5 to quit once its input closes, 2 after SIGTERM.
# A Codex still there after SIGKILL is left behind, never waited for.
ask_codex() {
  local pid in out line deadline left
  reply=''
  coproc codex_server { exec {lock}>&-; CODEX_HOME=$codex_home exec codex app-server 2>/dev/null; }
  # shellcheck disable=SC2154 # bash sets codex_server_PID with the coproc
  pid=$codex_server_PID out=${codex_server[0]:-} in=${codex_server[1]:-}
  if [[ -n $in && -n $out ]]; then
    # Should Codex quit before reading, the write fails rather than end the
    # script. A subshell cannot write instead: bash closes coproc pipes there.
    trap '' PIPE
    printf '%s\n' '{"id":1,"method":"initialize","params":{"clientInfo":{"name":"dot_companion","version":"1"}}}' \
      '{"method":"initialized"}' '{"id":2,"method":"account/read","params":{"refreshToken":true}}' 1>&"$in" 2>/dev/null
    trap - PIPE
    deadline=$((SECONDS + 30))
    while left=$((deadline - SECONDS)); ((left > 0)) && IFS= read -r -t "$left" line <&"$out"; do
      reply=$(jq -c 'select(type == "object" and .id == 2)' <<<"$line" 2>/dev/null) && [[ -n $reply ]] && break
    done
  fi
  [[ -n $in ]] && exec {in}>&-
  [[ -n $out ]] && exec {out}<&-
  # Without input, Codex finishes what it writes and quits: stop it only late.
  stopped "$pid" 50 || { kill -TERM "$pid" 2>/dev/null; stopped "$pid" 20; } || kill -KILL "$pid" 2>/dev/null
  return 0
}

# Whether process $1 is gone within $2 tenths of a second.
stopped() {
  local tries=$2
  while kill -0 "$1" 2>/dev/null; do
    ((tries-- > 0)) || return 1
    sleep 0.1
  done
}

# Has Codex renew the session ChatGPT refused. Codex writes its own file: the
# plugin never does, so it cannot overwrite a login or a renewal of Codex's.
# $1 is the session that was refused: when the file holds another by now,
# Codex or another request has renewed it already. Returns 5 when Codex kept
# the session but could not renew it, as offline, 1 when it holds none.
renew() {
  local lock reply
  mkdir -p "$cache" || return 1
  exec {lock}>>"$cache/renew.lock"
  flock -w 30 "$lock" || return 1
  read_session || { exec {lock}>&-; return 1; }
  if [[ $headers != "$1" ]]; then exec {lock}>&-; return 0; fi
  command -v codex >/dev/null 2>&1 || { exec {lock}>&-; return 1; }
  ask_codex
  # The lock is released on every path, whatever became of Codex.
  exec {lock}>&-
  read_session || return 1
  if [[ $headers != "$1" ]]; then return 0; fi
  if jq -e '.result.account | type == "object"' <<<"$reply" >/dev/null 2>&1; then return 5; fi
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

# Store the reply in `response`. Run in the caller's shell so that
# consuming the first snapshot and renewing a session survive this call.
# `request_body`, when set, is posted with the request,
# and `request_form`, when set, as a form, a file's upload.
# Returns 3 when Codex holds no ChatGPT session or ChatGPT refuses the one it
# holds and a renewed one too, 5 without a network, 1 for any other failure.
request_body=''
request_form=()
request_time=15
# Set once the session is read up front: the first request goes out with it,
# without reading the file again.
session_read=''
response=''
request() {
  local raw try time=$request_time
  local -a body=()
  if [[ -n $request_body ]]; then body=(--header 'Content-Type: application/json' --data-binary @/dev/fd/3); fi
  if ((${#request_form[@]})); then body=("${request_form[@]}"); time=300; fi
  for try in 1 2; do
    if [[ -n $session_read ]]; then session_read=''; else read_session || return $?; fi
    # Standard input carries the session, another descriptor the message.
    raw=$(curl -q --silent --proto '=https' --max-redirs 0 --max-time "$time" --max-filesize 4194304 --header @- \
      --write-out '\n%{http_code}' "${body[@]}" "$@" <<<"$headers" 3<<<"$request_body") || {
      local code=$?
      if unreached "$code"; then return 5; fi
      return 1
    }
    case ${raw##*$'\n'} in
      2??) response=${raw%$'\n'*}; return 0 ;;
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
  fail "$2" "${3:-unreachable}"
}

api=https://chatgpt.com/backend-api
id_pattern='^[a-zA-Z0-9_~-]+$'

# Sets room and dot_member after checking the room is the primary Dot's DM,
# and from the Dot's profile, read at once: dot_name, avatar_url, pet_id and
# presence (whether it is paused and when it last checked in, as JSON).
find_room() {
  local identity dot profile
  request "$api/tbo/primary" ||
    stop $? 'The ChatGPT account of Codex could not be reached.'
  identity=$(jq -er '.selection | select(.available == true) |
    [.messaging_room_id, .aeon_id] | select(all(.[]; type == "string" and length > 0)) | @tsv' <<<"$response") ||
    fail 'This account has no primary Dot available.' noDot
  IFS=$'\t' read -r room dot <<<"$identity"
  # One line each, what would break a line made a space.
  profile=$(jq -r --arg mode "${mode:-}" 'def line: tostring | gsub("[\u0000-\u001f\u007f]"; " ");
    .profile | (.display_name // "" | line), (.avatar_url // "" | line),
    (if .avatar_type == "codex-pet" then (.avatar_manifest.pet_id? // "" | line) else "" end),
    ({paused: (.is_paused == true or .is_admin_paused == true)} +
      (if $mode == "messages" then {seen: (.last_check_in_at // "" | tostring | .[:40])} else {} end) | tojson)' \
    <<<"$response" 2>/dev/null) || profile=''
  dot_name='' avatar_url='' pet_id='' presence=''
  { IFS= read -r dot_name; IFS= read -r avatar_url; IFS= read -r pet_id; IFS= read -r presence; } <<<"$profile" || true
  [[ $presence == '{'*'}' ]] || presence='{"paused":false}'
  [[ $room =~ $id_pattern ]] || fail 'Unexpected conversation identifier.'
  request "$api/messaging/rooms/$room" || stop $? 'The conversation with the Dot could not be verified.'
  dot_member=$(jq -er --arg room "$room" --arg dot "$dot" '
    select(.type == "DM" and .app_source == "chatgpt:messaging" and .id == $room and .aeon_id == $dot) |
    first(.members[]? | select(.aeon_id == $dot and (.account_user_id // "") != "") | .account_user_id)
  ' <<<"$response") || fail 'The conversation does not belong to the primary Dot.' noDot
}

# An avatar's address can change while the image stays the same.
avatar_allowed() {
  [[ ${#avatar_url} -le 16384 && $avatar_url =~ ^https://[a-z0-9.-]+\.oaiusercontent\.com/[^[:space:]]*$ ]]
}

fetch_avatar() {
  local dir=$private/rooms/$room
  avatar_allowed || return 1
  mkdir -p "$dir" || return 1
  if curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 10 --max-filesize 2097152 \
      --output "$dir/avatar.$$" -- "$avatar_url" </dev/null 2>/dev/null &&
    [[ $(file --brief --mime-type "$dir/avatar.$$") =~ ^image/(png|jpeg|webp|gif)$ ]]; then
    if cmp -s -- "$dir/avatar.$$" "$dir/avatar"; then
      rm -f -- "$dir/avatar.$$"
    else
      mv -f -- "$dir/avatar.$$" "$dir/avatar" || return 1
      echo changed
    fi
    return 0
  fi
  rm -f -- "$dir/avatar.$$"
  return 1
}

# The public, nine-row sheet. The eleven-row one is preferred once found.
fetch_pet() {
  local file=$cache/pet-$1.webp
  [[ -f $file ]] && return 0
  mkdir -p "$cache" || return 1
  if curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 20 --max-filesize 8388608 \
      --output "$file.$$" -- "https://persistent.oaistatic.com/codex/pets/v1/$1-spritesheet-v4.webp" </dev/null 2>/dev/null &&
      [[ $(file --brief --mime-type "$file.$$") == image/webp ]]; then
    mv -f -- "$file.$$" "$file"
  else
    rm -f -- "$file.$$"
    return 1
  fi
}

# A page for the panel reports only what is on disk. The standalone
# messages command still returns a single JSON document with local media.
profile_media() {
  local file gaze checked
  if avatar_allowed; then
    if [[ $mode == page ]]; then jobs+=($'avatar\tavatar\t'"$avatar_url")
    else fetch_avatar >/dev/null || true; fi
    if [[ -f $private/rooms/$room/avatar ]]; then avatar=$private/rooms/$room/avatar; fi
  fi
  [[ $pet_id =~ ^[a-z0-9][a-z0-9-]{0,40}$ ]] || return 0
  file=$cache/pet-$pet_id.webp
  gaze=$cache/pet-$pet_id.gaze.webp
  checked=$cache/pet-$pet_id.gaze.checked
  mkdir -p "$cache" || return 0
  if [[ ! -f $file && ! -f $gaze ]]; then
    if [[ $mode == page ]]; then jobs+=($'pet\t'"$pet_id")
    else fetch_pet "$pet_id" || true; fi
  fi
  if [[ -z $(find "$checked" -mmin -10080 2>/dev/null) ]]; then
    if [[ $mode == page ]]; then
      jobs+=($'gaze\t'"$pet_id")
    elif touch -- "$checked"; then
      if [[ -f $file || -f $gaze ]]; then
        setsid -f "$0" gaze "$pet_id" </dev/null >/dev/null 2>&1 || true
      else
        "$0" gaze "$pet_id" </dev/null >/dev/null 2>&1 || true
      fi
    fi
  fi
  if [[ -f $gaze ]]; then pet=$gaze
  elif [[ -f $file ]]; then pet=$file; fi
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
  # One budget for the page, its scripts and the sheet together.
  local deadline=$((SECONDS + 30))
  get() {
    local left=$((deadline - SECONDS))
    ((left > 0)) || return 1
    curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time "$((left < 20 ? left : 20))" \
      --max-filesize 16777216 "$@" </dev/null 2>/dev/null
  }
  page=$(get -- "$site/") || return 1
  mapfile -t scripts < <(grep -oE '/cdn/assets/[A-Za-z0-9_./-]{1,200}\.js' <<<"$page" | awk '!seen[$0]++' | head -n 60)
  # The script that held the sheets last time is read first.
  if [[ -f $remembered ]]; then
    script=$(head -c 300 -- "$remembered")
    if printf '%s\n' "${scripts[@]}" | grep -qxF -- "$script"; then scripts=("$script" "${scripts[@]}"); fi
  fi
  for script in "${scripts[@]}"; do
    ((SECONDS < deadline)) || return 1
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

# Only Markdown images may come from other sites, without the session.
image_allowed() {
  [[ ${#1} -le 256 && $1 =~ $id_pattern && ${#2} -le 16384 && $2 =~ ^https://[^[:space:]]+$ &&
    ( $2 =~ ^https://chatgpt\.com/backend-api/ || $1 =~ ~md[0-3]$ ) ]]
}

fetch_image() {
  local dir=$private/rooms/$room/files id=$1 url=$2
  local -a options
  image_allowed "$id" "$url" || return 1
  [[ -f $dir/$id ]] && return 0
  mkdir -p "$dir" || return 1
  if [[ $url =~ ^https://chatgpt\.com/backend-api/ ]]; then
    options=(--header @- --max-redirs 0)
  else
    options=(--max-redirs 0)
    local headers=''
  fi
  if curl -q --silent --fail --proto '=https' "${options[@]}" --max-time 15 --max-filesize 8388608 \
      --output "$dir/$id.$$" -- "$url" 2>/dev/null <<<"$headers" &&
      [[ $(file --brief --mime-type "$dir/$id.$$") =~ ^image/(png|jpeg|webp|gif)$ ]]; then
    mv -f -- "$dir/$id.$$" "$dir/$id"
  else
    rm -f -- "$dir/$id.$$"
    return 1
  fi
}

# Skip cache hits before any worker starts. A late file has its own job,
# even for an older page that is only ever read once.
page_images() {
  local dir=$private/rooms/$room/files id url count=0
  while IFS=$'\t' read -r id url; do
    image_allowed "$id" "$url" || continue
    [[ ! -f $dir/$id ]] || continue
    if [[ $mode == page ]]; then
      jobs+=($'image\t'"$id"$'\t'"$url")
    else
      # Standalone reads do not contact a third-party image host either.
      [[ $url == https://chatgpt.com/backend-api/* ]] || continue
      ((++count <= 4)) || break
      read_session || return 0
      fetch_image "$id" "$url" || true
    fi
  done <<<"$images"
}

# The commands that speak to ChatGPT read the session first: the first
# request uses what was read here.
need_session() {
  read_session || stop $? 'Cannot read the Codex session.'
  session_read=1
  private=$cache/accounts/$account
}

# Private media has one namespace per verified login, even when two
# accounts have the same room ID. Never sweep on an uncertain session.
maintain_cache() {
  local dir old room base=$cache/accounts
  [[ $account != unknown && ! -L $base ]] || return 0
  for dir in "$base"/*; do
    [[ ${dir##*/} =~ ^[a-f0-9]{64}$ && ${dir##*/} != "$account" ]] || continue
    rm -rf -- "$dir"
  done
  # Adopt the last verified room of an older installation. Never assign
  # files of unknown ownership to a new account.
  if [[ -n $account ]]; then
    dir=$base/$account
    [[ ! -L $dir && ! -L $dir/rooms ]] || return 1
    mkdir -p -- "$dir/rooms"
    if [[ -d $cache/rooms || -d $cache/outgoing ]]; then
      room=$(jq -er --arg account "$account" 'select(.account == $account) | .room' "$cache/conversation.json" 2>/dev/null) || room=''
      if [[ $room =~ $id_pattern && ! -L $cache/rooms ]]; then
        old=$cache/rooms/$room
        if [[ -d $old && ! -L $old && ! -e $dir/rooms/$room ]]; then mv -- "$old" "$dir/rooms/"; fi
        if [[ -d $cache/outgoing && ! -L $cache/outgoing && ! -e $dir/outgoing ]]; then mv -- "$cache/outgoing" "$dir/"; fi
      fi
    fi
  fi
  rm -rf -- "${cache:?}/files" "$cache/avatar" "$cache/rooms" "$cache/outgoing"
  [[ -n $account ]] || return 0
  # One walk across every room, at most once an hour. Use the file's own
  # age, so reading a new file never extends the life of its neighbours.
  if [[ -f $dir/.checked && -n $(find "$dir/.checked" -mmin -60 -print) ]]; then return 0; fi
  (
    cd -- "$dir"
    find . -mindepth 2 -depth -type f \
      \( -path './outgoing/*' -mmin +1440 -o -path './rooms/*/downloads/*' -mmin +43200 \
         -o \( -path './rooms/*/files/*' -o -path './rooms/*/avatar' \) -mmin +86400 \) -delete
    touch -- .checked
  )
}

case ${1:-} in
  # Check local identity and maintain private media before the shell restores messages.
  context)
    mkdir -p -- "$cache" && chmod 700 -- "$cache"
    state=${XDG_STATE_HOME:-$HOME/.local/state}/pomartel.dot-companion
    { mkdir -p -- "$state" && chmod 700 -- "$state"; } || true
    # Serialize the local check and any migration across shell instances.
    exec {cache_lock}<"$cache"
    flock -w 5 "$cache_lock" || exit 1
    # A missing file can be a replacement in progress. Offer sign-in if
    # it stays missing, but only a complete signed-out record clears a draft.
    account=unknown
    read_session || true
    maintain_cache
    missing=false
    if [[ ! -e $auth_file ]]; then missing=true; fi
    jq -cn --arg account "$account" --arg path "$auth_file" --argjson missing "$missing" \
      '{account:(if $account == "unknown" then null else $account end), path:$path, missing:$missing}'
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
  media)
    need_session
    room=${2:-} kind=${3:-} id=${4:-}
    [[ $room =~ $id_pattern && $id =~ $id_pattern ]] || exit 1
    case $kind in
      image) IFS= read -r url && fetch_image "$id" "$url" || exit 1 ;;
      avatar) IFS= read -r avatar_url && fetch_avatar || exit 1 ;;
      pet|gaze)
        [[ $id =~ ^[a-z0-9][a-z0-9-]{0,40}$ ]] || exit 1
        if [[ $kind == pet ]]; then fetch_pet "$id"
        else
          touch -- "$cache/pet-$id.gaze.checked"
          exec "$0" gaze "$id"
        fi ;;
      *) exit 1 ;;
    esac
    ;;
  messages|page)
    need_session
    mode=$1
    jobs=()
    # The plugin passes back the room it was given, to poll with one request.
    name='' avatar='' pet='' presence=null
    if [[ ${2:-} =~ $id_pattern && ${3:-} =~ $id_pattern ]]; then
      room=$2 dot_member=$3
    else
      find_room
      name=$dot_name
      profile_media
    fi
    before=''
    if [[ ${4:-} =~ $id_pattern ]]; then before="&before=$4"; fi
    request "$api/messaging/rooms/$room/messages?limit=$page_size$before" ||
      stop $? 'The conversation with the Dot could not be read.'
    # Each message with what came with it: images, files, links and calls,
    # read in one pass that also prints, after the plugin's line, the images
    # to download.
    picture='!\[([^]\n]{0,200})\]\(<?(https://[^\s()<>"]{1,2000})>?\)'
    reply=$(jq -er --arg dot "$dot_member" --arg id "$id_pattern" --arg picture "$picture" \
      --arg room "$room" --arg name "$name" --arg avatar "$avatar" --arg pet "$pet" \
      --argjson presence "$presence" --argjson limit "$page_size" --arg files "$private/rooms/$room/files" '
      # The oldest raw entry and page size include deleted and hidden entries.
      (.items | {oldest: (map(.created_at) | min // ""), full: (length >= $limit),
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
          {kind: "image", preview: true, id: "\($mid)~md\(.key)", name: (.value.captures[0].string // "" | .[:120]),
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
          else empty end])} |
      select((.text | test("\\S")) or (.files | length > 0))] |
      # Keep temporary download addresses out of the conversation JSON.
      ({window: $window, room: $room, member: $dot, name: $name,
        avatar: $avatar, pet: $pet, presence: $presence, items: map(
        .files |= map(if .kind == "image" then del(.url) + {path: "\($files)/\(.id)"}
          elif .kind == "file" then del(.url) else . end))} | tojson),
      (.[].files[] | select(.kind == "image") | [.id, .url] | @tsv)' <<<"$response") || fail 'Unexpected reply from the Dot.'
    images=''
    if [[ $reply == *$'\n'* ]]; then images=${reply#*$'\n'}; fi
    page_images
    printf '%s\n' "${reply%%$'\n'*}"
    if ((${#jobs[@]})); then printf '%s\n' "${jobs[@]}"; fi
    ;;
  upload)
    shift
    room=''
    if [[ ${1:-} == --room ]]; then
      option_value "$@"
      room=$2
      shift 2
    fi
    need_session
    path=${1:-}
    [[ -f $path && -r $path ]] || fail 'Give a file to send.' fileMissing
    size=$(stat -L --format %s -- "$path") || fail 'The file could not be read.' fileMissing
    ((size > 0)) || fail 'The file is empty.' fileEmpty
    ((size <= upload_mb * 1024 * 1024)) || fail "The file is larger than $upload_mb MB." fileLarge "$upload_mb"
    mime=$(file --brief --mime-type -- "$path") || mime=''
    [[ $mime =~ ^[a-z0-9.+-]+/[a-zA-Z0-9.+-]+$ ]] || mime=application/octet-stream
    # The name ChatGPT shows, without what a form or a line would take apart.
    name=${path##*/}
    name=$(printf '%s' "$name" | tr -d '\000-\037\177"\\' | head -c 200)
    [[ -n $name ]] || name="file"
    [[ -n $room ]] || find_room
    # chatgpt.com puts a file in the room as it is added to a message, in a
    # form whose one field is the file.
    quoted=${path//\\/\\\\}
    quoted=${quoted//\"/\\\"}
    request_form=(--form "file=@\"$quoted\";filename=\"$name\";type=$mime")
    request "$api/messaging/rooms/$room/files" || stop $? 'The file could not be sent.' uploadError
    request_form=()
    jq -ce --arg room "$room" --arg pattern "$id_pattern" '
      (.file_id // .id) | strings | select(test($pattern)) | {id: ., room: $room}' <<<"$response" ||
      fail 'The file could not be sent.' uploadError
    ;;
  send|send-receipt)
    mode=$1
    shift
    room=''
    attached=()
    while [[ ${1:-} == --room || ${1:-} == --attach ]]; do
      option_value "$@"
      if [[ $1 == --room ]]; then room=$2
      else
        [[ ${2:-} =~ $id_pattern ]] || fail 'Unexpected file identifier.' uploadError
        attached+=("$2")
      fi
      shift 2
    done
    ((${#attached[@]} <= file_limit)) || fail "A message carries up to $file_limit files." fileLimit "$file_limit"
    need_session
    if [[ ${1:-} == - ]]; then message=$(cat); else message="$*"; fi
    [[ $message =~ [^[:space:]] || ${#attached[@]} -gt 0 ]] || fail 'Give a message.' emptyMessage
    # The plugin passes back the room it read the conversation from.
    [[ -n $room ]] || find_room
    read -r request_id </proc/sys/kernel/random/uuid
    request_body=$(printf '%s' "$message" | jq -Rs --arg id "$request_id" --args '
      {content: ({text: .} + if $ARGS.positional | length > 0
        then {attachments: [$ARGS.positional[] | {type: "file", file_id: .}]} else {} end),
        request_id: $id, idempotency_token: $id}' "${attached[@]}")
    # ChatGPT takes longer over a message that carries files.
    if ((${#attached[@]})); then request_time=90; fi
    sent_id=''
    if request "$api/messaging/rooms/$room/messages"; then
      sent_id=$(jq -er --arg id "$request_id" --arg pattern "$id_pattern" '
        select(.request_id == $id) | .id | strings | select(test($pattern))' <<<"$response") || sent_id=''
    else
      code=$?
      # Never sent, or sent without a session: nothing to look for.
      if ((code != 1)); then stop "$code" 'Sending was not confirmed. Check the conversation before trying again.' unconfirmed; fi
    fi
    # No answer, or not the one expected: the message may have gone out all
    # the same. The conversation says so, as its messages keep the request's
    # ID; a message still on its way is given a few seconds.
    request_body='' request_time=15
    for wait in 0 2 4; do
      [[ -z $sent_id ]] || break
      sleep "$wait"
      request "$api/messaging/rooms/$room/messages?limit=10" || break
      sent_id=$(jq -er --arg id "$request_id" --arg pattern "$id_pattern" '
        first(.items[]? | select(.request_id == $id) | .id | strings | select(test($pattern)))' <<<"$response") || sent_id=''
    done
    [[ -n $sent_id ]] || fail 'Sending was not confirmed. Check the conversation before trying again.' unconfirmed
    if [[ $mode == send-receipt ]]; then
      jq -cn --arg id "$sent_id" --arg room "$room" '{id:$id, room:$room}'
      exit
    fi
    # The plugin then watches for the reply and shows it.
    omarchy-shell pomartel.dot-companion sentMessage "$room" "$sent_id" </dev/null >/dev/null 2>&1 &
    printf '%s\n' 'Message sent to the Dot.'
    ;;
  file)
    need_session
    room=${2:-} file_id=${3:-}
    [[ $room =~ $id_pattern && $file_id =~ $id_pattern ]] || fail 'Give a conversation and a file.'
    # The file's address changes: ChatGPT gives the current one, as it does
    # chatgpt.com when a file is opened there.
    request "$api/messaging/rooms/$room/files/$file_id" || stop $? 'The file could not be opened.' openError
    IFS=$'\t' read -r url name < <(jq -r '[(.download_url // "" | tostring), (.name // "" | tostring)] | @tsv' <<<"$response") || true
    [[ ${url:-} =~ ^https://([a-z0-9.-]+\.oaiusercontent\.com|chatgpt\.com/backend-api)/[^[:space:]]*$ ]] ||
      fail 'The file could not be opened.' openError
    # Its own name, so that it opens with what opens its kind, in a folder
    # of its own.
    name=$(printf '%s' "${name:-}" | tr -d '\000-\037\177/' | sed 's/^[. ]*//' | head -c 200)
    [[ -n $name ]] || name="file"
    dir=$private/rooms/$room/downloads/$file_id
    mkdir -p "$dir" || fail 'The file could not be opened.' openError
    if [[ ! -s $dir/$name ]]; then
      session=()
      # Only ChatGPT itself is given the session.
      if [[ $url == https://chatgpt.com/* ]]; then session=(--header @-); else headers=''; fi
      curl -q --silent --fail --proto '=https' --max-redirs 0 --max-time 120 --max-filesize 52428800 \
        "${session[@]}" --output "$dir/$name.$$" -- "$url" <<<"$headers" 2>/dev/null ||
        { rm -f -- "$dir/$name.$$"; fail 'The file could not be downloaded.' openError; }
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
      request "$url" || stop $? 'The reaction was not saved.' reactionError
    else
      request --request DELETE "$url" || stop $? 'The reaction was not taken back.' reactionError
    fi
    ;;
  *)
    printf '%s\n' "Usage: ${0##*/} send [--room ROOM] [--attach FILE_ID]... TEXT | send - | upload [--room ROOM] PATH | file ROOM FILE_ID | messages | react ROOM MESSAGE EMOJI | unreact ROOM MESSAGE | check" >&2
    exit 2
    ;;
esac
