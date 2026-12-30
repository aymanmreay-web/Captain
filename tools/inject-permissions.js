#!/usr/bin/env node
/* يحقن أذونات الموقع في بيان إضافة Geolocation قبل بناء أندرويد،
   لأن سير العمل يولّد مشروع android من الصفر في كل بناء ولا يمكن
   تعديل AndroidManifest.xml الخاص بالتطبيق من المستودع مباشرة.
   بيان المكتبة يدمج تلقائيًا في بيان التطبيق عند البناء. */
const fs = require('fs');
const path = require('path');
const manifest = path.join(__dirname, '..', 'node_modules', '@capacitor',
  'geolocation', 'android', 'src', 'main', 'AndroidManifest.xml');
if (!fs.existsSync(manifest)) {
  console.log('geolocation manifest not found, skipping');
  process.exit(0);
}
let xml = fs.readFileSync(manifest, 'utf8');
const perms = [
  'android.permission.ACCESS_COARSE_LOCATION',
  'android.permission.ACCESS_FINE_LOCATION',
];
for (const p of perms) {
  if (!xml.includes(p)) {
    xml = xml.replace(/<manifest([^>]*)>/,
      `<manifest$1>\n    <uses-permission android:name="${p}" />`);
  }
}
fs.writeFileSync(manifest, xml);
console.log('location permissions injected into geolocation manifest');
