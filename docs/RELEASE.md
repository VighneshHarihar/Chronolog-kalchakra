# Releasing

1. Bump `version:` in `pubspec.yaml` (for example `1.1.0+2`).
2. Tag the commit and push the tag: `git tag v1.1.0 && git push origin v1.1.0`.
3. Two workflows attach their outputs to the GitHub release for that tag:
   - **Android · test and APK** attaches `Kalachakra-v1.1.0.apk`.
   - **iOS · unsigned IPA** attaches `Kalachakra-unsigned.ipa`. To install it, see [IOS_XTOOL.md](IOS_XTOOL.md).

## Android signing

Without secrets, release APKs are signed with the debug key. That's fine for sideloading, but an APK signed with a
different key cannot update it. To sign with your own key:

```bash
keytool -genkey -v -keystore release.jks -keyalg RSA -keysize 4096 -validity 10000 -alias kalachakra
base64 -w0 release.jks   # paste the output as ANDROID_KEYSTORE_BASE64
```

Add these repository secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
`ANDROID_KEY_PASSWORD`. CI writes `android/key.properties` from them, and `android/app/build.gradle.kts` picks it up.
Keep the keystore safe: losing it means users have to uninstall before they can update.

For local release builds, create `android/key.properties` (it is git-ignored):

```
storeFile=/absolute/path/release.jks
storePassword=…
keyAlias=kalachakra
keyPassword=…
```
