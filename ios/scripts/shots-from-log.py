"""실행 로그에서 화면 갈무리를 꺼낸다. 사용법: shots-from-log.py 로그 폴더"""
import base64, collections, pathlib, re, sys

parts = collections.defaultdict(list)
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if m := re.search(r"SHOT ([\w-]+) ([A-Za-z0-9+/=]+)\s*$", line):
        parts[m[1]].append(m[2])
out = pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
for name, p in parts.items():
    (out / f"{name}.jpg").write_bytes(base64.b64decode("".join(p)))
print(" ".join(sorted(parts)))
