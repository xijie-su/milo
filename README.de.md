<p align="center"><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <b>Deutsch</b> · <a href="README.ru.md">Русский</a></p>

<h1 align="center">Milo</h1>

<p align="center"><b>Ein quelloffener Assistent, der deinen Bildschirm sieht und die Arbeit für dich erledigt, auf Android-Handys, Macs und Windows-PCs.</b></p>

<p align="center"><img src="docs/img/secretaries.webp" width="640" alt=""></p>

Sag oder tippe, was du willst. Milo schaut auf den Bildschirm, tippt, schreibt und wechselt zwischen Apps, bis es fertig ist. Du kannst zusehen und jederzeit stoppen. Eine von acht 3D-Assistenzfiguren spricht dabei mit dir.

<p align="center"><img src="docs/img/demo.webp" width="860" alt=""></p>

<p align="center"><img src="docs/img/screens.webp" width="860" alt=""></p>

## Was Milo kann

- **In echten Apps arbeiten.** Milo richtet sich nach dem, was auf dem Bildschirm steht; die Apps brauchen keine Anpassung.
- **Freihändig reden.** Sag „Milo“ oder den Namen der Person, die du gewählt hast, dann hört es zu. Den Namen kannst du ändern. Du kannst unterbrechen, es dir anders überlegen und weiterreden.
- **Von dir lernen.** Mach etwas im Lernmodus einmal vor, und Milo schreibt die Schritte auf. Du kannst sie lesen, ändern und löschen.
- **Aufgaben zwischen Geräten weitergeben.** Am Handy sagen, am Mac erledigen lassen, oder umgekehrt. Dafür brauchst du im Moment ein kleines eigenes Relais, siehe [mac/README.md](mac/README.md).
- **Die KI deiner Wahl nutzen.** ChatGPT, Gemini, Claude, Grok oder ein Modell auf deinem eigenen Rechner. [So verbindest du sie (Englisch)](docs/connect-ai.md)
- **Holt sich Hilfe, wenn es schwierig wird.** Lange Aufgaben werden in Schritte geteilt, und wenn Milo nicht weiterkommt, fragt es ein stärkeres Modell. Auch Werkzeuge, die du über MCP verbindest, nutzt es.
- **Deine Sprache sprechen.** English, 中文, 日本語, 한국어, Español, Français, Deutsch, Русский.

## Wo es läuft

|  | Was du bekommst | Voraussetzung |
|---|---|---|
| **Android** | Bedient das Handy, schwebender Milo, Sprache, Lernmodus | Android 11 oder neuer. Kein Root, kein ADB |
| **Mac** | Bedient den Mac im Hintergrund oder mit dir zusammen, Sprache, Lernmodus, automatische Aufgaben, Langzeitgedächtnis, Lieder | macOS 14 oder neuer, Apple-Chip |
| **Windows** (Vorschau) | Bedient den PC vor deinen Augen, schwebender Milo, Sprache. Noch kein Lernmodus und kein Weitergeben von Aufgaben | Windows 10 Version 2004 oder neuer, 64 Bit |
| **iPhone** | Chat, Sprache und Weitergeben an deine anderen Geräte. Apple erlaubt Apps nicht, andere Apps zu bedienen | iOS 18 oder neuer, selbst in Xcode bauen |

## Installieren

- **Android:** APK unter Releases laden, öffnen und Milo unter Bedienungshilfen einschalten. Bei Google Play gibt es Milo nicht, die Regeln dort lassen solche Apps nicht zu.
- **Mac:** im Moment selbst aus dem Quellcode bauen, siehe unten. Ein notarisierter Download ist geplant.
- **Windows:** `Milo-Setup.exe` unter Releases laden und öffnen. Administratorrechte sind nicht nötig. Die Datei ist nicht von Microsoft signiert, deshalb warnt Windows: Weitere Informationen → Trotzdem ausführen.
- Danach [eine KI verbinden](docs/connect-ai.md). Milo bringt keine mit.

## Bevor du loslegst

- Milo fragt, bevor es bezahlt, sendet, veröffentlicht oder löscht, aber KI macht Fehler. Schau hin und lass es nicht mit deiner Bank allein.
- Der Bildschirm geht an die KI, die du verbunden hast. Schließ, was du nicht senden willst.
- Am Mac: Maus oder Tastatur berühren, und es hält an. Am Handy: auf dem schwebenden Milo auf Stopp tippen.

## Datenschutz

Kein Konto, keine Werbung. Einmal am Tag sagt Milo dem Projekt nur eines: dass ein Gerät dieser Art, Version und Sprache es benutzt hat. Keine Kennung, nichts über dich. Du kannst es abschalten. [Alle Einzelheiten (Englisch)](PRIVACY.md)

## Selbst bauen

```sh
# Android: JDK 17+ and the Android SDK
cd android && ./gradlew :app:assembleDebug

# Mac: Xcode or its command line tools, Python 3.11+
cd mac && make dmg

# Windows, on a Mac or Linux: Rust, mingw-w64, uv, Python 3.13
python3 windows/pack.py out

# iPhone
open ios/Milo.xcodeproj
```

Milo und Freefall teilen sich den Ordner `~/.freefall`; starte nicht beide gleichzeitig auf einem Mac.

## Dokumentation

- [Erste Schritte](docs/getting-started.md) · [Eine KI verbinden](docs/connect-ai.md) · [Milo mit anderem verbinden](docs/integrate.md) (auf Englisch)
- [So funktioniert es](docs/how-it-works.md) · [Häufige Fragen](docs/faq.md) · [Mitmachen](CONTRIBUTING.md) · [Sicherheit](SECURITY.md) · [Änderungen](CHANGELOG.md) · [Behobene Fehler](docs/fixed-bugs.md)

## Hilfe und Zusammenarbeit

Das ist das Hobbyprojekt eines Arztes für traditionelle chinesische Medizin, der abends programmiert. Fehler, Ideen, bessere Übersetzungen: bitte ein Issue öffnen. Oder schreib direkt aus Milo: Einstellungen › Über › An den Entwickler schreiben. Lade Milo nur von [den Releases hier](https://github.com/xijie-su/milo/releases); veränderte Kopien können Schadsoftware enthalten.

## Lizenz

**Kostenlos und quelloffen für Privatpersonen sowie Organisationen bis 1.000.000 USD Jahresumsatz** (Figuren eingeschlossen). **Unternehmen über 1.000.000 USD Jahresumsatz benötigen eine kommerzielle Lizenz** nach E-Mail-Absprache (Kontakt über Einstellungen › Über › An den Entwickler schreiben oder GitHub). Siehe [LICENSE](LICENSE). Milo ist aus Freefall und OpenPhoneUse (MIT) entstanden; danke an beide. [Woher alles kommt (Englisch)](THIRD_PARTY.md)
