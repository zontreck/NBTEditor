#!/bin/sh
# Waits for a Jenkins build, then shows how it went and what it made.
#
#   tool/dev/jenkins-build.sh [number] [project]    the last one, of NBTEditor
#
# The whole log ends up in build/jenkins-<project>-<number>.log.
set -eu
cd "$(dirname "$0")/../.."
project="${2:-NBTEditor}"
url="https://ci.zontreck.com/job/Projects/job/Dart/job/$project/job/main"
number="${1:-$(curl -fsS -m 30 "$url/lastBuild/buildNumber")}"
echo "$url/$number"
while :; do
  state="$(curl -gfsS -m 30 "$url/$number/api/json?tree=building,result" || true)"
  case "$state" in *'"building":false'*) break ;; esac
  sleep 20
done
mkdir -p build
log="build/jenkins-$project-$number.log"
curl -fsS "$url/$number/consoleText" > "$log"
grep -nE 'tests passed|ERROR|rror:|Failed in|✓|√|unstable|What went wrong|^Finished' "$log" |
  cut -c1-200 || true
curl -gfsS "$url/$number/api/json?tree=artifacts[fileName]" |
  grep -o '"fileName":"[^"]*"' | cut -d'"' -f4 || true
case "$state" in *'"SUCCESS"'*) ;; *) exit 1 ;; esac
