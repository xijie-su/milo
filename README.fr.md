<p align="center"><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <b>Français</b> · <a href="README.de.md">Deutsch</a> · <a href="README.ru.md">Русский</a></p>

<h1 align="center">Milo</h1>

<p align="center"><b>Un assistant libre qui voit votre écran et fait le travail à votre place, sur téléphone Android, Mac et PC Windows.</b></p>

<p align="center"><img src="docs/img/secretaries.webp" width="640" alt=""></p>

Dites-le ou écrivez-le. Milo regarde l'écran, touche, tape et passe d'une application à l'autre jusqu'au bout. Vous pouvez le suivre et l'arrêter à tout moment. L'un de ses huit secrétaires en 3D vous parle pendant qu'il travaille.

<p align="center"><img src="docs/img/demo.webp" width="860" alt=""></p>

<p align="center"><img src="docs/img/screens.webp" width="860" alt=""></p>

## Ce qu'il sait faire

- **Agir dans de vraies applications.** Il se fie à ce qui est affiché ; les applications n'ont rien à prévoir.
- **Parler sans les mains.** Dites « Milo », ou le nom de l'assistant choisi, et il écoute. Vous pouvez le renommer. Interrompez-le, changez d'avis, continuez.
- **Apprendre de vous.** Faites une tâche une fois en mode apprentissage : il note les étapes, que vous pouvez lire, corriger et effacer.
- **Passer le travail d'un appareil à l'autre.** Demandez sur le téléphone, laissez faire le Mac, ou l'inverse. Il faut pour l’instant installer un petit relais à soi, voir [mac/README.md](mac/README.md).
- **Utiliser l'IA de votre choix.** ChatGPT, Gemini, Claude, Grok ou un modèle sur votre ordinateur. [Comment la connecter (en anglais)](docs/connect-ai.md)
- **Demande de l’aide quand c’est difficile.** Les longues tâches sont découpées en étapes et, en cas de blocage, un modèle plus puissant est consulté. Milo utilise aussi les outils que vous connectez par MCP.
- **Parler votre langue.** English, 中文, 日本語, 한국어, Español, Français, Deutsch, Русский.

## Où il fonctionne

|  | Ce que vous avez | Il faut |
|---|---|---|
| **Android** | Pilote le téléphone, Milo flottant, voix, mode apprentissage | Android 11 ou plus récent. Ni root ni ADB |
| **Mac** | Pilote le Mac en arrière-plan ou avec vous, voix, mode apprentissage, automatisations, mémoire longue, chansons | macOS 14 ou plus récent, puce Apple |
| **Windows** (préversion) | Pilote le PC sous vos yeux, Milo flottant, voix. Pas encore de mode apprentissage ni d'envoi de tâches | Windows 10 version 2004 ou plus récent, 64 bits |
| **iPhone** | Discussion, voix et envoi de tâches à vos autres appareils. Apple n'autorise pas une application à en piloter d'autres | iOS 18 ou plus récent, à compiler vous-même dans Xcode |

## Installation

- **Android :** téléchargez l'APK dans Releases, ouvrez-le, puis activez Milo dans Accessibilité. Il n'est pas sur Google Play, dont les règles n'acceptent pas ce type d'application.
- **Mac :** à compiler depuis les sources pour l'instant, voir plus bas. Une version notariée est prévue.
- **Windows :** téléchargez `Milo-Setup.exe` dans Releases et ouvrez-le. Aucun droit d'administrateur n'est nécessaire. Il n'est pas signé par Microsoft, Windows vous avertit donc : Informations complémentaires → Exécuter quand même.
- Ensuite, [connectez une IA](docs/connect-ai.md). Milo n'en contient pas.

## Avant de l'utiliser

- Milo demande avant de payer, d'envoyer, de publier ou de supprimer, mais une IA se trompe. Gardez un œil dessus et ne le laissez pas seul avec votre banque.
- L'écran est envoyé à l'IA que vous avez connectée. Fermez ce que vous ne voulez pas envoyer.
- Sur Mac, touchez la souris ou le clavier et il s'arrête. Sur téléphone, appuyez sur Arrêter sur le Milo flottant.

## Vie privée

Ni compte ni publicité. Une fois par jour, Milo dit une seule chose au projet : qu'un appareil de ce type, de cette version et de cette langue s'en est servi. Aucun identifiant, rien sur vous. Vous pouvez le désactiver. [Tous les détails (en anglais)](PRIVACY.md)

## Le compiler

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

Milo et Freefall partagent le dossier `~/.freefall` ; ne les lancez pas ensemble sur le même Mac.

## Documentation

- [Premiers pas](docs/getting-started.md) · [Connecter une IA](docs/connect-ai.md) · [Relier Milo à autre chose](docs/integrate.md) (en anglais)
- [Comment ça marche](docs/how-it-works.md) · [Questions fréquentes](docs/faq.md) · [Contribuer](CONTRIBUTING.md) · [Sécurité](SECURITY.md) · [Changements](CHANGELOG.md) · [Bugs corrigés](docs/fixed-bugs.md)

## Aide et collaboration

C'est le projet de loisir d'un médecin de médecine traditionnelle chinoise qui programme le soir. Bugs, idées, meilleures traductions : ouvrez une issue. Ou écrivez depuis Milo : Réglages › À propos › Écrire au développeur. Ne téléchargez Milo que depuis [les versions publiées ici](https://github.com/xijie-su/milo/releases) : une copie modifiée peut contenir un logiciel malveillant.

## Licence

**Open source et gratuit pour un usage personnel et les entités dont le chiffre d'affaires annuel ne dépasse pas 1 000 000 USD** (secrétaires compris). **Au-delà de 1 000 000 USD de chiffre d'affaires annuel, une licence commerciale est requise** par échange d'e-mails (contact via Réglages › À propos › Écrire au développeur ou GitHub). Voir [LICENSE](LICENSE). Milo est issu de Freefall et d'OpenPhoneUse (MIT) ; merci à eux. [D'où tout cela vient (en anglais)](THIRD_PARTY.md)
