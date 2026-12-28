# Milo for Android

Built on [OpenPhoneUse](https://github.com/joungminsung/OpenPhoneUse) (MIT). The package folder still says `com.phoneuse`.

```sh
./gradlew :app:assembleDebug          # app/build/outputs/apk/debug
./gradlew :app:testDebugUnitTest      # all tests, no phone needed
```

Building a fork? Use an id of your own: `-Pmilo.id=com.example.assistant`. A release build is signed when
`keystore.properties` or the `RELEASE_*` environment variables are there, and stays unsigned otherwise.

Translations are in `app/src/main/resources/i18n/<language>.tsv`: the left column is the text in the code, the right one is
yours to improve. `python3 tools/i18n.py check` finds missing ones.

An app can have notes for Milo in `app/src/main/assets/guides/<package name>.txt`. Say what the buttons mean and look like,
never where they are in pixels.
