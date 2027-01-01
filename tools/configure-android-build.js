#!/usr/bin/env node
/* يضبط رقم الإصدار (versionCode / versionName) وإعداد التوقيع الدائم
   في buildTypes.release داخل android/app/build.gradle لكي:
   1. يصدر التطبيق كنسخة Release رسمية غير قابلة للتنقيح وموقّعة بمفتاح دائم.
   2. يتحدث التطبيق فوق نفسه على الموبايل دون الحاجة لحذفه.
   3. يحمل كل APK رقم إصدار فريد وتصاعدي واسم ملف واضح. */
const fs = require('fs');
const path = require('path');

const gradlePath = path.join(__dirname, '..', 'android', 'app', 'build.gradle');
if (!fs.existsSync(gradlePath)) {
  console.error('android/app/build.gradle not found');
  process.exit(1);
}

const pkg = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'package.json'), 'utf8'));
const baseVersion = String(pkg.version || '0.3.0').replace(/\.0$/, '');
const runNum = parseInt(process.env.GITHUB_RUN_NUMBER || process.env.BUILD_NUMBER || '1', 10) || 1;
const versionCode = 100 + runNum;
const versionName = `${baseVersion}.${runNum}`;

let gradle = fs.readFileSync(gradlePath, 'utf8');

gradle = gradle.replace(/versionCode\s+\d+/, `versionCode ${versionCode}`);
gradle = gradle.replace(/versionName\s+"[^"]+"/, `versionName "${versionName}"`);

const hasKeystore = Boolean(process.env.ANDROID_KEYSTORE_PATH && process.env.ANDROID_KEYSTORE_PASSWORD);
let buildMode = 'debug';
if (hasKeystore && !gradle.includes('signingConfigs')) {
  const signingBlock = `
    signingConfigs {
        captain {
            storeFile file(System.getenv("ANDROID_KEYSTORE_PATH"))
            storePassword System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias System.getenv("ANDROID_KEY_ALIAS") ?: "captain"
            keyPassword System.getenv("ANDROID_KEY_PASSWORD") ?: System.getenv("ANDROID_KEYSTORE_PASSWORD")
        }
    }
`;
  gradle = gradle.replace(/buildTypes\s*\{/, `${signingBlock}\n    buildTypes {`);
  gradle = gradle.replace(
    /release\s*\{/,
    'release {\n            signingConfig signingConfigs.captain'
  );
  buildMode = 'release';
  console.log(`Configured permanent RELEASE signing key for v${versionName} (code ${versionCode})`);
} else if (hasKeystore) {
  buildMode = 'release';
  console.log(`Signing config already present for v${versionName} (code ${versionCode})`);
} else {
  console.log(`Configured debug version v${versionName} (code ${versionCode}) (no permanent keystore env set)`);
}

fs.writeFileSync(gradlePath, gradle, 'utf8');

if (process.env.GITHUB_OUTPUT) {
  fs.appendFileSync(
    process.env.GITHUB_OUTPUT,
    `version_name=${versionName}\nversion_code=${versionCode}\nbuild_mode=${buildMode}\napk_name=Captain-v${versionName}.apk\n`
  );
}
