#!/usr/bin/env bash
# Privacy guard for Jonas.
# Promise: meetings stay on the iPhone; only meeting text, the glossary and past summaries go to Anthropic
# for briefs, and only with a saved key.
# Enforced here:
#   1. Network hosts: api.anthropic.com anywhere (console.anthropic.com as plain text); Google's sign-in and Drive
#      hosts only in GoogleDrive.swift (meetings saved to the user's own Drive when they turn it on).
#   2. Only ClaudeClient.swift and GoogleDrive.swift may use a network API (URLSession, web views, sockets...).
#   3. No analytics or tracking SDK names appear in app code.
#   4. Only CalendarReminders.swift may read the calendar (EventKit). What a recorded meeting's invite adds to a prompt
#      (short names, cleaned description) goes through MeetingInvite, behind its Settings switches (0.9.5).
#   5. Only DeviceLink.swift may use Multipeer Connectivity (direct, encrypted links to the user's own nearby devices).
#   6. Only TopicsViews.swift may use the camera or photo picker (photos the user takes on purpose, from 0.4).
#   7. Only ActionChatViews.swift may open a mail draft (Apple's mail sheet, or the Mac's email sharing), so mail
#      only ever opens for the user to finish and send themselves (0.9.1).
#   8. Only TeamsLink.swift may name Microsoft's chat link, which the system opens on the user's tap; nothing is fetched (0.12).
#   9. What a voice sounds like stays in KnownVoices.swift and the files that work it out: nothing that sends may name it (0.14).
#  10. People's photos stay in the app's own storage: no file that sends or writes for the AI, Drive or another device may name them (0.52).
#  11. What Jonas uses is counted in ClaudeClient.swift and stays on the user's devices and iCloud: nothing written for the AI or Drive may name it (0.67).
# Usage: scripts/privacy-guard.sh [source-dir]   (default: RecapLaps)
#        scripts/privacy-guard.sh --self-test
set -euo pipefail

ALLOWED_HOSTS='^(api\.anthropic\.com|console\.anthropic\.com)$'
NETWORK_FILES='^(ClaudeClient|GoogleDrive)\.swift$'
GOOGLE_HOSTS='^(accounts\.google\.com|oauth2\.googleapis\.com|www\.googleapis\.com)$'
GOOGLE_FILES='^GoogleDrive\.swift$'
TEAMS_HOST='^teams\.microsoft\.com$'
TEAMS_FILES='^TeamsLink\.swift$'
# Names inside a PowerPoint file, not addresses anything reaches (0.21).
SLIDE_NAMES='^schemas\.openxmlformats\.org$'
SLIDE_FILES='^SlideFile\.swift$'
NETWORK_APIS='URLSession|NWConnection|CFNetwork|NSURLConnection|AsyncImage|WKWebView|SFSafariViewController|import Network|import WebKit|NSStream|CFStream'
CALENDAR_FILES='^(CalendarReminders|PutOnCalendar)\.swift$'
CALENDAR_APIS='import EventKit|EKEventStore|EKEvent[^a-zA-Z]'
CAMERA_FILES='^TopicsViews\.swift$'
CAMERA_APIS='UIImagePickerController|AVCaptureSession|AVCaptureDevice|PhotosPicker|PHPickerViewController|PHPhotoLibrary'
LINK_FILES='^DeviceLink\.swift$'
LINK_APIS='MCSession[^a-zA-Z]|MCNearbyService|MCPeerID\(|MCAdvertiserAssistant|MCBrowserViewController'
MAIL_FILES='^ActionChatViews\.swift$'
MAIL_APIS='MFMailComposeViewController|composeEmail|mailto:'
VOICE_FILES='^(KnownVoices|VoiceEngine|Voices|MeetingSession|VoiceNameViews|ProjectEdits)\.swift$'
VOICE_APIS='KnownVoice|VoiceMemory|VoiceBook'
PHOTO_SENDERS='^(ClaudeClient|GoogleDrive|LivingDocs|DeviceLink|AppLookup|GivenReader|Summarizer|MeetingInvite|[A-Za-z]*Prompt)\.swift$'
USAGE_SENDERS='^(GoogleDrive|LivingDocs|DeviceLink|AppLookup|GivenReader|Summarizer|MeetingInvite|[A-Za-z]*Prompt)\.swift$'
BANNED='Firebase|Amplitude|Mixpanel|Segment|Sentry|Crashlytics|AppsFlyer|Adjust|FacebookSDK|GoogleAnalytics|TelemetryDeck'

check() {
  local dir="$1" fail=0
  while IFS= read -r line; do
    file="${line%%:*}"
    host=$(echo "$line" | grep -oE '(https?|wss?)://[^/"[:space:])]+' | sed -E 's#(https?|wss?)://##')
    for h in $host; do
      if [[ "$h" =~ $GOOGLE_HOSTS ]] && [[ "$(basename "$file")" =~ $GOOGLE_FILES ]]; then continue; fi
      if [[ "$h" =~ $TEAMS_HOST ]] && [[ "$(basename "$file")" =~ $TEAMS_FILES ]]; then continue; fi
      if [[ "$h" =~ $SLIDE_NAMES ]] && [[ "$(basename "$file")" =~ $SLIDE_FILES ]]; then continue; fi
      if ! [[ "$h" =~ $ALLOWED_HOSTS ]]; then
        echo "FAIL: $file uses host $h (not on the allowed list)"
        fail=1
      fi
    done
  done < <(grep -rnE '(https?|wss?)://' "$dir" --include='*.swift' || true)

  while IFS= read -r file; do
    if ! [[ "$(basename "$file")" =~ $NETWORK_FILES ]]; then
      echo "FAIL: $file uses a network API (only ClaudeClient.swift may)"
      fail=1
    fi
  done < <(grep -rlE "$NETWORK_APIS" "$dir" --include='*.swift' || true)

  while IFS= read -r file; do
    if ! [[ "$(basename "$file")" =~ $CALENDAR_FILES ]]; then
      echo "FAIL: $file reads the calendar (only CalendarReminders.swift and PutOnCalendar.swift may)"
      fail=1
    fi
  done < <(grep -rlE "$CALENDAR_APIS" "$dir" --include='*.swift' || true)

  while IFS= read -r file; do
    if ! [[ "$(basename "$file")" =~ $LINK_FILES ]]; then
      echo "FAIL: $file uses Multipeer Connectivity (only DeviceLink.swift may)"
      fail=1
    fi
  done < <(grep -rlE "$LINK_APIS" "$dir" --include='*.swift' || true)

  while IFS= read -r file; do
    if ! [[ "$(basename "$file")" =~ $CAMERA_FILES ]]; then
      echo "FAIL: $file uses the camera or photo library (only TopicsViews.swift may)"
      fail=1
    fi
  done < <(grep -rlE "$CAMERA_APIS" "$dir" --include='*.swift' || true)

  while IFS= read -r file; do
    if ! [[ "$(basename "$file")" =~ $MAIL_FILES ]]; then
      echo "FAIL: $file opens a mail draft (only ActionChatViews.swift may)"
      fail=1
    fi
  done < <(grep -rlE "$MAIL_APIS" "$dir" --include='*.swift' || true)

  while IFS= read -r file; do
    if ! [[ "$(basename "$file")" =~ $VOICE_FILES ]]; then
      echo "FAIL: $file touches what voices sound like"
      fail=1
    fi
  done < <(grep -rlE "$VOICE_APIS" "$dir" --include='*.swift' || true)

  while IFS= read -r file; do
    if [[ "$(basename "$file")" =~ $PHOTO_SENDERS ]]; then
      echo "FAIL: $file names people's photos, which never leave the user's devices and iCloud"
      fail=1
    fi
  done < <(grep -rl 'PersonPhotos' "$dir" --include='*.swift' || true)

  while IFS= read -r file; do
    if [[ "$(basename "$file")" =~ $USAGE_SENDERS ]]; then
      echo "FAIL: $file names the usage counts, which never go to the AI or Drive"
      fail=1
    fi
  done < <(grep -rlE 'Usage(Log|Book|File|Row)' "$dir" --include='*.swift' || true)

  if grep -rnE "import ($BANNED)" "$dir" --include='*.swift'; then
    echo "FAIL: analytics or tracking SDK imported"
    fail=1
  fi
  return $fail
}

self_test() {
  local tmp; tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' RETURN
  mkdir -p "$tmp/clean" "$tmp/host" "$tmp/net" "$tmp/sdk" "$tmp/cal" "$tmp/link" "$tmp/ghost" "$tmp/cam" "$tmp/mail" "$tmp/teams" "$tmp/voice"
  printf 'let u = URL(string: "https://api.anthropic.com/v1/messages")!\nURLSession.shared\n' > "$tmp/clean/ClaudeClient.swift"
  printf 'let s = "plain"\n' > "$tmp/clean/Other.swift"
  printf 'let u = URL(string: "https://example.com/x")!\n' > "$tmp/host/ClaudeClient.swift"
  printf 'let s = URLSession.shared\n' > "$tmp/net/Leak.swift"
  printf 'import Firebase\n' > "$tmp/sdk/A.swift"
  printf 'import EventKit\n' > "$tmp/clean/CalendarReminders.swift"
  printf 'import EventKit\nlet s = EKEventStore()\n' > "$tmp/cal/BriefPrompt.swift"
  printf 'let s = MCSession(peer: p)\n' > "$tmp/clean/DeviceLink.swift"
  printf 'let s = MCSession(peer: p)\n' > "$tmp/link/HomeView.swift"
  printf 'let c = UIImagePickerController()\n' > "$tmp/cam/HomeView.swift"
  printf 'let m = MFMailComposeViewController()\n' > "$tmp/clean/ActionChatViews.swift"
  printf 'let m = MFMailComposeViewController()\n' > "$tmp/mail/HomeView.swift"
  printf 'let u = "https://www.googleapis.com/drive/v3/files"\nURLSession.shared\n' > "$tmp/clean/GoogleDrive.swift"
  printf 'let u = "https://www.googleapis.com/drive/v3/files"\n' > "$tmp/ghost/BriefPrompt.swift"
  check "$tmp/clean" >/dev/null || { echo "SELF-TEST FAIL: clean tree rejected"; return 1; }
  printf 'let u = "https://teams.microsoft.com/l/chat/0/0"\n' > "$tmp/clean/TeamsLink.swift"
  printf 'let u = "https://teams.microsoft.com/l/chat/0/0"\n' > "$tmp/teams/HomeView.swift"
  printf 'let p = KnownVoices.shared\n' > "$tmp/clean/VoiceEngine.swift"
  printf 'let p = KnownVoices.shared.people\n' > "$tmp/voice/ClaudeClient.swift"
  check "$tmp/clean" >/dev/null || { echo "SELF-TEST FAIL: clean tree with the Teams link rejected"; return 1; }
  for bad in host net sdk cal link ghost cam mail teams voice; do
    if check "$tmp/$bad" >/dev/null; then echo "SELF-TEST FAIL: $bad case not caught"; return 1; fi
  done
  echo "Self-test passed."
}

if [[ "${1:-}" == "--self-test" ]]; then self_test; exit $?; fi
dir="${1:-RecapLaps}"
if check "$dir"; then echo "Privacy guard passed for $dir."; else exit 1; fi
