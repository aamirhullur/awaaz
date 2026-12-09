#!/usr/bin/env -S python3 -I
"""Runs a command and stops it, with every process it started, once it runs past a time bound,
so a hung build can never hold a lock that other worktrees wait on.

Usage: script/bounded.py [--lock <file>] <seconds>|heavy <command> [<argument> ...]
  Exits with the command's status, 124 when the bound stopped it, or 125 when a process it
  started still ran 60 s after a KILL, which it names. A process the command leaves running
  when it ends is named and stopped too. `heavy` is the bound for work under the shared heavy
  lock: AWAAZ_HEAVY_TIMEOUT seconds, 900 when unset.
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


def tree(group, *roots):
    """`roots`, every process in `group`, and every process they started, found by parent, so
    one that left the group or the session with setsid is found too, while its parent lives,
    and one whose parent ended is found by its group."""
    members = subprocess.run(["pgrep", "-g", str(group)], text=True, capture_output=True)
    found, pending = [], [*roots, *(int(each) for each in members.stdout.split())]
    while pending:
        parent = pending.pop()
        if parent in found:
            continue
        found.append(parent)
        children = subprocess.run(["pgrep", "-P", str(parent)], text=True, capture_output=True)
        pending += [int(child) for child in children.stdout.split() if int(child) not in found]
    return found


def shown(command):
    return " ".join(map(str, command))


def named(pids):
    """`pids`, each with the program it runs, as ps names it."""
    listed = subprocess.run(["ps", "-o", "pid=,comm=", "-p", ",".join(map(str, pids))],
                            text=True, capture_output=True).stdout
    names = dict(line.split(None, 1) for line in listed.strip().splitlines() if " " in line.strip())
    return ", ".join(f"{each} ({names.get(str(each), 'ended').strip()})" for each in pids)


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


def left(process, pids, seconds, sent):
    """The command's processes still running once all have ended or `seconds` have passed.
    Each look lists them again, from `pids`, the command's group and every process those
    started, and sends `sent` to each one new to this wait, the group with the first. A look
    that finds none running is followed by one more, for a process started just before its
    parent ended."""
    deadline = time.monotonic() + seconds
    signalled, quiet = [], False
    while True:
        listed = tree(process.pid, *pids)
        fresh = [each for each in listed if each not in signalled]
        if fresh:
            signal_all(fresh, None if signalled else process.pid, sent)
            signalled += fresh
        process.poll()
        pids = [each for each in listed if alive(each)]
        if not pids:
            if quiet:
                return pids
            quiet = True
            continue
        quiet = False
        if time.monotonic() >= deadline:
            return pids
        time.sleep(0.1)


def stop(process):
    """Ends the command and every process it started: its group, anything that left the group,
    and anything started meanwhile, listed again at each look. A TERM, then after GRACE
    seconds a KILL for any left, then a wait for those to end. Returns the ones still running
    AFTER_KILL seconds after the KILL, after naming them: only a process the kernel holds
    outlives a KILL that long."""
    # ADR 0014 D114
    pids = [] if process.poll() is not None else [process.pid]
    pids = left(process, pids, GRACE, signal.SIGTERM)
    if pids:
        pids = left(process, pids, AFTER_KILL, signal.SIGKILL)
    if pids:
        print(f"error: process {', '.join(map(str, pids))} of {shown(process.args)}"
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
    stopped whole, and a process it leaves running when it ends is named and stopped too. An
    interrupt here is passed on to all of it before this returns: one that comes before the
    command starts keeps it from starting, one that comes while it starts is held until it
    exists, and one that comes during a stop is held until that stop has finished."""
    # ADR 0014 D114
    process, held, stopping = None, [], []

    def halt(number):
        stopping.append(number)
        running = stop(process)
        if running:
            print(f"error: {shown(command)} got {signal.Signals(number).name} and could not be"
                  " stopped", file=sys.stderr, flush=True)
        sys.exit(LEFT_RUNNING if running else 128 + number)

    def interrupted(number, _frame):
        if process is None or stopping:
            held.append(number)
        else:
            halt(number)

    def settled(running, status, output, errors):
        if held:
            sys.exit(LEFT_RUNNING if running else 128 + held[0])
        return subprocess.CompletedProcess(command, LEFT_RUNNING if running else status, output,
                                           errors)

    previous = {}
    if threading.current_thread() is threading.main_thread():
        previous = {each: signal.signal(each, interrupted)
                    for each in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)}
    try:
        if held:
            sys.exit(128 + held[0])
        process = subprocess.Popen(command, start_new_session=True, **options)
        if held:
            halt(held[0])
        try:
            output, errors = process.communicate(timeout=seconds)
        except subprocess.TimeoutExpired:
            stopping.append(0)
            running = stop(process)
            output, errors = drain(process)
            print(f"error: {shown(command)} ran past {seconds} s and "
                  + ("could not be stopped" if running else "was stopped"),
                  file=sys.stderr, flush=True)
            return settled(running, TIMED_OUT, output, errors)
        stray = [each for each in tree(process.pid) if alive(each)]
        if not stray:
            return subprocess.CompletedProcess(command, process.returncode, output, errors)
        stopping.append(0)
        print(f"warning: {shown(command)} ended and left process {named(stray)} running;"
              " stopping it", file=sys.stderr, flush=True)
        running = stop(process)
        if running:
            print(f"error: {shown(command)} ended, and what it left running could not be stopped",
                  file=sys.stderr, flush=True)
        return settled(running, process.returncode, output, errors)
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
