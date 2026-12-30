#!/usr/bin/env python3
"""www/index.html تطبيق حقيقي مكتوب مباشرة، لا يولد من التخيلية ولا بيانات تجريبية.
يقسمه هذا السكربت أجزاء نصية لرفع GitHub، وسير العمل يعيد تجميعها."""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
data = (root / "www/index.html").read_bytes()
parts = root / "www/parts"; parts.mkdir(exist_ok=True)
for old in parts.glob("index.html.part*"): old.unlink()
for i in range(0, len(data), 60000):
    (parts / f"index.html.part{i//60000:02d}").write_bytes(data[i:i+60000])
print("parts:", len(list(parts.glob("index.html.part*"))))
