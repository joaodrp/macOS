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
status=$("$TS" status --json 2>/dev/null || echo '{}')
q() { printf '%s' "$status" | "$JQ" -r "$1"; }
state=$(q '.BackendState // "NoState"')
host=$(q '.Self.HostName // empty | gsub("[^A-Za-z0-9._-]"; "-")'); host=${host:-$(hostname -s)}

if [ "$state" = "Running" ]; then echo "| sfimage=network"; else echo "| sfimage=network.slash"; fi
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
