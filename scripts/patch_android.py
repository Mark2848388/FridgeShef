import os

# 1) AndroidManifest: разрешения и название
m = 'android/app/src/main/AndroidManifest.xml'
s = open(m, encoding='utf-8').read()
perms = (
    '<uses-permission android:name="android.permission.INTERNET"/>\n'
    '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n'
    '    <uses-permission android:name="android.permission.CAMERA"/>\n'
    '    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n'
    '    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS"/>\n'
    '    <uses-feature android:name="android.hardware.camera" android:required="false"/>\n'
    '    <uses-feature android:name="android.hardware.microphone" android:required="false"/>\n'
    '    <application'
)
s = s.replace('<application', perms, 1)
import re
s = re.sub(r'android:label="[^"]*"', 'android:label="FridgeChef"', s, count=1)

# https-ссылки для url_launcher (кнопки «Видео» и «Ещё фото»)
https_intent = (
    '<intent>\n'
    '            <action android:name="android.intent.action.VIEW"/>\n'
    '            <data android:scheme="https"/>\n'
    '        </intent>'
)
if '<queries>' in s:
    s = s.replace('<queries>', '<queries>\n        ' + https_intent, 1)
else:
    s = s.replace('</manifest>', '    <queries>\n        ' + https_intent + '\n    </queries>\n</manifest>', 1)
open(m, 'w', encoding='utf-8').write(s)

# 2) core library desugaring (нужен flutter_local_notifications)
kts = 'android/app/build.gradle.kts'
groovy = 'android/app/build.gradle'
if os.path.exists(kts):
    g = open(kts, encoding='utf-8').read()
    g = g.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
    g = g.replace('minSdk = flutter.minSdkVersion', 'minSdk = 23', 1)
    g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    open(kts, 'w', encoding='utf-8').write(g)
else:
    g = open(groovy, encoding='utf-8').read()
    g = g.replace('compileOptions {', 'compileOptions {\n        coreLibraryDesugaringEnabled true', 1)
    g = g.replace('minSdkVersion flutter.minSdkVersion', 'minSdkVersion 23', 1)
    g += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'
    open(groovy, 'w', encoding='utf-8').write(g)
print('android patched')
