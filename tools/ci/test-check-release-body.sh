#!/usr/bin/env bash
# Self-test for tools/ci/check-release-body.sh: made-up notes and a made-up
# server zip in a temporary folder, one case per rule. The Checks workflow
# runs it on every push to main and every day.
#
# Usage: tools/ci/test-check-release-body.sh
# Prints one line per case and ends with a RESULT line.

set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
check="${repo_root}/tools/ci/check-release-body.sh"

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

# A server zip whose Accomplice.dll has a known hash, and one without the DLL.
python3 - "${work}" <<'PY'
import sys
import zipfile

work = sys.argv[1]
with zipfile.ZipFile(work + "/good.zip", "w") as z:
    z.writestr("Mods/Accomplice/Accomplice.dll", b"MZ made-up mod file for the self-test")
    z.writestr("Mods/Accomplice/manifest.xml", b"<Manifest/>")
with zipfile.ZipFile(work + "/nodll.zip", "w") as z:
    z.writestr("Mods/Accomplice/manifest.xml", b"<Manifest/>")
PY
good=$(printf '%s' "MZ made-up mod file for the self-test" | sha256sum | cut -d' ' -f1)
wrong=$(printf '%s' "another file" | sha256sum | cut -d' ' -f1)
vt="VirusTotal scan of the mod file in this release: https://www.virustotal.com/gui/file"
footer="Hosting: [SurvivalServers.com](https://www.survivalservers.com/services/game_servers/probably_stolen/?utm_source=github&utm_medium=release_notes&utm_campaign=accomplice) runs Accomplice for you."

printf '## Server\n\n### Fixed\n\n- A made-up fix.\n\n---\n\n%s\n' "${footer}" > "${work}/expected.md"
# notes <file> <line to put below the rule, or empty> [<line to put above the rule>]
notes() {
    {
        printf '## Server\n\n### Fixed\n\n- A made-up fix.\n'
        [[ -n ${3:-} ]] && printf '%s\n' "$3"
        printf '\n---\n\n'
        [[ -n ${2:-} ]] && printf '%s\n\n' "$2"
        printf '%s\n' "${footer}"
    } > "$1"
}

passed=0
failed=0
# expect <want: pass|fail> <name> <published> [<zip>]
expect() {
    local want=$1 name=$2 pub=$3 zip=${4:-} got rc=0
    "${check}" "${work}/expected.md" "${pub}" ${zip:+"${zip}"} > "${work}/out" 2>&1 || rc=$?
    if (( rc == 0 )); then got=pass; elif (( rc == 1 )); then got=fail; else got="error rc ${rc}"; fi
    if [[ ${got} == "${want}" ]]; then
        passed=$(( passed + 1 ))
        echo "OK   ${name}: ${got}"
    else
        failed=$(( failed + 1 ))
        echo "BAD  ${name}: expected ${want}, got ${got}"
        sed 's/^/     /' "${work}/out"
    fi
}

notes "${work}/same.md" ""
expect pass "notes equal the CHANGELOG section" "${work}/same.md"

notes "${work}/vt-good.md" "${vt}/${good}"
expect pass "VirusTotal line naming the zip's DLL" "${work}/vt-good.md" "${work}/good.zip"

{ sed 's/$/\r/' "${work}/vt-good.md"; printf '  \r\n\r\n'; } > "${work}/vt-crlf.md"
expect pass "same notes with CRLF and trailing spaces" "${work}/vt-crlf.md" "${work}/good.zip"

notes "${work}/vt-wrong.md" "${vt}/${wrong}"
expect fail "VirusTotal line naming another file" "${work}/vt-wrong.md" "${work}/good.zip"

expect fail "VirusTotal line with no zip given" "${work}/vt-good.md"

expect fail "VirusTotal line, zip without Accomplice.dll" "${work}/vt-good.md" "${work}/nodll.zip"

notes "${work}/vt-two.md" "${vt}/${good}"$'\n\n'"${vt}/${good}"
expect fail "two VirusTotal lines" "${work}/vt-two.md" "${work}/good.zip"

notes "${work}/vt-above.md" "" $'\n'"${vt}/${good}"
expect fail "VirusTotal line above the rule" "${work}/vt-above.md" "${work}/good.zip"

notes "${work}/vt-short.md" "VirusTotal scan of the mod file in this release: https://www.virustotal.com/gui/file/${good:0:32}"
expect fail "VirusTotal line with a short hash" "${work}/vt-short.md" "${work}/good.zip"

notes "${work}/vt-http.md" "VirusTotal scan of the mod file in this release: http://www.virustotal.com/gui/file/${good}"
expect fail "VirusTotal line on another address" "${work}/vt-http.md" "${work}/good.zip"

notes "${work}/other.md" "Some other line added by hand."
expect fail "another line added by hand" "${work}/other.md" "${work}/good.zip"

notes "${work}/edited.md" ""
sed -i 's/A made-up fix/An edited fix/' "${work}/edited.md"
expect fail "a changelog line edited on the release page" "${work}/edited.md"

total=$(( passed + failed ))
if (( failed == 0 )); then
    echo "RESULT: PASS check-release-body self-test ${passed}/${total}"
else
    echo "RESULT: FAIL check-release-body self-test ${passed}/${total}"
    exit 1
fi
