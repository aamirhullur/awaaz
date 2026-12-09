#!/usr/bin/env -S python3 -I
"""Runs a command and stops it, with every process it started, once it runs past a time bound,
so a hung build can never hold a lock that other worktrees wait on.

Usage: script/bounded.py [--lock <file>] <seconds>|heavy <command> [<argument> ...]
  Exits with the command's status, 124 when the bound stopped it, or 125 when a process it
  started still ran 60 s after a KILL, which it names. `heavy` is the bound for work under the
  shared heavy lock: AWAAZ_HEAVY_TIMEOUT seconds, 900 when unset.
  --lock  holds an exclusive lock on <file> while the command runs, waiting for it first, and
          lets it go only once every process the command started has ended, or has outlived a
          KILL by 60 s.
"""

import fcntl
import os
import signal
import subprocess
import sys
import threading
import time

DEFAULT = 15 * 60
TIMED_OUT = 124
LEFT_RUNNING = 125
GRACE = 5
AFTER_KILL = 60
DRAIN = 2


def limit():
    """The bound the heavy-lock scripts use: AWAAZ_HEAVY_TIMEOUT seconds, 900 when unset."""
    value = os.environ.get("AWAAZ_HEAVY_TIMEOUT", "")
    return int(value) if value.isdigit() and int(value) > 0 else DEFAULT


def alive(pid):
    """Whether `pid` is a process that has not ended: a zombie has ended."""
    state = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], text=True,
                           capture_output=True).stdout.strip()
    return bool(state) and not state.startswith("Z")


def tree(*roots):
    """`roots` and every process they started, found by parent, so one that left the group or
    the session with setsid is found too, while its parent lives."""
    found, pending = [], list(roots)
    while pending:
        parent = pending.pop()
        if parent in found:
            continue
        found.append(parent)
        children = subprocess.run(["pgrep", "-P", str(parent)], text=True, capture_output=True)
        pending += [int(child) for child in children.stdout.split() if int(child) not in found]
    return found


def signal_all(pids, group, sent):
    for each in pids:
        try:
            os.kill(each, sent)
        except (ProcessLookupError, PermissionError):
            pass
    if group is None:
        return
    try:
        os.killpg(group, sent)
    except (ProcessLookupError, PermissionError):
        pass


def left(process, pids, seconds, killed=None):
    """The ones of `pids` still running once all have ended or `seconds` have passed. Given
    `killed`, the processes sent a KILL so far, each look first lists again every process the
    ones still running started, and sends a KILL to each new one, its group with the first."""
    deadline = time.monotonic() + seconds
    while True:
        if killed is not None:
            pids = tree(*pids)
            fresh = [each for each in pids if each not in killed]
            signal_all(fresh, None if killed else process.pid, signal.SIGKILL)
            killed += fresh
        process.poll()
        pids = [each for each in pids if alive(each)]
        if not pids or time.monotonic() >= deadline:
            return pids
        time.sleep(0.1)


def stop(process):
    """Ends `process` and every process it started, its group and anything that left it: a
    TERM, then after GRACE seconds a KILL for any left and any they started meanwhile, then a
    wait for those to end. Returns the ones still running AFTER_KILL seconds after the KILL,
    after naming them: only a process the kernel holds outlives a KILL that long."""
    # ADR 0014 D114
    pids = tree(process.pid)
    signal_all(pids, process.pid, signal.SIGTERM)
    pids = left(process, pids, GRACE)
    if pids:
        pids = left(process, pids, AFTER_KILL, killed=[])
    if pids:
        print(f"error: process {', '.join(map(str, pids))} of {' '.join(map(str, process.args))}"
              f" still ran {AFTER_KILL:g} s after a KILL", file=sys.stderr, flush=True)
    return pids


def drain(process):
    """What is left of the command's output, waiting DRAIN seconds at most: a process that held
    on to the pipe and could not be ended keeps it no longer than that."""
    try:
        return process.communicate(timeout=DRAIN)
    except subprocess.TimeoutExpired:
        for pipe in (process.stdout, process.stderr):
            if pipe:
                pipe.close()
        return None, None


def run(command, seconds, **options):
    """`command` run to its end, as subprocess.run does, or stopped once it ran past `seconds`,
    with the return code TIMED_OUT. The command runs in a session of its own, so it can be
    stopped whole, and an interrupt here is passed on to all of it before this returns: one
    that comes before the command exists is held until it does."""
    # ADR 0014 D114
    process, early = None, []

    def interrupted(number, _frame):
        if process is None:
            early.append(number)
            return
        sys.exit(LEFT_RUNNING if stop(process) else 128 + number)

    previous = {}
    if threading.current_thread() is threading.main_thread():
        previous = {each: signal.signal(each, interrupted)
                    for each in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)}
    try:
        process = subprocess.Popen(command, start_new_session=True, **options)
        if early:
            interrupted(early[0], None)
        try:
            output, errors = process.communicate(timeout=seconds)
            return subprocess.CompletedProcess(command, process.returncode, output, errors)
        except subprocess.TimeoutExpired:
            running = stop(process)
            output, errors = drain(process)
            print(f"error: {' '.join(map(str, command))} ran past {seconds} s and "
                  + ("could not be stopped" if running else "was stopped"),
                  file=sys.stderr, flush=True)
            return subprocess.CompletedProcess(command, LEFT_RUNNING if running else TIMED_OUT,
                                               output, errors)
    finally:
        for each, handler in previous.items():
            signal.signal(each, handler)


def locked(path):
    """An open file holding an exclusive lock on `path`, after saying so when it has to wait."""
    holder = open(path, "a")
    try:
        fcntl.flock(holder, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print(f"==> waiting for {path}, another build holds it", file=sys.stderr, flush=True)
        fcntl.flock(holder, fcntl.LOCK_EX)
    return holder


def main():
    arguments = sys.argv[1:]
    lock = None
    if arguments[:1] == ["--lock"] and len(arguments) > 1:
        lock, arguments = arguments[1], arguments[2:]
    if len(arguments) < 2 or not (arguments[0].isdigit() or arguments[0] == "heavy"):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    seconds = limit() if arguments[0] == "heavy" else int(arguments[0])
    holder = locked(lock) if lock else None
    try:
        return run(arguments[1:], seconds).returncode
    finally:
        if holder:
            holder.close()


if __name__ == "__main__":
    sys.exit(main())
