"""화면 시험이 도는 동안 앱의 메인 스레드가 무엇을 하느라 바쁜지 적는다. 사용법: sample-ui.py 초"""
import re, subprocess, sys, time

end = time.time() + float(sys.argv[1])
while time.time() < end:
    pid = subprocess.run(["pgrep", "-x", "DogEarth"], capture_output=True, text=True).stdout.split()
    if not pid:
        time.sleep(0.5)
        continue
    clock = time.strftime("%H:%M:%S")
    text = subprocess.run(["sample", pid[-1], "2", "5", "-mayDie", "-file", "/dev/stdout"], capture_output=True, text=True).stdout
    lines, inside = [], False
    for line in text.splitlines():
        if "com.apple.main-thread" in line:
            inside = True
        elif inside and (re.match(r"\s+\d+ Thread_", line) or not line.strip()):
            break
        if inside and (m := re.match(r"([\s+!:|]*)(\d+) (.*?)  \(in (.*?)\)", line)):
            lines.append((len(m[1]), int(m[2]), m[3], m[4]))
    if not lines:
        continue
    total = lines[0][1]
    idle = sum(n for _, n, name, _ in lines if name.startswith("mach_msg2_trap"))
    print(f"PROFILE == {clock} 바쁨 {100 - 100 * idle // total}%", flush=True)
    if idle > total * 0.75:
        continue
    # 갈라지는 곳과 우리 코드만 남긴다.
    parent = {}
    for depth, n, name, where in lines:
        parent = {d: v for d, v in parent.items() if d < depth}
        above = parent[max(parent)] if parent else total + 1
        parent[depth] = n
        if n >= total * 0.06 and (where.startswith("DogEarth") or n < above * 0.9):
            print(f"PROFILE {depth:3} {n * 100 // total:3}% {name[:150]} ({where})", flush=True)
