#!/usr/bin/env bash
# Compares a release's published notes with the notes built from CHANGELOG.md
# by tools/ci/extract-changelog.sh. They must be equal, with one allowed
# difference: below the last '---' rule the published notes may carry ONE line
# that links the VirusTotal scan of the mod file:
#
#   VirusTotal scan of the mod file in this release: https://www.virustotal.com/gui/file/<sha256>
#
# The README promises that line on every release, and it can only be written
# once the release's zip exists, so CHANGELOG.md doesn't hold it. When the line
# is there, the server zip must be given, and the hash in the line must be the
# SHA-256 of Mods/Accomplice/Accomplice.dll inside that zip.
#
# Usage:
#   tools/ci/check-release-body.sh <expected-body> <published-body> [<server-zip>]
#
# Exit 0 = the notes match; 1 = they don't (the reason is on stderr); 2 = usage.

set -euo pipefail

expected=${1:-}
published=${2:-}
zip=${3:-}
if [[ -z ${expected} || -z ${published} ]]; then
    echo "usage: check-release-body.sh <expected-body> <published-body> [<server-zip>]" >&2
    exit 2
fi
for f in "${expected}" "${published}"; do
    [[ -f ${f} ]] || { echo "check-release-body: no such file: ${f}" >&2; exit 2; }
done
if [[ -n ${zip} && ! -f ${zip} ]]; then
    echo "check-release-body: no such zip: ${zip}" >&2
    exit 2
fi

python3 - "${expected}" "${published}" "${zip}" <<'PY'
import difflib
import hashlib
import re
import sys
import zipfile

exp_path, pub_path, zip_path = sys.argv[1:4]
DLL = "Mods/Accomplice/Accomplice.dll"
VT = re.compile(r"^VirusTotal scan of the mod file in this release: "
                r"https://www\.virustotal\.com/gui/file/([0-9a-f]{64})$")


def fail(msg):
    print("check-release-body: " + msg, file=sys.stderr)
    sys.exit(1)


def read_lines(path):
    with open(path, encoding="utf-8") as f:
        text = f.read().replace("\r", "")
    lines = [line.rstrip() for line in text.split("\n")]
    while lines and not lines[-1]:
        lines.pop()
    return lines


exp = read_lines(exp_path)
pub = read_lines(pub_path)

mentions = [i for i, line in enumerate(pub) if "virustotal" in line.lower()]
exact = [i for i in mentions if VT.match(pub[i])]
if len(mentions) != len(exact):
    fail("a line mentions VirusTotal but is not exactly 'VirusTotal scan of the mod file "
         "in this release: https://www.virustotal.com/gui/file/<sha256>'")
if len(exact) > 1:
    fail("%d VirusTotal lines; one at most" % len(exact))

named = None
if exact:
    i = exact[0]
    rules = [j for j, line in enumerate(pub) if line == "---"]
    if not rules or i < rules[-1]:
        fail("the VirusTotal line must sit below the last '---' rule, beside the hosting line")
    named = VT.match(pub[i]).group(1)
    del pub[i]
    # The line was added with a blank line beside it; take one away with it.
    if i < len(pub) and pub[i] == "":
        del pub[i]
    elif i > 0 and pub[i - 1] == "":
        del pub[i - 1]

if pub != exp:
    for line in difflib.unified_diff(exp, pub, "CHANGELOG section", "published notes", lineterm=""):
        print(line, file=sys.stderr)
    fail("the published notes differ from the CHANGELOG section; fix CHANGELOG.md and copy "
         "release-body.md onto the release")

if named is None:
    print("release notes match CHANGELOG (no VirusTotal line)")
    sys.exit(0)

if not zip_path:
    fail("the notes link a VirusTotal scan, but no server zip was given to check it against")
with zipfile.ZipFile(zip_path) as z:
    if DLL not in z.namelist():
        fail("the server zip has no " + DLL)
    actual = hashlib.sha256(z.read(DLL)).hexdigest()
if actual != named:
    fail("the VirusTotal line names %s, but the zip's Accomplice.dll is %s" % (named, actual))
print("release notes match CHANGELOG; the VirusTotal line names the zip's Accomplice.dll (%s)" % actual)
PY
