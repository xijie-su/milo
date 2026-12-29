<p align="center"><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a> · <b>한국어</b> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.ru.md">Русский</a></p>

<h1 align="center">Milo</h1>

<p align="center"><b>화면을 보고 대신 일해 주는 오픈소스 비서. Android 폰, Mac, Windows PC에서 쓸 수 있어요.</b></p>

<p align="center"><img src="docs/img/secretaries.webp" width="640" alt=""></p>

말하거나 입력하면 됩니다. Milo가 화면을 보며 누르고, 입력하고, 앱을 오가며 끝날 때까지 처리합니다. 언제든 지켜보고 언제든 멈출 수 있어요. 3D 비서 여덟 명 중 한 명이 일하면서 말을 건넵니다.

<p align="center"><img src="docs/img/demo.webp" width="860" alt=""></p>

<p align="center"><img src="docs/img/screens.webp" width="860" alt=""></p>

## 할 수 있는 일

- **실제 앱에서 일합니다.** 화면에 보이는 대로 움직이므로 앱이 따로 지원할 필요가 없어요.
- **손 없이 대화합니다.** “밀로”나 고른 비서의 이름을 부르면 듣기 시작합니다. 이름은 바꿀 수 있습니다. 끼어들거나 마음을 바꿔도 됩니다.
- **당신에게 배웁니다.** 학습 모드에서 한 번 해 보이면 순서를 적어 둡니다. 읽고, 고치고, 지울 수 있어요.
- **기기끼리 일을 넘깁니다.** 폰에서 부탁하고 Mac에 맡기거나, 그 반대도 됩니다. 지금은 작은 중계 서비스를 직접 준비해야 합니다([mac/README.md](mac/README.md)).
- **원하는 AI를 씁니다.** ChatGPT, Gemini, Claude, Grok 또는 내 컴퓨터에서 도는 모델. [연결 방법(영어)](docs/connect-ai.md)
- **어려운 일은 물어봐요.** 긴 작업은 단계로 나누고, 막히면 더 똑똑한 모델에게 물어봐요. MCP로 연결한 도구도 씁니다.
- **여덟 언어를 지원합니다.** English, 中文, 日本語, 한국어, Español, Français, Deutsch, Русский.

## 쓸 수 있는 곳

|  | 기능 | 필요한 것 |
|---|---|---|
| **Android** | 폰 조작, 떠 있는 Milo, 음성, 학습 모드 | Android 11 이상. 루팅도 ADB도 필요 없음 |
| **Mac** | 백그라운드에서 또는 함께 Mac 조작, 음성, 학습 모드, 자동 작업, 장기 기억, 노래 | macOS 14 이상, Apple 실리콘 |
| **Windows** (미리보기) | 보는 앞에서 PC 조작, 떠 있는 Milo, 음성. 학습 모드와 기기 간 일 넘기기는 아직 없음 | Windows 10 버전 2004 이상, 64비트 |
| **iPhone** | 채팅, 음성, 다른 기기에 일 넘기기. Apple은 앱이 다른 앱을 조작하는 것을 허용하지 않습니다 | iOS 18 이상, Xcode로 직접 빌드 |

## 설치

- **Android:** Releases에서 APK를 받아 열고, 접근성에서 Milo를 켜세요. Google Play 규정이 이런 앱을 허용하지 않아 그곳에는 없습니다.
- **Mac:** 지금은 소스에서 직접 빌드해야 합니다(아래 참고). 공증된 설치 파일은 준비 중입니다.
- **Windows:** Releases에서 `Milo-Setup.exe`를 받아 여세요. 관리자 권한은 필요 없습니다. Microsoft 서명이 없어 경고가 뜨면 “추가 정보” → “실행”을 누르세요.
- 그다음 [AI를 연결](docs/connect-ai.md)하세요. Milo에는 AI가 들어 있지 않습니다.

## 쓰기 전에

- 결제, 전송, 게시, 삭제 전에는 먼저 묻지만 AI는 실수합니다. 지켜봐 주시고, 은행 앱을 혼자 맡기지 마세요.
- 화면은 연결한 AI로 전송됩니다. 보내고 싶지 않은 것은 닫아 두세요.
- Mac에서는 마우스나 키보드를 건드리면 멈춥니다. 폰에서는 떠 있는 Milo의 중지를 누르세요.

## 개인정보

계정도 광고도 없습니다. Milo는 하루에 한 번, 이런 종류·버전·언어의 기기에서 쓰였다는 것만 프로젝트에 알립니다. 식별자도, 당신에 관한 내용도 없습니다. 끌 수 있어요. [자세히(영어)](PRIVACY.md)

## 직접 빌드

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

Milo와 Freefall은 `~/.freefall` 폴더를 함께 씁니다. 한 Mac에서 동시에 켜지 마세요.

## 문서

- [시작하기](docs/getting-started.md) · [AI 연결하기](docs/connect-ai.md) · [다른 것과 연결하기](docs/integrate.md) (영어)
- [작동 방식](docs/how-it-works.md) · [자주 묻는 질문](docs/faq.md) · [참여하기](CONTRIBUTING.md) · [보안](SECURITY.md) · [변경 사항](CHANGELOG.md) · [고친 버그](docs/fixed-bugs.md)

## 도움과 협업

한 중의사가 여가 시간에 만드는 취미 프로젝트입니다. 버그, 아이디어, 번역 개선은 이슈로 남겨 주세요. 밀로의 설정 › 정보 › 개발자에게 의견 보내기로 바로 보낼 수도 있습니다. 다운로드는 반드시 [이 릴리스 페이지](https://github.com/xijie-su/milo/releases)에서 하세요. 변조된 사본에는 악성 코드가 들어 있을 수 있습니다.

## 라이선스

**개인 및 연매출 100만 달러 이하 단체는 완전 무료 오픈소스**입니다(비서들 포함). **연매출 100만 달러를 초과하는 기업은 상용 라이선스가 필요**하며, 앱 내 설정 › 정보 › 개발자에게 의견 보내기 또는 GitHub를 통해 이메일 협의처를 안내받으실 수 있습니다. 자세한 내용은 [LICENSE](LICENSE)를 참고하세요. Milo는 MIT 라이선스의 Freefall과 OpenPhoneUse에서 자라났습니다. 두 프로젝트에 감사드립니다. [출처 모음(영어)](THIRD_PARTY.md)
