#!/usr/bin/env bash
# <xbar.title>Tailscale</xbar.title>
# <xbar.desc>Tailscale status, peers and connect/disconnect for tailscaled</xbar.desc>
# <xbar.dependencies>tailscale,jq</xbar.dependencies>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
# <swiftbar.refreshOnOpen>true</swiftbar.refreshOnOpen>

TS=/opt/homebrew/bin/tailscale
JQ=/opt/homebrew/bin/jq
# 3x3 dot grid template images (36x36 px at 144 dpi): "T" dots solid when connected, all faded when not
ICON_ON=iVBORw0KGgoAAAANSUhEUgAAACQAAAAkCAQAAABLCVATAAAAAmJLR0QA/4ePzL8AAAAJcEhZcwAAFiUAABYlAUlSJPAAAAE6SURBVEjH5ZYxboNAEEVfQpEDQMMFqOhcoMg14gw5hHMDV74BpE2Ru2ApTToqJJdWGtxZSkmKXY/W40CWmCJKhmJGb75mlmVXA/w2u5EoJiWio+H9TOHJT4UWJCJpeZPYm9/a6onTKyGWrt7cFErVC6fKe3BTKFKJSHkPbgp1KtEp78FNoUYlGuU9eADAkTtCwS2tjSbw2c7Rv7CCmp6a4jpe0stT/pwXDu7ppctUTq0S9XRuzlF/sWOTubkiW4W3yvvy+fZotq824zn6gxZIFHNPRswHR7UXLzyTs2d3xpX+u7lWspK44lHiC31gqy+cXiEHu6qCyuEZr3ZVX+jH59pa8bXKO/rxubZUfKnyjn58rg3dqclzbaP4RuUd/fhc2xGSCa94stGQHoCYnAdy+eM42dCdGtJfa59pcOJWzh3CkAAAAABJRU5ErkJggg==
ICON_OFF=iVBORw0KGgoAAAANSUhEUgAAACQAAAAkCAQAAABLCVATAAAAAmJLR0QA/4ePzL8AAAAJcEhZcwAAFiUAABYlAUlSJPAAAACUSURBVEjH7ZMhDsMwDEXfVrADLKQXCArb/Y9QFpQLjATuAANprdXEnlRQVTb51rP1rUj5cLa6STdTSHQq792Gk29GL7KsNBbp3fy+uuefW5lZrrr5MCrqwUWpgw+jpAZJqYMPo64GXamDD6OqBlWpg08AfHjwFNxoa/cHP+wfXbgiazaPrNk8smZXZM3mkTWbny9rX2nQiXHmixPaAAAAAElFTkSuQmCC
# Status dots for peer rows (20x20 px at 144 dpi): green online, grey offline
export DOT_ON=iVBORw0KGgoAAAANSUhEUgAAABQAAAAUBAMAAAB/pwA+AAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAASUExURQAAADTHWTTHWTTHWTTHWTTHWScSbAkAAAAFdFJOUwAWdNZbzzokmwAAAAlwSFlzAAAWJQAAFiUBSVIk8AAAAENJREFUCNdjYCANMCoHK0KZrqGhoQ5gFguQFRoCZoqCmKECIKYqmKkAYpqCmQYgJpgVGoAmiqQWyQQkc5FsQ3YDXgAAuEUVc8+npwcAAAAASUVORK5CYII=
export DOT_OFF=iVBORw0KGgoAAAANSUhEUgAAABQAAAAUBAMAAAB/pwA+AAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAASUExURQAAAI6Ok46Ok46Ok46Ok46Ok7BfYbQAAAAFdFJOUwAWdNZbzzokmwAAAAlwSFlzAAAWJQAAFiUBSVIk8AAAAENJREFUCNdjYCANMCoHK0KZrqGhoQ5gFguQFRoCZoqCmKECIKYqmKkAYpqCmQYgJpgVGoAmiqQWyQQkc5FsQ3YDXgAAuEUVc8+npwcAAAAASUVORK5CYII=
status=$("$TS" status --json 2>/dev/null)
printf '%s' "$status" | "$JQ" -e 'type == "object"' >/dev/null 2>&1 || status='{"BackendState":"DaemonDown"}'
q() { printf '%s' "$status" | "$JQ" -r "$1"; }
state=$(q '.BackendState // "NoState"')

if [ "$state" = "Running" ]; then echo "| templateImage=$ICON_ON"; else echo "| templateImage=$ICON_OFF"; fi
echo "---"
# One item per node (this Mac first, then peers online-first); each has a submenu
# whose entries copy the short name, MagicDNS name or Tailscale IP.
# Values are reduced to safe characters because they end up in a shell command.
# shellcheck disable=SC2016 # $v is a jq variable, not a shell one
q '
  def copy($v): "bash=/bin/sh param1=-c param2=\"printf %s \($v) | pbcopy\" terminal=false";
  def info: {
    n: ((((.DNSName // "") | split(".")[0] | select(. != "")) // (.HostName // "")) | gsub("[^A-Za-z0-9._-]"; "-") | sub("^[-.]+"; "")),
    f: ((.DNSName // "") | rtrimstr(".") | gsub("[^A-Za-z0-9.-]"; "-") | sub("^[-.]+"; "")),
    i: (((.TailscaleIPs // [])[0] // "") | gsub("[^0-9A-Fa-f.:]"; "")),
    o: .Online };
  def menu:
    "--\(.n) | sfimage=tag tooltip=\"Copy name\" \(copy(.n))",
    (select(.f != "") | "--\(.f) | sfimage=globe tooltip=\"Copy MagicDNS name\" \(copy(.f))"),
    (select(.i != "") | "--\(.i) | sfimage=number tooltip=\"Copy Tailscale IP\" \(copy(.i))");
  (.Self // empty | info | select(.n != "") | "\(.n) (this Mac) | sfimage=laptopcomputer \(copy(.n))", menu, "---"),
  ([.Peer // {} | .[] | info | select(.n != "")] | sort_by((.o | not), .n) | .[]
    | "\(.n) | image=\(if .o then $ENV.DOT_ON else $ENV.DOT_OFF end) tooltip=\(if .o then "online" else "offline" end) \(copy(.n))", menu)'
echo "---"
# Only a flagless `up` keeps the saved prefs implicitly, and only outside NeedsLogin: any flag
# (even --timeout) makes `up` demand every non-default pref, so time out externally instead.
# `tailscale login` would start an empty profile, so logging in restates the saved prefs.
login_params() {
  "$TS" debug prefs 2>/dev/null | "$JQ" -r '
    ["up"]
    + (if .RunSSH then ["--ssh"] else [] end)
    + (if (.Hostname // "") != "" then ["--hostname=" + (.Hostname | gsub("[^A-Za-z0-9-]"; ""))] else [] end)
    + (if .RouteAll then ["--accept-routes"] else [] end)
    + (if .CorpDNS == false then ["--accept-dns=false"] else [] end)
    + (if .ShieldsUp then ["--shields-up"] else [] end)
    | to_entries | map("param\(.key + 1)=\(.value)") | join(" ")'
}
case "$state" in
  Running) echo "Disconnect | bash=$TS param1=down terminal=false refresh=true" ;;
  Stopped) echo "Connect | bash=/opt/homebrew/bin/gtimeout param1=10 param2=$TS param3=up terminal=false refresh=true" ;;
  NeedsLogin) echo "Log in... | bash=$TS $(login_params || echo param1=up) terminal=true refresh=true" ;;
  NeedsMachineAuth) echo "Waiting for admin approval" ;;
  NoState) echo "Tailscale is starting" ;;
  DaemonDown) echo "tailscaled is not running" ;;
  *) echo "Tailscale: $state" ;;
esac
