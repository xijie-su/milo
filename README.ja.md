<p align="center"><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <b>日本語</b> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.ru.md">Русский</a></p>

<h1 align="center">Milo</h1>

<p align="center"><b>画面を見て、代わりに操作してくれるオープンソースのアシスタント。Android、Mac、Windows で使えます。</b></p>

<p align="center"><img src="docs/img/secretaries.webp" width="640" alt=""></p>

話すか、入力するだけ。Milo は画面を見ながらタップし、文字を打ち、アプリを行き来して、終わるまで進めます。様子はいつでも見られ、いつでも止められます。8 人の 3D 秘書から 1 人を選ぶと、作業しながら話してくれます。

<p align="center"><img src="docs/img/demo.webp" width="860" alt=""></p>

<p align="center"><img src="docs/img/screens.webp" width="860" alt=""></p>

## できること

- **実際のアプリで作業。** 画面に見えているものを頼りに動くので、アプリ側の対応はいりません。
- **手を使わずに会話。** 「ミロ」、または選んだ秘書の名前で呼べば聞き始めます。名前は自由に変えられます。途中で割り込んでも、気が変わっても大丈夫です。
- **あなたから学ぶ。** 学習モードで一度やって見せると、手順を書き残します。読む、直す、消すのも自由です。
- **デバイス間で仕事を渡す。** スマホで頼んで Mac にやらせる、その逆もできます。今のところ自分で小さな中継を用意する必要があります（[mac/README.md](mac/README.md)）。
- **好きな AI を使う。** ChatGPT、Gemini、Claude、Grok、または自分のパソコンで動くモデル。[つなぎ方（英語）](docs/connect-ai.md)
- **難しいことは相談する。** 長い作業は手順に分け、行き詰まったらより賢いモデルに聞きます。MCP でつないだツールも使います。
- **8 言語に対応。** English、中文、日本語、한국어、Español、Français、Deutsch、Русский。

## 動く環境

|  | できること | 必要なもの |
|---|---|---|
| **Android** | スマホの操作、フローティング Milo、音声、学習モード | Android 11 以降。root も ADB も不要 |
| **Mac** | バックグラウンドまたは一緒に Mac を操作、音声、学習モード、自動タスク、長期記憶、歌 | macOS 14 以降、Apple シリコン |
| **Windows**（プレビュー） | 見ている前で PC を操作、フローティング Milo、音声。学習モードとデバイス間の依頼はまだありません | Windows 10 バージョン 2004 以降、64 ビット |
| **iPhone** | チャット、音声、他のデバイスへの依頼。Apple はアプリが他のアプリを操作することを認めていません | iOS 18 以降、Xcode で自分でビルド |

## インストール

- **Android：** Releases から APK をダウンロードして開き、「ユーザー補助」で Milo をオンにします。Google Play の規約ではこの種のアプリが認められないため、そこにはありません。
- **Mac：** 今はソースからのビルドが必要です（下を参照）。公証済みの配布版は準備中です。
- **Windows：** Releases から `Milo-Setup.exe` をダウンロードして開きます。管理者権限は不要です。Microsoft の署名がないため警告が出ます。「詳細情報」→「実行」を選んでください。
- そのあと [AI をつなぎます](docs/connect-ai.md)。Milo に AI は付属していません。

## 使う前に

- 支払い、送信、投稿、削除の前には確認しますが、AI は間違えます。見守ってください。銀行のアプリを任せきりにしないでください。
- 画面はつないだ AI に送られます。送りたくないものは閉じておいてください。
- Mac ではマウスかキーボードに触れると止まります。スマホではフローティング Milo の停止を押してください。

## プライバシー

アカウントも広告もありません。Milo が 1 日 1 回プロジェクトに伝えるのは、この種類・バージョン・言語のデバイスで使われた、ということだけです。ID もあなたに関する情報も含みません。オフにできます。[詳しく（英語）](PRIVACY.md)

## ビルド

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

Milo と Freefall は `~/.freefall` フォルダを共用します。1 台の Mac で同時に起動しないでください。

## ドキュメント

- [はじめに](docs/getting-started.md) · [AI をつなぐ](docs/connect-ai.md) · [ほかのものとつなぐ](docs/integrate.md) (英語)
- [しくみ](docs/how-it-works.md) · [よくある質問](docs/faq.md) · [参加する](CONTRIBUTING.md) · [セキュリティ](SECURITY.md) · [変更点](CHANGELOG.md) · [修正した不具合](docs/fixed-bugs.md)

## 協力・ご相談

中医学の医師が余暇に作っている趣味のプロジェクトです。不具合、アイデア、翻訳の改善は issue へどうぞ。ミロの「設定 › 情報 › 開発者にメッセージを送る」からも直接送れます。ダウンロードは必ず[このリリースページ](https://github.com/xijie-su/milo/releases)から。改変されたコピーにはマルウェアが入っているおそれがあります。

## ライセンス

**個人および年商 100 万米ドル以下の団体は完全無料のオープンソース**（秘書たちも含みます）。**年商 100 万米ドルを超える法人は商用ライセンスが必要**です（アプリ内「設定 › 情報 › 開発者にメッセージを送る」または GitHub からメール相談先をご連絡ください）。詳しくは [LICENSE](LICENSE) を参照。Milo は MIT ライセンスの Freefall と OpenPhoneUse から生まれました。両プロジェクトに感謝します。[出どころ一覧（英語）](THIRD_PARTY.md)
