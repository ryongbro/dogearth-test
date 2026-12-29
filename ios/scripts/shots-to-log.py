"""화면 갈무리를 줄여 로그에 글자로 남긴다. macOS의 sips를 쓴다."""
import base64, json, pathlib, subprocess, sys

folder = pathlib.Path(sys.argv[1])
manifest = folder / "manifest.json"
for test in json.loads(manifest.read_text()) if manifest.exists() else []:
    for a in test["attachments"]:
        name = a["suggestedHumanReadableName"].split("_")[0]
        out = folder / f"{name}.jpg"
        if not name[:1].isdigit() or subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "70", "--resampleWidth", "900", str(folder / a["exportedFileName"]), "--out", str(out)], capture_output=True).returncode:
            continue
        text = base64.b64encode(out.read_bytes()).decode()
        for i in range(0, len(text), 4000):
            print("SHOT", name, text[i:i + 4000])
