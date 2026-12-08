#!/usr/bin/env bash
# <xbar.title>Control D</xbar.title>
# <xbar.desc>ctrld health checks and Control D shortcuts</xbar.desc>
# <xbar.dependencies>ctrld,dig,tailscale,jq</xbar.dependencies>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
# <swiftbar.refreshOnOpen>true</swiftbar.refreshOnOpen>

# A domain the Control D profile blocks: ctrld answers 0.0.0.0 when filtering works
BLOCK_TEST=scorecardresearch.com
TS=/opt/homebrew/bin/tailscale
JQ=/opt/homebrew/bin/jq
CTRLD=/usr/local/bin/ctrld
CDCTL=/opt/homebrew/bin/cdctl
# This Mac's device name in the Control D account
DEVICE=$(scutil --get LocalHostName 2>/dev/null)
# Optional local menu bar logo (template PNG, kept out of this repo); shield symbol otherwise
ICON_FILE="$HOME/.local/share/swiftbar/controld-template.png"
# Status dots (20x20 px at 144 dpi): green pass, red fail
DOT_OK=iVBORw0KGgoAAAANSUhEUgAAABQAAAAUBAMAAAB/pwA+AAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAASUExURQAAADTHWTTHWTTHWTTHWTTHWScSbAkAAAAFdFJOUwAWdNZbzzokmwAAAAlwSFlzAAAWJQAAFiUBSVIk8AAAAENJREFUCNdjYCANMCoHK0KZrqGhoQ5gFguQFRoCZoqCmKECIKYqmKkAYpqCmQYgJpgVGoAmiqQWyQQkc5FsQ3YDXgAAuEUVc8+npwcAAAAASUVORK5CYII=
DOT_FAIL=iVBORw0KGgoAAAANSUhEUgAAABQAAAAUBAMAAAB/pwA+AAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAASUExURQAAAP87MP87MP87MP87MP87MBUoiuoAAAAFdFJOUwAWdNZbzzokmwAAAAlwSFlzAAAWJQAAFiUBSVIk8AAAAENJREFUCNdjYCANMCoHK0KZrqGhoQ5gFguQFRoCZoqCmKECIKYqmKkAYpqCmQYgJpgVGoAmiqQWyQQkc5FsQ3YDXgAAuEUVc8+npwcAAAAASUVORK5CYII=

ask() { /usr/bin/dig +short +time=2 +tries=1 "$1" @127.0.0.1 2>/dev/null; }

rows=()
failed=0
check() { # $1=label $2=tooltip, then the test command
  local label=$1 tip=$2 img=$DOT_OK
  shift 2
  if ! "$@" >/dev/null 2>&1; then img=$DOT_FAIL; failed=$((failed + 1)); fi
  # refresh=true keeps the row clickable (re-runs the checks)
  rows+=("$label | image=$img tooltip=\"$tip\" refresh=true")
}

running() { launchctl print system/ctrld 2>/dev/null | grep -q 'state = running'; }
dns_is_ctrld() { # every nameserver of the default (unscoped) resolver is ctrld
  local ns
  ns=$(scutil --dns | awk '/^DNS configuration \(for scoped/{exit} /^resolver #1$/{f=1; next} /^resolver/{f=0} f && /nameserver\[[0-9]+\]/{print $3}' | sort -u)
  [ "$ns" = 127.0.0.1 ]
}
reaches_controld() { ask verify.controld.com | grep -qx 'api.controld.com.'; }
filters() { ask "$BLOCK_TEST" | grep -qx '0.0.0.0'; }
tailnet_split() { ask "$1" | grep -q '^100\.'; }

up=false
running && up=true
check "ctrld service running" "launchd job system/ctrld" $up
check "System DNS uses ctrld" "Every default nameserver is 127.0.0.1" dns_is_ctrld
# With ctrld down every lookup below would only time out, so skip them
if $up; then
  check "Control D reachable" "verify.controld.com resolves via ctrld" reaches_controld
  check "Filtering active" "$BLOCK_TEST is blocked (0.0.0.0)" filters
  self=$("$TS" status --json 2>/dev/null | "$JQ" -r 'select(.BackendState == "Running") | .Self.DNSName // empty' 2>/dev/null | sed 's/\.$//')
  if [ -n "$self" ]; then
    check "Tailnet names via Tailscale" "$self resolves to a 100.x address" tailnet_split "$self"
  fi
fi

# Account side (optional): the device must exist and be active, or Control D answers unfiltered
account=()
if $up && [ -x "$CDCTL" ] && [ -n "$DEVICE" ]; then
  dev=$("$CDCTL" device get "$DEVICE" --json -q --no-retry --timeout 3 2>/dev/null)
  case $? in
    0)
      status=$(printf '%s' "$dev" | "$JQ" -r '.status // "unknown"')
      profile=$(printf '%s' "$dev" | "$JQ" -r '.profile.name // "no profile"' | tr -d '|\n')
      device_active() { [ "$status" = active ]; }
      check "Device $DEVICE active" "Control D device status: $status" device_active
      account+=("Profile: $profile | sfimage=list.bullet.rectangle href=https://controld.com/dashboard/profiles")
      ;;
    3) check "Device $DEVICE in account" "No Control D device named $DEVICE" false ;;
    4) account+=("cdctl not signed in | sfimage=person.crop.circle.badge.exclamationmark tooltip=\"Run: cdctl auth login --token-stdin\" bash=$CDCTL param1=auth param2=status terminal=true") ;;
    *) account+=("Control D API unreachable | sfimage=icloud.slash tooltip=\"cdctl device get $DEVICE failed\" refresh=true") ;;
  esac
fi

if ! $up; then echo "| sfimage=shield.slash"
elif [ "$failed" -gt 0 ]; then echo "| sfimage=exclamationmark.shield"
elif [ -f "$ICON_FILE" ]; then echo "| templateImage=$(base64 < "$ICON_FILE" | tr -d '\n')"
else echo "| sfimage=checkmark.shield"; fi
echo "---"
if [ "$failed" -eq 0 ]; then echo "Control D: protected"; else echo "Control D: $failed check(s) failing"; fi
echo "---"
printf '%s\n' "${rows[@]}"
[ ${#account[@]} -gt 0 ] && printf '%s\n' "${account[@]}"
echo "---"
echo "Open dashboard | href=https://controld.com/dashboard"
echo "Configuration status page | href=https://controld.com/config"
if $up; then
  echo "Restart ctrld... | bash=/usr/bin/sudo param1=$CTRLD param2=restart terminal=true refresh=true"
else
  # `ctrld restart` aborts on a stopped (unloaded) service: load it, or kick a loaded one
  start="if launchctl print system/ctrld >/dev/null 2>&1; then launchctl kickstart -k system/ctrld; else launchctl bootstrap system /Library/LaunchDaemons/ctrld.plist; fi"
  echo "Start ctrld... | bash=/usr/bin/sudo param1=/bin/sh param2=-c param3=\"$start\" terminal=true refresh=true"
fi
