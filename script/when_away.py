#!/usr/bin/env -S python3 -I
"""Runs a build or a test on this Mac only while nobody is using it.

    script/when_away.py swift test --filter AwaazCoreTests.StoreTests
    script/when_away.py --self-test

The command starts once nobody has touched the keyboard, mouse or trackpad for AWAY seconds, no
app plays sound or listens to a microphone, as in a call or a film, and other work leaves a core
free (the load average is under the number of cores). It says what it waits for. It runs at
background priority, which macOS keeps on the efficiency cores. When someone touches the Mac again,
or a call or a film starts, the command and every process it started stop within TICK seconds, and
go on after the next AWAY seconds alone. One command runs at a time: a second one waits for the
first.

Exits with the command's status, or 75 when GIVE_UP seconds passed before it could finish.
"""

import ctypes
import fcntl
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bounded  # noqa: E402

AWAY = 3 * 60
TICK = 2
GIVE_UP = 8 * 60 * 60
GAVE_UP = 75
LOCK = "/private/tmp/awaaz-when-away.lock"
HARDWARE_INPUT, ANY_EVENT = 1, 0xFFFFFFFF


class Mac:
    """Whether someone is using this Mac."""

    def __init__(self):
        services = ctypes.CDLL(
            "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
        self.since = services.CGEventSourceSecondsSinceLastEventType
        self.since.restype = ctypes.c_double
        self.since.argtypes = [ctypes.c_int32, ctypes.c_uint32]

    def touched(self):
        return self.since(HARDWARE_INPUT, ANY_EVENT) < AWAY

    def sounding(self):
        held = subprocess.run(["pmset", "-g", "assertions"], capture_output=True, text=True).stdout
        return bool(re.search(r"^\s*Resources:.*\baudio-(in|out)\b", held, re.MULTILINE))

    def busy(self):
        return os.getloadavg()[0] >= os.cpu_count()

    def used(self):
        """What shows that someone is here, or None. A person in a call or a film touches nothing."""
        if self.touched():
            return "someone is using this Mac"
        return "sound is playing or a microphone is on" if self.sounding() else None

    def held(self):
        """Why nothing may start now, or None."""
        return self.used() or ("other work fills the cores" if self.busy() else None)


def say(text):
    print(f"==> {time.strftime('%H:%M:%S')} {text}", file=sys.stderr, flush=True)


def send(processes, sent):
    """Sends `sent` to the command and all it started, until a look finds no process left out: a
    process can start another between the look that lists it and the signal that stops it."""
    signalled, before = set(), -1
    while len(signalled) != before:
        before = len(signalled)
        processes.look(sent, signalled)


def run(command, mac, tick=TICK, give_up=GIVE_UP, lock=LOCK):
    # ADR 0014 D137
    deadline = time.monotonic() + give_up
    process, paused, ended_by = None, False, []
    previous = {each: signal.signal(each, lambda number, _: ended_by.append(number))
                for each in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)}
    holder = open(lock, "a")
    try:
        said = None
        while process is None or process.poll() is None:
            if ended_by or time.monotonic() >= deadline:
                break
            if process is None:
                why = mac.held() or (None if taken(holder) else "another command runs first")
                if why and why != said:
                    say(f"waiting: {why}")
                    said = why
                if not why:
                    say("started")
                    process = subprocess.Popen(command, start_new_session=True,
                                               env={**os.environ, "AWAAZ_BUILD_BY": "when_away.py"})
                    processes = bounded.Processes(process)
            elif not paused and (why := mac.used()):
                send(processes, signal.SIGSTOP)
                paused = True
                say(f"paused: {why}")
            elif paused and not mac.held():
                send(processes, signal.SIGCONT)
                paused = False
                say("going on")
            if process is None:
                time.sleep(tick)
            else:
                try:
                    process.wait(tick)
                except subprocess.TimeoutExpired:
                    pass
        finished = process is not None and process.poll() is not None
        if process is not None:
            if paused:
                send(processes, signal.SIGCONT)
            if not bounded.stop(process).ended:
                return bounded.LEFT_RUNNING
        if finished:
            return process.returncode if process.returncode >= 0 else 128 - process.returncode
        if ended_by:
            return 128 + ended_by[0]
        say(f"gave up after {give_up:g} s: someone was using this Mac, or the command took too long")
        return GAVE_UP
    finally:
        holder.close()
        for each, handler in previous.items():
            signal.signal(each, handler)


def taken(holder):
    try:
        fcntl.flock(holder, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return False
    return True


class Pretend(Mac):
    """A Mac whose use the self-test decides, by files in `folder` named for each sign of it."""

    def __init__(self, folder):
        self.folder = folder

    def touched(self):
        return os.path.exists(os.path.join(self.folder, "touched"))

    def sounding(self):
        return os.path.exists(os.path.join(self.folder, "sounding"))

    def busy(self):
        return os.path.exists(os.path.join(self.folder, "busy"))


COUNTER = """
import os, sys, time
if os.fork() == 0:
    os.setsid()
    name = "grandchild"
else:
    name = "child"
while not os.path.exists("finish"):
    with open(name, "a") as handle:
        handle.write(".")
    time.sleep(0.01)
open("env", "w").write(os.environ.get("AWAAZ_BUILD_BY", ""))
if name == "child":
    os.wait()
    sys.exit(7)
"""


def self_test():
    failures, count = [], 0
    here = os.path.dirname(os.path.abspath(__file__))

    def check(label, right):
        nonlocal count
        count += 1
        if not right:
            failures.append(label)

    def until(condition, seconds=20):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if condition():
                return True
            time.sleep(0.02)
        return False

    with tempfile.TemporaryDirectory() as top:
        def start(name, give_up=60, *marks):
            folder = os.path.join(top, name)
            os.makedirs(folder)
            for mark in marks:
                open(os.path.join(folder, mark), "w").close()
            code = ("import sys; sys.path.insert(0, sys.argv[1]); import when_away as w\n"
                    "sys.exit(w.run([sys.executable, '-I', '-c', w.COUNTER], w.Pretend('.'),"
                    " 0.05, float(sys.argv[2]), 'lock'))")
            runner = subprocess.Popen(
                [sys.executable, "-I", "-c", code, here, str(give_up)], cwd=folder, stderr=subprocess.PIPE, text=True)

            def path(leaf):
                return os.path.join(folder, leaf)

            def size(leaf):
                return os.path.getsize(path(leaf)) if os.path.exists(path(leaf)) else 0

            def both_grow():
                before = size("child"), size("grandchild")
                return until(lambda: size("child") > before[0] and size("grandchild") > before[1])

            def both_still():
                def still():
                    before = size("child"), size("grandchild")
                    time.sleep(0.3)
                    return before == (size("child"), size("grandchild"))
                return until(still)
            return runner, path, both_grow, both_still

        runner, path, both_grow, both_still = start("pauses", 60, "touched")
        time.sleep(0.5)
        check("does not start while someone is using the Mac", not os.path.exists(path("child")))
        open(path("sounding"), "w").close()
        os.remove(path("touched"))
        time.sleep(0.5)
        check("does not start while sound plays or a microphone is on",
              not os.path.exists(path("child")))
        open(path("busy"), "w").close()
        os.remove(path("sounding"))
        time.sleep(0.5)
        check("does not start while other work fills the cores", not os.path.exists(path("child")))
        os.remove(path("busy"))
        check("starts once nobody is", both_grow())
        open(path("touched"), "w").close()
        check("pauses all of it, a process in a session of its own too", both_still())
        os.remove(path("touched"))
        check("goes on once nobody is", both_grow())
        open(path("sounding"), "w").close()
        check("pauses when a call or a film starts, though nobody touches the Mac", both_still())
        os.remove(path("sounding"))
        check("goes on after it", both_grow())
        open(path("finish"), "w").close()
        check("ends with the command's status", runner.wait(30) == 7)
        with open(path("env")) as handle:
            check("tells Package.swift who builds", handle.read() == "when_away.py")
        said = runner.stderr.read()
        check("says each step and why", all(word in said for word in (
            "waiting: someone is using", "waiting: sound is playing", "waiting: other work",
            "started", "paused: someone is using", "paused: sound is playing", "going on")))

        folder = os.path.join(top, "second")
        os.makedirs(folder)
        with open(os.path.join(folder, "lock"), "w") as first:
            taken(first)
            code = ("import sys; sys.path.insert(0, sys.argv[1]); import when_away as w\n"
                    "sys.exit(w.run(['/usr/bin/true'], w.Pretend('.'), 0.05, 1, 'lock'))")
            second = subprocess.run([sys.executable, "-I", "-c", code, here], cwd=folder,
                                    stderr=subprocess.PIPE, text=True, timeout=30)
        check("a second command says that it waits for the first",
              second.returncode == GAVE_UP and "waiting: another command runs first" in second.stderr)

        runner, path, both_grow, both_still = start("never", 1, "touched")
        check("gives up when it never could start", runner.wait(30) == GAVE_UP)
        runner.stderr.close()

        runner, path, both_grow, both_still = start("stopped", 60)
        both_grow()
        open(path("touched"), "w").close()
        both_still()
        runner.terminate()
        check("a TERM while paused ends it", runner.wait(30) == 128 + signal.SIGTERM)
        os.remove(path("touched"))
        check("and leaves nothing running", both_still())
        runner.stderr.close()
    for failure in failures:
        print("FAIL", failure)
    print(f"when_away: {count - len(failures)} of {count} checks right")
    return 1 if failures else 0


def main():
    command = sys.argv[1:]
    if command == ["--self-test"]:
        return self_test()
    if not command or command[0].startswith("-"):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    if os.environ.get("GITHUB_ACTIONS") == "true":
        return subprocess.run(command).returncode
    if sys.platform != "darwin":
        print("error: Awaaz builds only on macOS", file=sys.stderr)
        return 1
    return run([shutil.which("taskpolicy") or "/usr/sbin/taskpolicy", "-b", *command], Mac())


if __name__ == "__main__":
    sys.exit(main())
