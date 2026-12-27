#!/usr/bin/env python3
"""Capture noisy checks on disk; expose bounded evidence, never infer test success.

Run inside the pinned environment through scripts/dev. This is a presentation
wrapper, not a replacement for test-bounded or its memory/time containment.
"""

import argparse
from collections import deque
import datetime
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parent.parent
ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")


def log_lines(path):
    """Stream physical lines with bounded memory even for enormous JSON lines."""
    with path.open("rb") as source:
        number = 0
        while chunk := source.readline(8192):
            number += 1
            clipped = not chunk.endswith(b"\n") and len(chunk) == 8192
            text = ANSI.sub("", chunk.decode("utf-8", errors="replace")).rstrip()
            text = "".join(c for c in text if c.isprintable() or c == "\t")
            while chunk and not chunk.endswith(b"\n"):
                chunk = source.readline(8192)
            yield number, text + (" [long line; see log]" if clipped else "")


def clip(text, width=240):
    return text if len(text) <= width else text[:width - 3] + "..."


def summary(path, status):
    """Select bounded diagnostic evidence; the exit status remains authoritative."""
    totals, details, warnings = [], [], []
    tail = deque(maxlen=5)
    total_count = detail_count = warning_count = 0
    resource = False
    for number, line in log_lines(path):
        if not line:
            continue
        entry = f"{number}: {clip(line)}"
        tail.append(entry)
        if re.search(r"\d+ examples?, \d+ failures?|Test suite .*: (PASS|FAIL)$|^Cases:|^Ran \d+ tests? in|^OK$|^FAILED", line):
            total_count += 1
            if len(totals) < 10:
                totals.append(entry)
        if re.search(r"\bwarning:|\[-W", line):
            warning_count += 1
            if len(warnings) < 3:
                warnings.append(entry)
        if re.search(r"\berror:|^\s*\d+\)|^\s*(expected:|but got:)|uncaught exception|Heap exhausted|TEST RESOURCE EXHAUSTION", line):
            detail_count += 1
            if len(details) < 8:
                details.append(entry)
        resource |= bool(re.search(r"Heap exhausted|TEST RESOURCE EXHAUSTION|out of memory|OOM", line, re.IGNORECASE))
    result = [f"Log flags: resource exhaustion={'yes' if resource else 'not detected'}; warning lines={warning_count}"]
    result += totals or ["No recognized test totals; exit status describes the command only."]
    result += warnings + details
    if status != 0:
        result += ["Last log lines:"] + list(tail)
    if total_count > len(totals) or detail_count > len(details) or warning_count > len(warnings):
        result.append("Additional evidence omitted; request a targeted log excerpt.")
    return result


def write_json(path, value):
    # Atomic last-run pointers; concurrent runs retain their own immutable logs.
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as target:
        temporary = Path(target.name)
        json.dump(value, target, indent=2)
        target.write("\n")
    temporary.replace(path)


class Interrupted(Exception):
    def __init__(self, signum):
        self.signum = signum


def bounded_copy(source, output, limit):
    """Drain a child fully while retaining a bounded head/tail, not killing it."""
    head = limit // 2
    tail_limit = limit - head
    tail = bytearray()
    total = 0
    while chunk := source.read(65536):
        total += len(chunk)
        prefix = chunk[:head]
        output.write(prefix)
        head -= len(prefix)
        tail.extend(chunk[len(prefix):])
        if len(tail) > tail_limit:
            del tail[:-tail_limit]
    if total > limit:
        output.write(b'\n[log truncated: retaining bounded head and tail]\n')
    output.write(tail)
    return total


def run(args):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,79}", args.label):
        raise ValueError("label must be 1-80 letters/digits/dots/underscores/hyphens")
    command = args.command
    if command[:1] == ["--"]:
        command = command[1:]
    if not command:
        raise ValueError("a command is required after LABEL --")
    limit = int(os.environ.get("EXFOL_CHECK_MAX_LOG_BYTES", "0"))
    if limit and limit < 1024:
        raise ValueError("EXFOL_CHECK_MAX_LOG_BYTES must be 0 or at least 1024")
    store = Path(os.environ.get("EXFOL_CHECK_LOG_DIR", ROOT / ".agent-logs")).resolve()
    store.mkdir(parents=True, exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix=args.label + "-", dir=store))
    log = directory / "output.log"
    metadata = {"label": args.label, "command": command, "cwd": str(Path.cwd()),
                "started": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "log": str(log), "status": "running"}

    def save():
        write_json(directory / "run.json", metadata)
        write_json(store / "latest.json", metadata)
        write_json(store / (args.label + ".json"), metadata)

    save()
    log_kind = "bounded" if limit else "full"
    metadata["log_limit_bytes"] = limit or None
    print(f"Running {args.label}; {log_kind} log: {log}", flush=True)
    start = time.monotonic()
    process = None

    def interrupt(signum, _frame):
        raise Interrupted(signum)

    handlers = {sig: signal.signal(sig, interrupt) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        with log.open("wb") as output:
            try:
                process = subprocess.Popen(command, stdout=subprocess.PIPE if limit else output,
                                           stderr=subprocess.STDOUT,
                                           start_new_session=True)
                if limit:
                    metadata["original_log_bytes"] = bounded_copy(process.stdout, output, limit)
                    metadata["log_truncated"] = metadata["original_log_bytes"] > limit
                    process.stdout.close()
                status = process.wait()
                status = status if status >= 0 else 128 - status
            except OSError as problem:
                output.write((str(problem) + "\n").encode())
                status = 127
            except Interrupted as interrupted:
                if process is not None:
                    os.killpg(process.pid, signal.SIGTERM)
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        os.killpg(process.pid, signal.SIGKILL)
                        process.wait()
                status = 128 + interrupted.signum
    finally:
        for sig, handler in handlers.items():
            signal.signal(sig, handler)
    metadata.update(status="finished", exit_code=status, seconds=round(time.monotonic() - start, 3),
                    bytes=log.stat().st_size)
    save()
    lines = [f"{args.label}: exit {status}; {metadata['seconds']}s; {metadata['bytes']} log bytes"]
    lines += summary(log, status)
    lines += [f"{log_kind.capitalize()} log: {log}", f"Run record: {directory / 'run.json'}"]
    rendered = "\n".join(lines) + "\n"
    (directory / "summary.txt").write_text(rendered)
    print(rendered, end="")
    return status


def show(args):
    if not 1 <= args.lines <= 80 or args.start is not None and args.start < 1:
        raise ValueError("lines must be 1-80 and start must be positive")
    if args.file:
        path = Path(args.file)
    else:
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,79}", args.label):
            raise ValueError("invalid log label")
        store = Path(os.environ.get("EXFOL_CHECK_LOG_DIR", ROOT / ".agent-logs"))
        path = Path(json.loads((store / (args.label + ".json")).read_text())["log"])
    print(f"Log: {path}")
    selected = deque(maxlen=args.lines)
    for number, line in log_lines(path):
        if args.start is not None and number < args.start:
            continue
        if args.match is not None and args.match.casefold() not in line.casefold():
            continue
        entry = f"{number}: {clip(line)}"
        if args.start is not None or args.match is not None:
            print(entry)
            selected.append(entry)
            if len(selected) == args.lines:
                break
        else:
            selected.append(entry)
    if args.start is None and args.match is None:
        print("\n".join(selected))
    print("Bounded excerpt; request another range if needed. Full log is unchanged.")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    capture = commands.add_parser("run")
    capture.add_argument("label")
    capture.add_argument("command", nargs=argparse.REMAINDER)
    view = commands.add_parser("log")
    view.add_argument("label", nargs="?", default="latest")
    view.add_argument("--file")
    view.add_argument("--start", type=int)
    view.add_argument("--lines", type=int, default=30)
    view.add_argument("--match", help="case-insensitive literal text, not a regex")
    args = parser.parse_args()
    try:
        return run(args) if args.action == "run" else show(args)
    except (OSError, ValueError, KeyError) as problem:
        print(f"agent-check: {problem}", file=sys.stderr)
        return 125


if __name__ == "__main__":
    sys.exit(main())
