"""Runs in CI after `flutter create`: adds permissions, allows http to the
router, sets the app name and copies the NetPilot launcher icons."""
import os
import re
import shutil

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
manifest = os.path.join(root, "android/app/src/main/AndroidManifest.xml")

with open(manifest, encoding="utf-8") as f:
    xml = f.read()

perms = [
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.ACCESS_WIFI_STATE",
]
block = "".join(
    f'    <uses-permission android:name="{p}"/>\n' for p in perms if p not in xml
)
xml = xml.replace("<application", block + "    <application", 1)

if "usesCleartextTraffic" not in xml:
    xml = xml.replace("<application", '<application\n        android:usesCleartextTraffic="true"', 1)

xml = re.sub(r'android:label="[^"]*"', 'android:label="NetPilot"', xml, count=1)

with open(manifest, "w", encoding="utf-8") as f:
    f.write(xml)

res = os.path.join(root, "android/app/src/main/res")
brand = os.path.join(root, "branding")
for d in os.listdir(brand):
    src = os.path.join(brand, d, "ic_launcher.png")
    dst_dir = os.path.join(res, d)
    if os.path.isfile(src) and os.path.isdir(dst_dir):
        shutil.copy(src, os.path.join(dst_dir, "ic_launcher.png"))

print("Android project patched:")
print(xml)
