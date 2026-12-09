#!/usr/bin/env -S python3 -I
"""Runs a command and stops it, with every process it started, once it runs past a time bound,
so a hung build can never hold a lock that other worktrees wait on.

Usage: script/bounded.py [--lock <file>] <seconds>|heavy <command> [<argument> ...]
  Exits with the command's status, 124 when the bound stopped it, or 125 when a process it
  started still ran 60 s after a KILL, or could not be looked at, which it names. A process
  the command leaves running when it ends is named and stopped too. `heavy` is the bound for
  work under the shared heavy lock: AWAAZ_HEAVY_TIMEOUT seconds, 900 when unset.
  --lock  holds an exclusive lock on <file> while the command runs, waiting for it first, and
          lets it go only once every process the command started has ended, or 60 s after a
          KILL with exit 125.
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
LOOK = 10


def limit():
    """The bound the heavy-lock scripts use: AWAAZ_HEAVY_TIMEOUT seconds, 900 when unset."""
    value = os.environ.get("AWAAZ_HEAVY_TIMEOUT", "")
    return int(value) if value.isdigit() and int(value) > 0 else DEFAULT


def alive(pid):
    """Whether `pid` is a process that has not ended: a zombie has ended. Raises when ps does not
    answer within LOOK seconds."""
    state = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], text=True,
                           capture_output=True, timeout=LOOK).stdout.strip()
    return bool(state) and not state.startswith("Z")


def listing():
    """Every running process, as {pid: (parent, group, program)}, leaving out zombies and the ps
    that listed them. A program name that is not UTF-8, as when macOS cuts a name short in the
    middle of a character, is read with stand-ins. Raises when ps does not answer within LOOK
    seconds."""
    lister = subprocess.Popen(["ps", "-A", "-ww", "-o", "pid=,ppid=,pgid=,stat=,comm="],
                              encoding="utf-8", errors="replace", stdout=subprocess.PIPE)
    try:
        listed, _ = lister.communicate(timeout=LOOK)
    except subprocess.TimeoutExpired:
        lister.kill()
        raise
    if lister.returncode:
        raise subprocess.CalledProcessError(lister.returncode, lister.args)
    rows = {}
    for line in filter(str.strip, listed.splitlines()):
        pid, parent, group, state, program = (line.split(None, 4) + [""])[:5]
        if int(pid) != lister.pid and not state.startswith("Z"):
            rows[int(pid)] = (int(parent), int(group), program.strip())
    return rows


def shown(command):
    return " ".join(map(str, command))


class Processes:
    """The command's processes: every process in one of its sessions or groups, every one they
    started, found by parent, and every one found before that still runs. The command starts in
    a session and group of its own; a process stays in its parent's session unless it calls
    setsid, which starts one only its own descendants can join, and a group lies in one session.
    So these sessions and groups hold only the command's processes, and one in a group of its
    own, or whose parent ended, is found too."""

    def __init__(self, process):
        self.process = process
        self.sessions, self.groups, self.group_of = {process.pid}, {process.pid}, {}
        self.seen_sessions, self.seen_groups = set(self.sessions), set(self.groups)
        self.found = [] if process.poll() is not None else [process.pid]
        self.names = {}
        self.failure = None
        self.ended = False

    def look(self, sent, signalled):
        """The command's processes running now, after sending `sent` to each one listed that is
        not in `signalled`, and to its group. One counts as running when the listing shows it or,
        for one it no longer shows, `alive` says so, and a look that cannot tell counts the ones
        it knows and keeps the error in `failure`. A session or group is asked for until two looks
        in a row find no process in it, so an id the system gives out again is never signalled,
        and the second look still finds a process started just before the last one ended."""
        self.failure = None
        if not self.sessions and not self.groups and not self.found:
            return []
        try:
            rows = listing()
        except (OSError, subprocess.SubprocessError, ValueError) as error:
            self.failure, rows = error, None
        sessions, unsure = {}, False
        for pid in rows or {}:
            try:
                sessions[pid] = os.getsid(pid)
            except ProcessLookupError:
                unsure = True
            except OSError as error:
                self.failure, unsure = error, True
        members = [pid for pid, (_, group, _) in (rows or {}).items()
                   if group in self.groups or sessions.get(pid) in self.sessions]
        seen, rows = rows is not None, rows or {}
        self.group_of = {pid: rows[pid][1] for pid in members}
        children = {}
        for pid, (parent, _, _) in rows.items():
            children.setdefault(parent, []).append(pid)
        listed = list(dict.fromkeys(members + self.found))
        for pid in listed:
            listed += [child for child in children.get(pid, []) if child not in listed]
        for pid in listed:
            if pid in rows:
                self.names.setdefault(pid, rows[pid][2])
        self.signal([pid for pid in listed if pid not in signalled], sent)
        signalled.update(listed)
        self.process.poll()
        running = []
        for pid in listed:
            try:
                if pid in rows or alive(pid):
                    running.append(pid)
            except (OSError, subprocess.SubprocessError) as error:
                self.failure = error
                running.append(pid)
        if seen:
            groups = {rows[pid][1] for pid in members}
            held = {sessions[pid] for pid in members + running if pid in sessions}
            self.groups = groups | (self.groups & self.seen_groups)
            self.sessions = held | (self.sessions if unsure else self.sessions & self.seen_sessions)
            self.seen_groups, self.seen_sessions = groups, held
        self.found = running
        return running

    def signal(self, pids, sent):
        for group in {self.group_of[pid] for pid in pids if pid in self.group_of}:
            try:
                os.killpg(group, sent)
            except (ProcessLookupError, PermissionError):
                pass
        for pid in pids:
            try:
                os.kill(pid, sent)
            except (ProcessLookupError, PermissionError):
                pass

    def wait(self, seconds, sent):
        """Whether all have ended within `seconds`, sending `sent` to each one once. All have
        ended once two looks in a row find none running and fail at nothing: the second finds
        a process started just before the last one found ended."""
        deadline = time.monotonic() + seconds
        signalled, quiet = set(), False
        while True:
            running = self.look(sent, signalled)
            if not running and not self.failure:
                if quiet:
                    return True
                quiet = True
                continue
            quiet = False
            if time.monotonic() >= deadline:
                return False
            time.sleep(0.1)


def stop(process):
    """Ends the command and every process it started (see Processes): a TERM, then after GRACE
    seconds a KILL for any left, then a wait for those to end. Returns the Processes, with
    `ended` False when one still ran, or could not be looked at, AFTER_KILL seconds after the
    KILL, after naming it: only a process the kernel holds outlives a KILL that long."""
    # ADR 0014 D114
    processes = Processes(process)
    processes.ended = (processes.wait(GRACE, signal.SIGTERM)
                       or processes.wait(AFTER_KILL, signal.SIGKILL))
    if not processes.ended:
        which = (f"process {', '.join(map(str, processes.found))} of" if processes.found
                 else "the processes of")
        if processes.failure:
            print(f"error: could not tell whether {which} {shown(process.args)} ended"
                  f" {AFTER_KILL:g} s after a KILL: {processes.failure}", file=sys.stderr,
                  flush=True)
        else:
            print(f"error: {which} {shown(process.args)} still ran {AFTER_KILL:g} s after a"
                  " KILL", file=sys.stderr, flush=True)
    return processes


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
    stopped whole, and once it ends, every process of it still running is stopped and named,
    the same way. An interrupt here is passed on to all of it before this returns: one that
    comes before the command starts keeps it from starting, one that comes while it starts is
    held until it exists, and one that comes during a stop is held until that stop has
    finished."""
    # ADR 0014 D114
    process, held, stopping = None, [], []

    def halt(number):
        stopping.append(number)
        if stop(process).ended:
            sys.exit(128 + number)
        print(f"error: {shown(command)} got {signal.Signals(number).name} and could not be"
              " stopped", file=sys.stderr, flush=True)
        sys.exit(LEFT_RUNNING)

    def interrupted(number, _frame):
        if process is None or stopping:
            held.append(number)
        else:
            halt(number)

    def settled(ended, status, output, errors):
        if held:
            sys.exit(128 + held[0] if ended else LEFT_RUNNING)
        return subprocess.CompletedProcess(command, status if ended else LEFT_RUNNING, output,
                                           errors)

    previous = {}
    if threading.current_thread() is threading.main_thread():
        previous = {each: signal.signal(each, interrupted)
                    for each in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP, signal.SIGQUIT)}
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
            stopped = stop(process)
            output, errors = drain(process)
            print(f"error: {shown(command)} ran past {seconds} s and "
                  + ("was stopped" if stopped.ended else "could not be stopped"),
                  file=sys.stderr, flush=True)
            return settled(stopped.ended, TIMED_OUT, output, errors)
        stopping.append(0)
        swept = stop(process)
        if swept.names:
            left = ", ".join(f"{pid} ({name})" for pid, name in swept.names.items())
            print(f"warning: {shown(command)} ended and left process {left} running; "
                  + ("it was stopped" if swept.ended else "it could not be stopped"),
                  file=sys.stderr, flush=True)
        return settled(swept.ended, process.returncode, output, errors)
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
