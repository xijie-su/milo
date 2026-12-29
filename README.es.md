<p align="center"><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <b>Español</b> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.ru.md">Русский</a></p>

<h1 align="center">Milo</h1>

<p align="center"><b>Un asistente de código abierto que ve tu pantalla y hace el trabajo por ti, en móviles Android, Mac y PC con Windows.</b></p>

<p align="center"><img src="docs/img/secretaries.webp" width="640" alt=""></p>

Dilo o escríbelo. Milo mira la pantalla, toca, escribe y cambia de aplicación hasta terminar. Puedes verlo trabajar y pararlo cuando quieras. Uno de sus ocho secretarios en 3D te habla mientras trabaja.

<p align="center"><img src="docs/img/demo.webp" width="860" alt=""></p>

<p align="center"><img src="docs/img/screens.webp" width="860" alt=""></p>

## Qué sabe hacer

- **Trabaja en aplicaciones reales.** Se guía por lo que hay en pantalla, así que las aplicaciones no necesitan nada especial.
- **Habla contigo sin manos.** Di «Milo», o el nombre del asistente que elegiste, y te escucha. Puedes ponerle otro nombre. Puedes interrumpirlo, cambiar de idea y seguir.
- **Aprende de ti.** Haz una tarea una vez en modo aprendizaje y anota los pasos; puedes leerlos, corregirlos y borrarlos.
- **Pasa tareas entre dispositivos.** Pídelo en el móvil y que lo haga el Mac, o al revés. Por ahora necesita un pequeño relé propio, ver [mac/README.md](mac/README.md).
- **Usa la IA que prefieras.** ChatGPT, Gemini, Claude, Grok o un modelo en tu propio ordenador. [Cómo conectarla (en inglés)](docs/connect-ai.md)
- **Pide ayuda cuando es difícil.** Divide los trabajos largos en pasos y, si se atasca, pregunta a un modelo más potente. También usa las herramientas que conectes por MCP.
- **Habla tu idioma.** English, 中文, 日本語, 한국어, Español, Français, Deutsch, Русский.

## Dónde funciona

|  | Qué ofrece | Requisitos |
|---|---|---|
| **Android** | Maneja el móvil, Milo flotante, voz, modo aprendizaje | Android 11 o posterior. Sin root ni ADB |
| **Mac** | Maneja el Mac en segundo plano o contigo, voz, modo aprendizaje, automatizaciones, memoria larga, canciones | macOS 14 o posterior, chip de Apple |
| **Windows** (versión preliminar) | Maneja el PC a la vista, Milo flotante, voz. Aún sin modo aprendizaje ni envío de tareas | Windows 10 versión 2004 o posterior, 64 bits |
| **iPhone** | Chat, voz y envío de tareas a tus otros dispositivos. Apple no permite que una aplicación maneje otras | iOS 18 o posterior, compílalo tú en Xcode |

## Instalación

- **Android:** descarga el APK desde Releases, ábrelo y activa Milo en Accesibilidad. No está en Google Play, cuyas normas no permiten este tipo de aplicación.
- **Mac:** por ahora hay que compilarlo desde el código, ver más abajo. Habrá una descarga certificada por Apple.
- **Windows:** descarga `Milo-Setup.exe` desde Releases y ábrelo. No necesita permisos de administrador. No lleva firma de Microsoft, así que Windows avisa: Más información → Ejecutar de todas formas.
- Después [conecta una IA](docs/connect-ai.md). Milo no trae ninguna.

## Antes de usarlo

- Milo pregunta antes de pagar, enviar, publicar o borrar, pero la IA se equivoca. Vigílalo y no lo dejes solo con tu banco.
- La pantalla se envía a la IA que hayas conectado. Cierra lo que no quieras enviar.
- En el Mac, toca el ratón o el teclado y se detiene. En el móvil, pulsa Detener en el Milo flotante.

## Privacidad

Sin cuentas ni anuncios. Una vez al día Milo le dice al proyecto una sola cosa: que lo ha usado un dispositivo de este tipo, versión e idioma. Sin identificador y sin nada sobre ti. Puedes desactivarlo. [Todos los detalles (en inglés)](PRIVACY.md)

## Compilarlo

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

Milo y Freefall comparten la carpeta `~/.freefall`; no los abras a la vez en el mismo Mac.

## Documentación

- [Primeros pasos](docs/getting-started.md) · [Conectar una IA](docs/connect-ai.md) · [Conectar Milo con otras cosas](docs/integrate.md) (en inglés)
- [Cómo funciona](docs/how-it-works.md) · [Preguntas frecuentes](docs/faq.md) · [Colaborar](CONTRIBUTING.md) · [Seguridad](SECURITY.md) · [Cambios](CHANGELOG.md) · [Errores corregidos](docs/fixed-bugs.md)

## Ayuda y colaboración

Es un proyecto de afición de un médico de medicina tradicional china que programa en su tiempo libre. Errores, ideas y mejores traducciones: abre un issue. O escribe desde Milo: Ajustes › Acerca de › Escribir al desarrollador. Descarga Milo solo desde [las versiones publicadas aquí](https://github.com/xijie-su/milo/releases): una copia modificada puede llevar software malicioso.

## Licencia

**Código abierto y gratuito para uso personal y entidades con ingresos anuales de hasta 1.000.000 USD** (secretarios incluidos). **Las empresas con ingresos anuales superiores a 1.000.000 USD requieren una licencia comercial** negociada por correo electrónico (solicítala en Ajustes › Acerca de › Escribir al desarrollador o en GitHub). Ver [LICENSE](LICENSE). Milo nació de Freefall y OpenPhoneUse (MIT); gracias a ambos. [De dónde viene todo (en inglés)](THIRD_PARTY.md)
