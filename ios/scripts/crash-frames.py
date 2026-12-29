"""멈춤 기록(.ips)에서 멈춘 스레드의 함수 이름만 뽑는다."""
import json, sys

d = json.loads(open(sys.argv[1]).read().split("\n", 1)[1])
print(d.get("exception"), d.get("termination"), d.get("asi"))
for t in d["threads"]:
    if t.get("triggered"):
        for f in t["frames"][:30]:
            print("  ", d["usedImages"][f["imageIndex"]].get("name"), f.get("symbol"), f.get("sourceFile", ""), f.get("sourceLine", ""))
