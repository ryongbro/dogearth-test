"""화면 갈무리를 줄여 로그에 글자로 남긴다. macOS에서는 sips, 리눅스에서는 ImageMagick을 쓴다."""
import base64, json, pathlib, shutil, subprocess, sys

def shrink(src, dst):
    if shutil.which("sips"):
        return ["sips", "-s", "format", "jpeg", "-s", "formatOptions", "70", "--resampleWidth", "900", src, "--out", dst]
    return ["convert", src, "-resize", "900x", "-quality", "75", dst]


folder = pathlib.Path(sys.argv[1])
manifest = folder / "manifest.json"
for test in json.loads(manifest.read_text()) if manifest.exists() else []:
    for a in test["attachments"]:
        name = a["suggestedHumanReadableName"].split("_")[0]
        if name in ("audit", "speed"):
            for line in sorted(set((folder / a["exportedFileName"]).read_text().splitlines())):
                print(name.upper(), line)
            continue
        out = folder / f"{name}.jpg"
        if not name[:1].isdigit() or subprocess.run(shrink(str(folder / a["exportedFileName"]), str(out)), capture_output=True).returncode:
            continue
        text = base64.b64encode(out.read_bytes()).decode()
        for i in range(0, len(text), 4000):
            print("SHOT", name, text[i:i + 4000])
