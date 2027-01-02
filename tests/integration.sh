#!/usr/bin/env bash
# Runs export and import against a local mock of the Vernissage API (needs Node.js).

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TEST_DIR=$(mktemp -d)
SERVER_PID=""
trap '[[ -n "$SERVER_PID" ]] && kill "$SERVER_PID" 2>/dev/null; rm -rf "$TEST_DIR"' EXIT

count=0
fail() { printf 'not ok %d - %s\n' "$((count + 1))" "$1" >&2; cat "${TEST_DIR}/log" >&2; exit 1; }
pass() { count=$((count + 1)); printf 'ok %d - %s\n' "$count" "$1"; }

start_server() {
    if [[ -n "$SERVER_PID" ]]; then kill "$SERVER_PID" 2>/dev/null || true; fi
    : > "${TEST_DIR}/url"
    node "${ROOT_DIR}/tests/mock-server.js" > "${TEST_DIR}/url" &
    SERVER_PID=$!
    disown "$SERVER_PID"
    local i
    for i in $(seq 50); do
        [[ -s "${TEST_DIR}/url" ]] && break
        sleep 0.1
    done
    BASE=$(cat "${TEST_DIR}/url")
}
state() { curl -s "${BASE}/api/v1/_state"; }
set_state() { curl -s -o /dev/null "${BASE}/api/v1/_set" -d "$1"; }
check() { state | jq -e "$1" >/dev/null || { state | jq . >&2; fail "$2"; }; pass "$2"; }

# The delay between requests is not needed against the mock.
sed 's/^REQUEST_DELAY=.*/REQUEST_DELAY=0/' "${ROOT_DIR}/vernissage-migrator.sh" > "${TEST_DIR}/migrator.sh"
export EXPORT_DIR="${TEST_DIR}/ex,po;rt"
migrator() { bash "${TEST_DIR}/migrator.sh" "$@" > "${TEST_DIR}/log" 2>&1; }
do_import() { migrator import --target "$BASE" --user target --token token-target "$@"; }

# The watchdog ends a run that hangs instead of reporting the missing value.
for args in "export --source" "import --target x --user" "cors --s3-key" "gallery --export-dir" "full --source-user"; do
    # shellcheck disable=SC2086
    bash "${TEST_DIR}/migrator.sh" $args > "${TEST_DIR}/log" 2>&1 &
    pid=$!
    ( sleep 10; kill "$pid" 2>/dev/null ) > /dev/null 2>&1 &
    watchdog=$!
    if wait "$pid"; then fail "option without a value is rejected (${args})"; fi
    kill "$watchdog" 2>/dev/null || true
    grep -q 'requires a value' "${TEST_DIR}/log" || fail "option without a value is rejected (${args})"
done
pass "option without a value is rejected"

start_server
for list in statuses following followers; do
    set_state "{\"failPath\":\"/users/source/${list}\",\"failCode\":401}"
    if migrator export --source "$BASE" --user source --token token-source; then fail "failed list request explains the HTTP status"; fi
    grep -q 'HTTP 401' "${TEST_DIR}/log" && grep -q 'Hint: Token rejected' "${TEST_DIR}/log" \
        || fail "failed list request explains the HTTP status"
    [[ ! -e "$EXPORT_DIR" ]] || fail "failed list request leaves no export"
done
pass "failed list request explains the HTTP status"
set_state '{"failPath":""}'

if migrator export --source "$BASE" --user source --token token-other; then fail "export rejects a foreign token"; fi
[[ ! -e "$EXPORT_DIR" ]] || fail "export rejects a foreign token"
pass "export rejects a foreign token"

migrator export --source "$BASE" --user source --token token-source || fail "export"
[[ $(jq '[.[].id] | unique | length' "${EXPORT_DIR}/following.json") == 45 ]] || fail "following list is complete"
[[ $(jq '[.[].id] | unique | length' "${EXPORT_DIR}/followers.json") == 45 ]] || fail "followers list is complete"
pass "following and followers are paged completely"
[[ -s "${EXPORT_DIR}/photos/10_0.jpeg" ]] || fail "file extension ignores the query string"
pass "file extension ignores the query string"

if migrator import --target "$BASE" --user target --token token-source; then fail "import rejects a foreign token"; fi
check '.statuses == [] and .profile.name == "Old"' "import rejects a foreign token"

cp -R "$EXPORT_DIR" "${TEST_DIR}/pristine"
do_import --local || fail "import"
check '.uploads | length == 3 and all(. == ["file","useOriginalImage"])' "upload sends only fields the server reads"
check '.attachments[.statuses[0].attachmentIds[0]] | .description == "@Tower; \"tall\"" and .blurhash == "LKO2"
    and .licenseId == "32" and .locationId == "51" and .make == "Fuji" and .film == "Velvia"
    and .flash == "Off" and .latitude == "50.9N" and .focalLength == "23" and (has("model") | not)' \
    "description, EXIF, license and location reach the target"
check '.statuses[0] | .contentWarning == "heights" and .categoryId == "41" and .sensitive' "content warning and category are kept"
check '[.statuses[].visibility] == ["quietPublic","followers","quietPublic"]' "--local never widens followers-only posts"
check '.profile | .name == "Neu" and (.fields | length) == 1 and .manuallyApprovesFollowers and .includePublicPostsInSearchEngines' \
    "profile update keeps fields and settings of the target"
check '.statuses | length == 3' "decimal waitSeconds is retried"

do_import --local || fail "resume"
check '.statuses | length == 3' "second run skips imported posts"

start_server
set_state '{"rejectMetadata":true}'
if do_import; then fail "failed import returns an error"; fi
check '.statuses == []' "posts are not published without their metadata"
set_state '{"rejectMetadata":false}'
do_import || fail "import to a second target"
check '.statuses | length == 3' "resume state is kept per target"

start_server
rm -rf "$EXPORT_DIR"; cp -R "${TEST_DIR}/pristine" "$EXPORT_DIR"
echo 10 > "${EXPORT_DIR}/.imported_ids"
set_state '{"expireAfterPost":true}'
if do_import; then fail "expired token stops the import"; fi
grep -q 'fresh token' "${TEST_DIR}/log" || fail "expired token stops the import"
check '[.statuses[].note] == ["two"] and (.uploads | length) == 1' "expired token stops the import, old resume file is used"

start_server
set_state '{"loginCode":428,"loginError":"twoFactorTokenNotFound"}'
if migrator import --target "$BASE" --user nobody --password x --email a@example.test; then fail "2FA login"; fi
check '.registered == []' "failed login never registers an account"
set_state '{"loginCode":400,"loginError":"invalidLoginCredentials"}'
if migrator import --target "$BASE" --user nobody --password x; then fail "registration needs --email"; fi
check '.registered == []' "registration needs --email"
migrator import --target "$BASE" --user nobody --password x --email a@example.test || fail "registration"
check '.registered[0].email == "a@example.test"' "registration with --email works"

printf '1..%d\n' "$count"
