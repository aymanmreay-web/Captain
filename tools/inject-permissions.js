#!/usr/bin/env node
/* يحقن أذونات الموقع والخدمة الأمامية ورابط عودة Google OAuth
   في بيانات أندرويد بعد كل توليد لمشروع android في سير العمل. */
const fs = require('fs');
const path = require('path');

function addPermissions(manifestPath, perms) {
  if (!fs.existsSync(manifestPath)) return false;
  let xml = fs.readFileSync(manifestPath, 'utf8');
  let changed = false;
  for (const p of perms) {
    if (!xml.includes(p)) {
      xml = xml.replace(/<manifest([^>]*)>/,
        `<manifest$1>\n    <uses-permission android:name="${p}" />`);
      changed = true;
    }
  }
  if (changed) fs.writeFileSync(manifestPath, xml, 'utf8');
  return changed;
}

const geoManifest = path.join(__dirname, '..', 'node_modules', '@capacitor',
  'geolocation', 'android', 'src', 'main', 'AndroidManifest.xml');
const perms = [
  'android.permission.ACCESS_COARSE_LOCATION',
  'android.permission.ACCESS_FINE_LOCATION',
  'android.permission.ACCESS_BACKGROUND_LOCATION',
  'android.permission.FOREGROUND_SERVICE',
  'android.permission.FOREGROUND_SERVICE_LOCATION',
  'android.permission.WAKE_LOCK',
];
if (addPermissions(geoManifest, perms)) {
  console.log('location/foreground permissions injected into geolocation manifest');
}

const appManifest = path.join(__dirname, '..', 'android', 'app', 'src', 'main', 'AndroidManifest.xml');
if (fs.existsSync(appManifest)) {
  addPermissions(appManifest, perms);
  let xml = fs.readFileSync(appManifest, 'utf8');
  const scheme = 'com.aymanmreay.captain';
  if (!xml.includes(`android:scheme="${scheme}"`)) {
    const intentFilter = `
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="${scheme}" android:host="auth-callback" />
            </intent-filter>
        </activity>`;
    xml = xml.replace('</activity>', intentFilter);
    fs.writeFileSync(appManifest, xml, 'utf8');
    console.log('Google OAuth deep link intent-filter injected into AndroidManifest.xml');
  }
} else {
  console.log('android app manifest not found yet, skipping app manifest patch');
}
