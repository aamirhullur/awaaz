#!/usr/bin/env -S python3 -I
"""Runs a command and stops it, with every process it started, once it runs past a time bound,
so a hung build can never hold a lock that other worktrees wait on.

Usage: script/bounded.py <seconds>|heavy <command> [<argument> ...]
  Exits with the command's status, or 124 when the bound stopped it. `heavy` is the bound for
  work under the shared heavy lock: AWAAZ_HEAVY_TIMEOUT seconds, 900 when unset.
"""

import os
import signal
import subprocess
import sys
import threading
import time

DEFAULT = 15 * 60
TIMED_OUT = 124


def limit():
    """The bound the heavy-lock scripts use: AWAAZ_HEAVY_TIMEOUT seconds, 900 when unset."""
    value = os.environ.get("AWAAZ_HEAVY_TIMEOUT", "")
    return int(value) if value.isdigit() and int(value) > 0 else DEFAULT


def stop(process):
    """Ends every process in `process`'s group: a TERM, then after 5 s a KILL for any left. A
    group left with only processes that have ended answers EPERM on macOS, so that counts as
    gone too."""
    for sent in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(process.pid, sent)
        except (ProcessLookupError, PermissionError):
            return
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            process.poll()
            try:
                os.killpg(process.pid, 0)
            except (ProcessLookupError, PermissionError):
                return
            time.sleep(0.1)


def run(command, seconds, **options):
    """`command` run to its end, as subprocess.run does, or stopped once it ran past `seconds`,
    with the return code TIMED_OUT. The command runs in a session of its own, so it can be
    stopped whole, and an interrupt here is passed on to all of it."""
    # ADR 0014 D112
    process = subprocess.Popen(command, start_new_session=True, **options)

    def interrupted(number, _frame):
        stop(process)
        sys.exit(128 + number)

    previous = {}
    if threading.current_thread() is threading.main_thread():
        previous = {each: signal.signal(each, interrupted)
                    for each in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)}
    try:
        try:
            output, errors = process.communicate(timeout=seconds)
            return subprocess.CompletedProcess(command, process.returncode, output, errors)
        except subprocess.TimeoutExpired:
            stop(process)
            output, errors = process.communicate()
            print(f"error: {' '.join(map(str, command))} ran past {seconds} s and was stopped",
                  file=sys.stderr, flush=True)
            return subprocess.CompletedProcess(command, TIMED_OUT, output, errors)
    finally:
        for each, handler in previous.items():
            signal.signal(each, handler)


def main():
    if len(sys.argv) < 3 or not (sys.argv[1].isdigit() or sys.argv[1] == "heavy"):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    seconds = limit() if sys.argv[1] == "heavy" else int(sys.argv[1])
    return run(sys.argv[2:], seconds).returncode


if __name__ == "__main__":
    sys.exit(main())
