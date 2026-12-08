#!/bin/bash
# Installiert die App nach ~/Applications und startet sie bei jeder Anmeldung.
set -euo pipefail
cd "$(dirname "$0")"

LABEL="de.sven.claude-usage-bar"
SRC="build/Claude Usage Bar.app"
DEST="$HOME/Applications"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"

if [ ! -d "$SRC" ]; then
    echo "Erst ./build.sh app ausführen."
    exit 1
fi

mkdir -p "$DEST" "$HOME/Library/LaunchAgents"

# Alte Version entladen und warten, bis der Dienst wirklich weg ist
# (sofortiges bootstrap danach scheitert sonst mit "Input/output error").
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1 || break
    sleep 0.5
done

rm -rf "$DEST/Claude Usage Bar.app"
cp -R "$SRC" "$DEST/"

cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key>
    <array><string>$DEST/Claude Usage Bar.app/Contents/MacOS/claude-usage-bar</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key>
    <dict><key>SuccessfulExit</key><false/></dict>
</dict>
</plist>
PLISTEOF

plutil -lint "$PLIST" >/dev/null

started=0
for _ in 1 2 3; do
    if launchctl bootstrap "$DOMAIN" "$PLIST" 2>/dev/null; then
        started=1
        break
    fi
    sleep 1
done
if [ "$started" -ne 1 ]; then
    echo "launchctl bootstrap schlug dreimal fehl. Fehlermeldung:"
    launchctl bootstrap "$DOMAIN" "$PLIST" || true
    echo "Zustand des Dienstes:"
    launchctl print "$DOMAIN/$LABEL" 2>&1 | head -20 || true
    exit 1
fi
echo "Installiert. Die Balken erscheinen jetzt in der Menüleiste und starten bei jeder Anmeldung."
