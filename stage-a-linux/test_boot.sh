#!/usr/bin/env bash
set -euo pipefail

STAGE_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$STAGE_DIR/.." && pwd)"
FW="$STAGE_DIR/out/fw_payload.bin"
NEMU="${NEMU_BIN:-$REPO_ROOT/nemu/build/riscv32-linux-nemu}"
NPC="${NPC_BIN:-$REPO_ROOT/npc/build/Vrv32imac_linux}"
NEMU_MAX_INST="${NEMU_MAX_INST:-150000000}"
NPC_MAX_INST="${NPC_MAX_INST:-150000000}"
QEMU_TIMEOUT="${QEMU_TIMEOUT:-45}"

if [ ! -f "$FW" ]; then
  echo "ERROR: $FW not found. Run ./build_stage_a.sh first." >&2
  exit 1
fi

MODE="${1:-both}"

run_qemu() {
  command -v qemu-system-riscv32 >/dev/null 2>&1 || {
    echo "ERROR: qemu-system-riscv32 not found in PATH." >&2
    exit 1
  }
  echo "================ [QEMU] qemu-system-riscv32 -M virt -bios none -kernel fw_payload.bin ================"
  python3 - "$FW" "$QEMU_TIMEOUT" <<'PYEOF'
import os, pty, select, subprocess, sys, time

fw = sys.argv[1]
timeout_sec = float(sys.argv[2])
master, slave = pty.openpty()
cmd = [
    "qemu-system-riscv32", "-M", "virt", "-m", "64M",
    "-bios", "none", "-kernel", fw, "-nographic",
]
proc = subprocess.Popen(cmd, stdin=slave, stdout=slave, stderr=slave, close_fds=True)
os.close(slave)

commands = ["uname -a", "cat /proc/cpuinfo", "ls /", "free", "poweroff"]
cmd_idx = 0
buf = b""
deadline = time.time() + timeout_sec
timed_out = False
ret = -1

try:
    while time.time() < deadline:
        r, _, _ = select.select([master], [], [], 0.2)
        if r:
            try:
                chunk = os.read(master, 4096)
            except OSError:
                break
            if not chunk:
                break
            sys.stdout.buffer.write(chunk)
            sys.stdout.buffer.flush()
            buf += chunk
            if buf.endswith(b" # ") and cmd_idx < len(commands):
                c = commands[cmd_idx]
                cmd_idx += 1
                time.sleep(0.05)
                os.write(master, (c + "\n").encode())
                buf = b""
        if proc.poll() is not None:
            break
    if proc.poll() is None:
        remaining = deadline - time.time()
        if remaining > 0:
            try:
                ret = proc.wait(timeout=min(5.0, remaining))
            except subprocess.TimeoutExpired:
                timed_out = True
                proc.kill()
                try:
                    ret = proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    ret = -9
        else:
            timed_out = True
            proc.kill()
            try:
                ret = proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                ret = -9
    else:
        ret = proc.returncode
finally:
    os.close(master)
    if proc.poll() is None:
        proc.kill()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass

print(f"\n[QEMU] exit_code={ret}, timed_out={timed_out}, commands_executed={cmd_idx}/{len(commands)}")
sys.exit(0 if (not timed_out and ret == 0 and cmd_idx == len(commands)) else 1)
PYEOF
}

run_nemu() {
  if [ ! -x "$NEMU" ]; then
    echo "ERROR: $NEMU not found or not executable." >&2
    exit 1
  fi
  echo "================ [NEMU] riscv32-linux-nemu -b fw_payload.bin ================"
  "$NEMU" -b --log=/dev/null \
    --max-inst="$NEMU_MAX_INST" \
    --uart-rx='uname -a\ncat /proc/cpuinfo\nls /\nfree\npoweroff\n' \
    "$FW"
}

run_npc() {
  if [ ! -x "$NPC" ]; then
    echo "ERROR: $NPC not found or not executable." >&2
    exit 1
  fi
  echo "================ [NPC] Vrv32imac_linux fw_payload.bin ================"
  "$NPC" \
    --max-inst="$NPC_MAX_INST" \
    --uart-rx='uname -a\ncat /proc/cpuinfo\nls /\nfree\npoweroff\n' \
    --perf \
    "$FW"
}

case "$MODE" in
  qemu) run_qemu ;;
  nemu) run_nemu ;;
  npc)  run_npc ;;
  both) run_qemu; echo ""; run_nemu ;;
  all)  run_qemu; echo ""; run_nemu; echo ""; run_npc ;;
  *) echo "Usage: $0 [qemu|nemu|npc|both|all]" >&2; exit 1 ;;
esac
