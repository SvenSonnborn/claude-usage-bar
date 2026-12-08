# Claude Usage Bar

Zeigt in der macOS-Menüleiste zwei Balken: 5h-Limit (mit Restzeit bis zum Reset) und Wochenlimit
von Claude Code. Im Klick-Menü stehen alle Accounts mit genauer Reset-Zeit.

Inoffizielles Hobbyprojekt, nicht mit Anthropic verbunden. Der Abruf nutzt einen undokumentierten
Endpunkt und kann sich jederzeit ändern.

## Voraussetzungen

- macOS mit den Xcode Command Line Tools (`xcode-select --install`), darin steckt `swiftc`
- Claude Code ist auf dem Mac angemeldet (das Token liegt im Schlüsselbund)

## Installieren

```bash
git clone https://github.com/SvenSonnborn/claude-usage-bar.git
cd claude-usage-bar
./build.sh test                  # Selbsttests der Logik
./build.sh once                  # holt die Werte einmal und druckt sie im Terminal
./build.sh app && ./install.sh   # App bauen, installieren, Autostart einrichten
```

Weitere Befehle:

```bash
./build.sh run       # startet die Menüleisten-App im Vordergrund (Strg+C beendet)
./uninstall.sh       # wieder entfernen
```

## Accounts

`~/.config/claude-usage-bar/config.json` wird beim ersten Start angelegt. Der erste Eintrag steht in der
Menüleiste, alle weiteren nur im Dropdown. Pro Account gibt es `name` und `configDir` (Ordner mit der
Claude-Code-Konfiguration, z. B. `~/.claude-work`). Optional: `"keychainService": "..."`, falls der
Schlüsselbund-Name von der Berechnung abweicht (`./build.sh once` nennt dann die vorhandenen Namen).

## Abfrage-Takt

`"pollSeconds": 300` in der Config (Standard 300, mindestens 120). Der Endpunkt drosselt schnell, bei
"Zu viele Abfragen" bleiben die zuletzt geholten Zahlen stehen und die App pausiert mindestens 5 Minuten.

## Größe

In derselben Config: `"layout": "one-row"` (Standard, eine große Zeile) oder `"two-rows"` (kompakt,
zwei kleine Zeilen übereinander). Nach einer Änderung die App neu starten (`./install.sh` oder abmelden).

## Hinweise

- Die App liest das Claude-Code-Token nur, sie erneuert oder schreibt es nie. Ist es abgelaufen,
  steht "Claude Code kurz öffnen" im Menü.
- Farben: ab 70 % orange, ab 90 % rot.

## Lizenz

[MIT](LICENSE)
