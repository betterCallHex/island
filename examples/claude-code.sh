#!/bin/sh
payload=$(cat)
field() { printf '%s' "$payload" | plutil -extract "$1" raw -o - - 2>/dev/null; }

island=${ISLAND:-island}
id="claude-$(field session_id | cut -c1-8)"
project=$(basename "$(field cwd)")

working() {
    "$island" show id="$id" icon=sparkle tint="#D97757" title="Claude · $project" subtitle="$1" busy=true ttl=0
}

case $1 in
    start) working "Thinking…" ;;
    tool) working "$(field tool_name)" ;;
    attention) "$island" show id="$id" icon=hand.raised.fill tint=orange subtitle="$(field message)" busy=false alert=true ;;
    stop) "$island" show id="$id" icon=checkmark.circle.fill tint=green subtitle=Done busy=false ttl=6 alert=true ;;
    end) "$island" dismiss id="$id" ;;
esac >/dev/null 2>&1
exit 0
