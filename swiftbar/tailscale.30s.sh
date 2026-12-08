#!/usr/bin/env bash
# <xbar.title>Tailscale</xbar.title>
# <xbar.desc>Tailscale status, peers and connect/disconnect for tailscaled</xbar.desc>
# <xbar.dependencies>tailscale,jq</xbar.dependencies>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>

TS=/opt/homebrew/bin/tailscale
JQ=/opt/homebrew/bin/jq
# 3x3 dot grid template images (36x36 px at 144 dpi): "T" dots solid when connected, all faded when not
ICON_ON=iVBORw0KGgoAAAANSUhEUgAAACQAAAAkCAQAAABLCVATAAAAAmJLR0QA/4ePzL8AAAAJcEhZcwAAFiUAABYlAUlSJPAAAAE6SURBVEjH5ZYxboNAEEVfQpEDQMMFqOhcoMg14gw5hHMDV74BpE2Ru2ApTToqJJdWGtxZSkmKXY/W40CWmCJKhmJGb75mlmVXA/w2u5EoJiWio+H9TOHJT4UWJCJpeZPYm9/a6onTKyGWrt7cFErVC6fKe3BTKFKJSHkPbgp1KtEp78FNoUYlGuU9eADAkTtCwS2tjSbw2c7Rv7CCmp6a4jpe0stT/pwXDu7ppctUTq0S9XRuzlF/sWOTubkiW4W3yvvy+fZotq824zn6gxZIFHNPRswHR7UXLzyTs2d3xpX+u7lWspK44lHiC31gqy+cXiEHu6qCyuEZr3ZVX+jH59pa8bXKO/rxubZUfKnyjn58rg3dqclzbaP4RuUd/fhc2xGSCa94stGQHoCYnAdy+eM42dCdGtJfa59pcOJWzh3CkAAAAABJRU5ErkJggg==
ICON_OFF=iVBORw0KGgoAAAANSUhEUgAAACQAAAAkCAQAAABLCVATAAAAAmJLR0QA/4ePzL8AAAAJcEhZcwAAFiUAABYlAUlSJPAAAACUSURBVEjH7ZMhDsMwDEXfVrADLKQXCArb/Y9QFpQLjATuAANprdXEnlRQVTb51rP1rUj5cLa6STdTSHQq792Gk29GL7KsNBbp3fy+uuefW5lZrrr5MCrqwUWpgw+jpAZJqYMPo64GXamDD6OqBlWpg08AfHjwFNxoa/cHP+wfXbgiazaPrNk8smZXZM3mkTWbny9rX2nQiXHmixPaAAAAAElFTkSuQmCC
status=$("$TS" status --json 2>/dev/null || echo '{}')
q() { printf '%s' "$status" | "$JQ" -r "$1"; }
state=$(q '.BackendState // "NoState"')
host=$(q '.Self.HostName // empty | gsub("[^A-Za-z0-9._-]"; "-")'); host=${host:-$(hostname -s)}

if [ "$state" = "Running" ]; then echo "| templateImage=$ICON_ON"; else echo "| templateImage=$ICON_OFF"; fi
echo "---"
echo "$host  $(q '.Self.TailscaleIPs[0]? // "not connected"')"
echo "---"
q '[.Peer // {} | .[] | .n = (((.DNSName | split(".")[0] | select(. != "")) // .HostName) | gsub("[^A-Za-z0-9._-]"; "-"))] | sort_by((.Online | not), .n) | .[]
  | "\(.n)  \(if .Online then "online" else "offline" end) | bash=/bin/sh param1=-c param2=\"printf %s \(.n) | pbcopy\" terminal=false"'
echo "---"
if [ "$state" = "Running" ]; then
  echo "Disconnect | bash=$TS param1=down terminal=false refresh=true"
else
  echo "Connect | bash=$TS param1=up param2=--ssh param3=--accept-dns=true param4=--hostname=$host terminal=false refresh=true"
fi
echo "Refresh | refresh=true"
