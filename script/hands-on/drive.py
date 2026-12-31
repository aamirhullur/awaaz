"""Drives the real Awaaz Dev app on a GitHub Mac the way a person would: real windows, posted
keys, real speech through a loopback microphone that is taken away mid-sentence, the real model
and its real download server. Runs only on GitHub Actions. Each check stands alone: one that
fails or cannot run is reported, and the rest go on."""

import ctypes
import fcntl
import json
import os
import plistlib
import re
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
import traceback
import wave

if os.environ.get("GITHUB_ACTIONS") != "true":
    sys.exit("runs on GitHub Actions only")

import AppKit
import ApplicationServices as AX
import CoreAudio as CA
import Quartz

OUT = os.path.abspath(sys.argv[1])
BUNDLE = os.path.abspath(sys.argv[2])
BUNDLE_ID = "com.razah.awaaz.dev"
EXE = f"{BUNDLE}/Contents/MacOS/Awaaz Dev"
COMMAND = f"{BUNDLE}/Contents/Helpers/awaaz"
SUPPORT = os.path.expanduser("~/Library/Application Support")
os.makedirs(OUT, exist_ok=True)
START = time.time()
RESULTS = []
LOG = open(f"{OUT}/drive.log", "a", buffering=1)


def say(text):
    line = f"[{time.time() - START:7.1f}] {text}"
    print(line, flush=True)
    LOG.write(line + "\n")


def sh(*command, check=False, timeout=120):
    try:
        done = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        say(f"$ {' '.join(command)} timed out")
        return ""
    if done.returncode:
        say(f"$ {' '.join(command)[:200]} -> {done.returncode} {done.stderr.strip()[:300]}")
        if check:
            raise RuntimeError(done.stderr)
    return done.stdout


def shot(name):
    sh("screencapture", "-x", f"{OUT}/{name}.png", timeout=20)


def wait(what, probe, timeout=15, every=0.1):
    end = time.time() + timeout
    while time.time() < end:
        found = probe()
        if found:
            return found
        time.sleep(every)
    raise AssertionError(f"waited {timeout} s for {what}")


def check(name):
    def wrap(body):
        say(f"=== {name}")
        notes = []
        try:
            verdict = body(notes.append) or "PASS"
        except AssertionError as problem:
            verdict = "FAIL"
            notes.append(str(problem))
        except Exception as problem:
            verdict = "COULD NOT RUN"
            notes.append(f"{type(problem).__name__}: {problem}")
            LOG.write(traceback.format_exc())
        order = f"{len(RESULTS):02d}"
        slug = re.sub("[^a-z0-9]+", "-", name.lower())
        shot(f"{order}-{slug}-{verdict.split()[0].lower()}")
        try:
            dump(order)
        except Exception as problem:
            say(f"no tree: {problem}")
        RESULTS.append({"check": name, "verdict": verdict, "notes": notes})
        say(f"--- {verdict}: {name}")
        for note in notes:
            say(f"      {note}")
        report()
        return body
    return wrap


def report():
    with open(f"{OUT}/results.json", "w") as handle:
        json.dump(RESULTS, handle, indent=1)
    with open(f"{OUT}/summary.md", "w") as handle:
        handle.write("| Check | Result | What was seen |\n|---|---|---|\n")
        for result in RESULTS:
            seen = "<br>".join(n.replace("|", "\\|") for n in result["notes"])
            handle.write(f"| {result['check']} | {result['verdict']} | {seen} |\n")


# The app, read and pressed through Accessibility


def get(element, name):
    error, value = AX.AXUIElementCopyAttributeValue(element, name, None)
    return value if error == 0 else None


def children(element):
    return list(get(element, "AXChildren") or [])


def walk(element, depth=0, limit=60):
    yield element, depth
    if depth < limit:
        for child in children(element):
            yield from walk(child, depth + 1, limit)


def text(element):
    for name in ("AXTitle", "AXDescription", "AXValue"):
        value = get(element, name)
        if isinstance(value, str) and value:
            return value
    return ""


def texts(element):
    return " ".join(shown for each, _ in walk(element) if (shown := text(each)))


def frame(element):
    position, size = get(element, "AXPosition"), get(element, "AXSize")
    if position is None or size is None:
        return None
    _, point = AX.AXValueGetValue(position, AX.kAXValueCGPointType, None)
    _, area = AX.AXValueGetValue(size, AX.kAXValueCGSizeType, None)
    return point.x, point.y, area.width, area.height


PRESSABLE = ("AXButton", "AXCheckBox", "AXPopUpButton", "AXRadioButton", "AXMenuItem")


def press(element):
    if get(element, "AXRole") not in PRESSABLE:
        inside = (each for each, _ in walk(element) if get(each, "AXRole") in PRESSABLE)
        element = next(inside, element)
    return AX.AXUIElementPerformAction(element, "AXPress")


class App:
    process = None

    def launch(self, *arguments):
        say(f"launch {' '.join(arguments)}")
        output = open(f"{OUT}/app-output.log", "a")
        self.process = subprocess.Popen([EXE, *arguments], stdout=output, stderr=output)
        self.element = AX.AXUIElementCreateApplication(self.process.pid)
        AX.AXUIElementSetMessagingTimeout(self.element, 4)
        wait("the app to answer", lambda: get(self.element, "AXRole"), 60)

    def end(self):
        if not self.process:
            return
        self.process.terminate()
        try:
            self.process.wait(20)
        except subprocess.TimeoutExpired:
            say("the app did not end in 20 s")
            self.process.kill()
        self.process = None

    def windows(self):
        return list(get(self.element, "AXWindows") or [])

    def main(self):
        return next((w for w in self.windows() if get(w, "AXIdentifier") == "main"), None)

    def open_main(self):
        if not self.main():
            sh("open", BUNDLE)
        return wait("the main window", self.main, 20)

    def find(self, identifier=None, containing=None, role=None, prefix=None, scope=None):
        for root in [scope] if scope else self.windows():
            for element, _ in walk(root):
                own = get(element, "AXIdentifier") or ""
                if identifier and own != identifier:
                    continue
                if prefix and not own.startswith(prefix):
                    continue
                if role and get(element, "AXRole") != role:
                    continue
                if containing:
                    shown = " ".join(
                        str(get(element, n) or "") for n in ("AXTitle", "AXDescription", "AXValue"))
                    if containing.lower() not in shown.lower():
                        continue
                return element
        return None

    def need(self, timeout=10, **query):
        return wait(str(query), lambda: self.find(**query), timeout)

    def press(self, timeout=10, **query):
        element = self.need(timeout, **query)
        say(f"press {query} -> {press(element)}")
        return element

    def page(self, name):
        self.open_main()
        inner = self.need(identifier=f"sidebar.{name}")
        row = inner
        while row is not None and get(row, "AXRole") != "AXRow":
            row = get(row, "AXParent")
        AX.AXUIElementSetAttributeValue(row or inner, "AXSelected", True)
        time.sleep(1)

    def tab(self, name):
        self.page("settings")
        self.press(identifier=f"settings.tab.{name}")
        time.sleep(1)

    def front(self):
        AppKit.NSRunningApplication.runningApplicationWithProcessIdentifier_(
            self.process.pid).activateWithOptions_(2)
        AX.AXUIElementPerformAction(self.main(), "AXRaise")
        time.sleep(1)
        frontmost = AppKit.NSWorkspace.sharedWorkspace().frontmostApplication()
        say(f"in front: {get(self.element, 'AXFrontmost')}, workspace {frontmost}")
        if not get(self.element, "AXFrontmost"):
            AX.AXUIElementSetAttributeValue(self.element, "AXFrontmost", True)
            time.sleep(1)

    def menu(self, title):
        for element, _ in walk(get(self.element, "AXMenuBar"), limit=6):
            if (get(element, "AXTitle") or "").startswith(title):
                return element
        return None

    def on_screen(self):
        listed = Quartz.CGWindowListCopyWindowInfo(
            Quartz.kCGWindowListOptionOnScreenOnly, Quartz.kCGNullWindowID)
        return sorted(
            (int(w["kCGWindowNumber"]), w.get("kCGWindowName") or "",
             int(w["kCGWindowBounds"]["Width"]), int(w["kCGWindowBounds"]["Height"]))
            for w in listed
            if w["kCGWindowOwnerPID"] == self.process.pid and w["kCGWindowLayer"] == 0)

    def pill(self):
        for window in self.windows():
            if get(window, "AXIdentifier") == "pill":
                caption = self.find(identifier="pill.caption", scope=window)
                return text(caption) if caption else "(no caption)"
        return None


app = App()


def dump(name):
    if not app.process:
        return
    with open(f"{OUT}/tree-{name}.txt", "w") as handle:
        for window in app.windows():
            for element, depth in walk(window):
                handle.write(
                    f"{'  ' * depth}{get(element, 'AXRole')} id={get(element, 'AXIdentifier')} "
                    f"text={text(element)[:120]!r} selected={get(element, 'AXSelected')}\n")


# Keys and mouse

RIGHT_OPTION, DOWN_ARROW, TAB = 61, 125, 48


def post(event):
    Quartz.CGEventPost(Quartz.kCGHIDEventTap, event)


def key(code, down, flags=0):
    event = Quartz.CGEventCreateKeyboardEvent(None, code, down)
    Quartz.CGEventSetFlags(event, flags)
    post(event)


def stroke(code):
    key(code, True)
    time.sleep(0.03)
    key(code, False)


def command(letter):
    code = {"z": 6}[letter]
    key(code, True, Quartz.kCGEventFlagMaskCommand)
    time.sleep(0.03)
    key(code, False, Quartz.kCGEventFlagMaskCommand)


def tap_talk_key():
    key(RIGHT_OPTION, True, Quartz.kCGEventFlagMaskAlternate | 0x40)
    time.sleep(0.08)
    key(RIGHT_OPTION, False)


def click(x, y):
    for kind in (
        Quartz.kCGEventMouseMoved, Quartz.kCGEventLeftMouseDown, Quartz.kCGEventLeftMouseUp
    ):
        post(Quartz.CGEventCreateMouseEvent(None, kind, (x, y), Quartz.kCGMouseButtonLeft))
        time.sleep(0.05)


def refuse_prompt():
    """Presses Don't Allow in a permission prompt of the system, never Allow."""
    listed = Quartz.CGWindowListCopyWindowInfo(
        Quartz.kCGWindowListOptionOnScreenOnly, Quartz.kCGNullWindowID)
    for window in listed:
        if window["kCGWindowOwnerPID"] == app.process.pid or window["kCGWindowLayer"] == 0:
            continue
        element = AX.AXUIElementCreateApplication(window["kCGWindowOwnerPID"])
        for found, _ in walk(element, limit=12):
            if get(found, "AXRole") == "AXButton" and re.fullmatch(
                    "Don.t Allow", get(found, "AXTitle") or ""):
                press(found)
                return window.get("kCGWindowOwnerName")
    return None


# Microphones: public aggregate devices over a loopback driver come and go like a USB one

SYSTEM = 1
FIRST, SECOND = "BlackHole2ch_UID", "BlackHole16ch_UID"
DESK, TRAVEL = "handson-desk", "handson-travel"
NAMES = {DESK: "Desk Microphone", TRAVEL: "Travel Microphone"}


def address(selector):
    return CA.AudioObjectPropertyAddress(selector, CA.kAudioObjectPropertyScopeGlobal, 0)


def number(device_id, selector):
    try:
        error, _, data = CA.AudioObjectGetPropertyData(
            device_id, address(selector), 0, b"", 4, None)
        return int.from_bytes(bytes(data)[:4], sys.byteorder) if error == 0 else None
    except Exception:
        return None


def put(device_id, selector, data):
    return CA.AudioObjectSetPropertyData(device_id, address(selector), 0, b"", len(data), data)


CORE = ctypes.CDLL("/System/Library/Frameworks/CoreAudio.framework/CoreAudio")
CF = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
CF.CFStringCreateWithCString.restype = ctypes.c_void_p
CF.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]


def device(uid):
    """The device with this uid, or 0."""
    name = ctypes.c_void_p(CF.CFStringCreateWithCString(None, uid.encode(), 0x08000100))
    where = (ctypes.c_uint32 * 3)(
        int.from_bytes(b"uidd", "big"), int.from_bytes(b"glob", "big"), 0)
    found, size = ctypes.c_uint32(0), ctypes.c_uint32(4)
    CORE.AudioObjectGetPropertyData(
        SYSTEM, where, 8, ctypes.byref(name), ctypes.byref(size), ctypes.byref(found))
    return found.value


def plug(*uids):
    for uid in uids:
        if device(uid):
            continue
        error, made = CA.AudioHardwareCreateAggregateDevice(
            {"uid": uid, "name": NAMES[uid], "private": 0, "stacked": 0, "master": FIRST,
             "subdevices": [{"uid": FIRST}]}, None)
        say(f"plug in {NAMES[uid]} -> {error}, device {made}")
        assert error == 0, f"{NAMES[uid]} could not be made: {error}"
        time.sleep(1.5)


def unplug(uid):
    if not device(uid):
        return
    error = CA.AudioHardwareDestroyAggregateDevice(device(uid))
    say(f"UNPLUG {NAMES[uid]} -> {error}")
    assert error == 0, f"{NAMES[uid]} could not be removed: {error}"


# Settings, written before a launch


def settings(**changed):
    values = {
        "hotkey": {"modifierKeys": ["rightOption"]}, "mutesOtherAudio": False,
        "otherAppsMay": ["hearFiles"], "microphonePriority": [DESK, TRAVEL]}
    values.update(changed)
    xml = plistlib.dumps(values).decode()
    xml = re.search(r"<dict>.*</dict>", xml, re.S).group(0)
    sh("defaults", "write", BUNDLE_ID, "awaaz.settings", xml, check=True)


# Speech, and the text box it lands in

SPOKEN = {
    "before": "The garden report is ready for review.",
    "after": "Please bring the yellow umbrella tomorrow morning.",
    "plain": "This is a normal sentence about a wooden table.",
}


def make_speech():
    for name, line in SPOKEN.items():
        sh("say", "-r", "165", "-o", f"{OUT}/{name}.wav", "--data-format=LEI16@16000", line,
           check=True)


def speak(name):
    say(f"speak {name}: {SPOKEN[name]}")
    sh("afplay", f"{OUT}/{name}.wav", timeout=30)


def heard(name, content):
    wanted = [w for w in re.findall(r"[a-z]+", SPOKEN[name].lower()) if len(w) > 4]
    return sum(w in content.lower() for w in wanted) >= len(wanted) - 1


class Editor:
    count = 0

    def fresh(self):
        Editor.count += 1
        self.name = f"note-{Editor.count}"
        path = f"{OUT}/{self.name}.txt"
        open(path, "w").close()
        sh("open", "-a", "TextEdit", path)
        self.area = wait("TextEdit's text", self.find, 30)
        x, y, w, _ = frame(self.area)
        click(x + w / 2, y + 30)
        time.sleep(1)

    def find(self):
        running = AppKit.NSRunningApplication.runningApplicationsWithBundleIdentifier_(
            "com.apple.TextEdit")
        if not running:
            return None
        root = AX.AXUIElementCreateApplication(running[0].processIdentifier())
        for window in get(root, "AXWindows") or []:
            if (get(window, "AXTitle") or "").startswith(self.name):
                areas = (e for e, _ in walk(window) if get(e, "AXRole") == "AXTextArea")
                return next(areas, None)
        return None

    def content(self):
        return get(self.area, "AXValue") or ""


editor = Editor()


class Watch:
    """Every caption the pill shows, with its time."""

    def __enter__(self):
        self.seen, self.on = [], True
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()
        return self

    def run(self):
        last = object()
        while self.on:
            now = app.pill()
            if now != last:
                self.seen.append((round(time.time() - START, 1), now))
                last = now
            time.sleep(0.15)

    def __exit__(self, *_):
        self.on = False
        self.thread.join(5)
        say(f"pill: {self.seen}")

    def captions(self):
        return [caption for _, caption in self.seen if caption]


def begin():
    tap_talk_key()
    wait("the pill", app.pill, 15)
    time.sleep(1.5)


def landed(timeout=180):
    return wait("text in TextEdit", editor.content, timeout)


def newest_take():
    app.page("takes")
    return texts(app.need(15, identifier="takes.row"))


# A proxy between the app and the real servers, which can drop or refuse connections


class Proxy(threading.Thread):
    drop_hosts = ("github.com", "githubusercontent.com")

    def __init__(self):
        super().__init__(daemon=True)
        self.drop_after, self.refuse, self.dropped, self.log = None, (), 0, []
        self.socket = socket.create_server(("127.0.0.1", 8899))

    def run(self):
        while True:
            client, _ = self.socket.accept()
            threading.Thread(target=self.serve, args=(client,), daemon=True).start()

    def serve(self, client):
        upstream = None
        try:
            head = b""
            while b"\r\n\r\n" not in head:
                piece = client.recv(4096)
                if not piece:
                    return
                head += piece
            host, _, port = head.split()[1].decode().rpartition(":")
            if host.endswith(self.refuse):
                self.log.append(f"refused {host}")
                return
            upstream = socket.create_connection((host, int(port)), 30)
            upstream.settimeout(None)
            client.sendall(b"HTTP/1.1 200 OK\r\n\r\n")
            threading.Thread(target=self.pump, args=(client, upstream), daemon=True).start()
            limit = self.drop_after if host.endswith(self.drop_hosts) else None
            passed = self.pump(upstream, client, limit)
            if limit and passed >= limit:
                self.dropped += 1
            if passed > 1_000_000:
                self.log.append(f"{host} {passed} bytes, {self.dropped} dropped so far")
        except OSError as problem:
            self.log.append(f"proxy: {problem}")
        finally:
            for end in (client, upstream):
                if end:
                    try:
                        end.shutdown(socket.SHUT_RDWR)
                    except OSError:
                        pass
                    end.close()

    @staticmethod
    def pump(source, sink, limit=None):
        passed = 0
        try:
            while limit is None or passed < limit:
                piece = source.recv(65536)
                if not piece:
                    break
                sink.sendall(piece)
                passed += len(piece)
        except OSError:
            pass
        return passed


proxy = Proxy()


def network_service():
    route = sh("route", "-n", "get", "default")
    port = re.search(r"interface: (\S+)", route).group(1)
    order = sh("networksetup", "-listnetworkserviceorder")
    return re.search(rf"\(\d+\) (.+)\n\(Hardware Port: .*Device: {port}\)", order).group(1)


def use_proxy(on):
    if on:
        sh("sudo", "networksetup", "-setsecurewebproxy", SERVICE, "127.0.0.1", "8899", check=True)
    else:
        sh("sudo", "networksetup", "-setsecurewebproxystate", SERVICE, "off")


HOSTS = (
    "mesu.apple.com", "gdmf.apple.com", "updates.cdn-apple.com", "updates-http.cdn-apple.com",
    "swcdn.apple.com", "gs.apple.com", "configuration.apple.com")


def block_apple(on):
    proxy.refuse = ("apple.com", "cdn-apple.com", "aaplimg.com") if on else ()
    if on:
        lines = "".join(f"127.0.0.1 {h}\n::1 {h}\n" for h in HOSTS)
        subprocess.run(
            ["sudo", "tee", "-a", "/etc/hosts"], input=lines, text=True,
            stdout=subprocess.DEVNULL)
    else:
        sh("sudo", "sed", "-i", "", "/apple\\.com$/d", "/etc/hosts")
    sh("sudo", "dscacheutil", "-flushcache")
    sh("sudo", "killall", "-HUP", "mDNSResponder")


# What the runner has

say(sh("sw_vers"))
say(sh("system_profiler", "SPAudioDataType", timeout=60))
make_speech()
proxy.start()
SERVICE = network_service()
LOOPBACK = device(FIRST)
say(f"network service {SERVICE}, loopback device {LOOPBACK}, second {device(SECOND)}")
if LOOPBACK:
    plug(DESK, TRAVEL)
    chosen = put(
        SYSTEM, CA.kAudioHardwarePropertyDefaultOutputDevice,
        LOOPBACK.to_bytes(4, sys.byteorder))
    say(f"speech plays into the loopback -> {chosen}")
settings()
with open(f"{OUT}/words.json", "w") as handle:
    json.dump({
        "words": [], "snippets": [],
        "replacements": [
            {"spoken": f"sample phrase {n:03d}", "written": f"Sample {n:03d}"}
            for n in range(1, 131)]}, handle)
say(sh(EXE, "--import-vocabulary", f"{OUT}/words.json", timeout=60))


def needs_loopback():
    if not LOOPBACK:
        raise RuntimeError("no loopback microphone on this Mac")


@check("70 Show in Dock leaves a closed setup window closed")
def dock(note):
    app.launch()
    wait("the setup window", app.windows, 30)
    time.sleep(3)
    shot("setup-window")
    note(f"first launch shows: {app.on_screen()}")
    press(get(app.windows()[0], "AXCloseButton"))
    wait("the setup window to close", lambda: not app.on_screen(), 10)
    app.open_main()
    app.tab("general")
    before = app.on_screen()
    for turn in ("switched", "switched back"):
        app.press(identifier="settings.general.showInDock")
        time.sleep(3)
        now = app.on_screen()
        note(f"Show in Dock {turn}: windows {now}")
        shot(f"dock-{turn.replace(' ', '-')}")
        assert [w[0] for w in now] == [w[0] for w in before], f"{before} became {now}"


@check("77 one start finishes the model download over a connection that keeps dropping")
def download(note):
    app.end()
    # The first launch may have downloaded the model already, so this starts from none
    for root, folders, files in list(os.walk(SUPPORT)):
        for name in folders + files:
            if name.startswith("parakeet-unified-en"):
                say(f"removed {name}")
                sh("rm", "-rf", os.path.join(root, name))
    proxy.drop_after = 13_800_000
    use_proxy(True)
    app.launch()
    app.tab("models")
    shot("download-before")
    if app.find(identifier="settings.models.english.download"):
        app.press(identifier="settings.models.english.download")
    begun, shown, taken = time.time(), "", set()
    while "Ready" not in shown:
        row = app.find(identifier="settings.models.english")
        shown = texts(row) if row else ""
        assert not app.find(identifier="settings.models.english.retry"), (
            f"Retry showed after {proxy.dropped} drops: {shown}")
        assert time.time() - begun < 900, f"not ready after 900 s: {shown}"
        for mark in (5, 25):
            if proxy.dropped >= mark and mark not in taken:
                taken.add(mark)
                shot(f"download-after-{mark}-drops")
        time.sleep(1)
    note(f"ready {time.time() - begun:.0f} s after one start, {proxy.dropped} connections dropped")
    assert proxy.dropped >= 10, "too few drops to say anything"


proxy.drop_after = None


@check("79 a failed speech download says so, and Retry works")
def speech(note):
    app.end()
    use_proxy(True)
    block_apple(True)
    try:
        settings(locale={"identifier": "fr_FR"})
        app.launch()
        app.tab("models")
        button = {"identifier": "settings.models.install"}
        time.sleep(20)
        shot("speech-language")
        if not app.find(**button):
            note(f"no Install button for French: {texts(app.main())[-400:]}")
            return "COULD NOT RUN"
        shot("speech-before")
        app.press(**button)
        failed = wait(
            "the failure message",
            lambda: app.find(containing="The download did not finish"), 300, 1)
        label = text(app.need(**button))
        note(f"shows {text(failed)!r} and the button {label!r}")
        shot("speech-failed")
        assert label == "Retry", label
    finally:
        block_apple(False)
        use_proxy(False)
    app.press(**button)
    time.sleep(1)
    shot("speech-retrying")
    wait("Installed after Retry",
         lambda: app.find(containing="Installed", role="AXStaticText"), 420, 1)
    note("Retry with the network back: Installed")
    shot("speech-installed")


use_proxy(False)
with open(f"{OUT}/proxy.log", "w") as handle:
    handle.write("\n".join(proxy.log))


@check("79 an unplugged ranked microphone keeps its name")
def names(note):
    needs_loopback()
    app.end()
    settings()
    plug(DESK, TRAVEL)
    app.launch()
    app.tab("microphone")
    app.need(containing=NAMES[DESK])
    shot("microphones-connected")
    unplug(DESK)
    wait("Not connected", lambda: app.find(containing="Not connected"), 10)
    shot("microphones-unplugged")
    for moment in ("right away", "after a restart"):
        assert app.find(containing=NAMES[DESK]), f"the name is gone {moment}"
        assert not app.find(containing=DESK), f"the identifier shows {moment}"
        note(f"{NAMES[DESK]}, Not connected, {moment}")
        if moment == "right away":
            app.end()
            app.launch()
            app.tab("microphone")
            app.need(containing="Not connected")
    plug(DESK)


@check("70 the down arrow keeps the selected Dictionary row on screen")
def arrows(note):
    app.page("dictionary")
    main = app.main()
    x, y, w, h = frame(app.need(prefix="dictionary", containing="sample phrase"))
    click(x + w / 3, y + h / 2)
    time.sleep(1)

    def selected():
        return next((
            e for e, _ in walk(main)
            if get(e, "AXSelected") and ".row" in (get(e, "AXIdentifier") or "")), None)

    first = selected()
    start = texts(first) if first else None
    note(f"clicked row: {start!r}")
    for _ in range(8):
        stroke(DOWN_ARROW)
        time.sleep(0.4)
        now = selected()
        if now and texts(now) != start:
            break
        stroke(TAB)
        time.sleep(0.4)
    for _ in range(45):
        stroke(DOWN_ARROW)
        time.sleep(0.05)
    time.sleep(1)
    last = selected()
    assert last, "no selected row is on screen after the arrows"
    place, window = frame(last), frame(main)
    note(f"after about 46 presses: {texts(last)!r} at {place}, window {window}")
    assert texts(last) != start, "the arrows did not move the selection"
    assert window[1] <= place[1] and place[1] + place[3] <= window[1] + window[3] + 1, (
        "the selected row is outside the window")


@check("dictation works on this Mac")
def plain(note):
    needs_loopback()
    editor.fresh()
    with Watch() as watch:
        begin()
        shot("plain-listening")
        speak("plain")
        time.sleep(0.8)
        tap_talk_key()
        ended = time.time()
        got = landed()
        note(f"typed {time.time() - ended:.1f} s after the key: {got!r}")
        time.sleep(1.5)
    note(f"pill: {watch.captions()}")
    assert heard("plain", got), "the words are wrong"


def interrupted(note, between, goes_on=True):
    """One take: a sentence, what happens to the microphone, and a second sentence."""
    needs_loopback()
    editor.fresh()
    with Watch() as watch:
        begin()
        speak("before")
        between()
        if goes_on:
            speak("after")
            shot("interrupted-second-sentence")
            time.sleep(0.8)
            tap_talk_key()
        got = landed()
        shot("interrupted-landed")
        time.sleep(3)
    note(f"typed: {got!r}")
    note(f"pill: {watch.captions()}")
    assert heard("before", got), "the words before are missing"
    assert not goes_on or heard("after", got), "the words after are missing"
    return watch.captions()


@check("72 the microphone is taken away mid-take and the next one carries on")
def loss(note):
    needs_loopback()
    plug(DESK, TRAVEL)

    def pull():
        unplug(DESK)
        time.sleep(2.5)
        shot("loss-carries-on")

    interrupted(note, pull)
    saved = newest_take()
    note(f"newest take in Takes: {saved[:300]!r}")
    assert heard("before", saved) and heard("after", saved), "the saved take lacks words"


@check("72 the next take works on the microphone plugged back in")
def again(note):
    needs_loopback()
    plug(DESK)
    interrupted(note, lambda: time.sleep(1))


@check("78 a sample rate change mid-take loses nothing said around it")
def rate(note):
    def change():
        for value in (44100.0, 48000.0):
            error = put(
                LOOPBACK, CA.kAudioDevicePropertyNominalSampleRate, struct.pack("d", value))
            say(f"rate {value} -> {error}")
            time.sleep(2)

    missed = {"no change": [], "rate change": []}
    for turn in range(10):
        kind = "rate change" if turn % 2 else "no change"
        note(f"{turn + 1}, {kind}:")
        try:
            interrupted(note, change if turn % 2 else lambda: time.sleep(4))
        except AssertionError as error:
            missed[kind].append(f"{turn + 1}: {error}")
    note(f"missed: {missed}")
    assert not missed["rate change"], "words were missed in takes with a rate change"


def relaunch(**changed):
    app.end()
    settings(**changed)
    app.launch()
    app.open_main()
    time.sleep(20)


@check("72 with no microphone left, the words are typed and the pill says why")
def none_left(note):
    needs_loopback()
    unplug(TRAVEL)
    plug(DESK)
    relaunch(microphonePriority=[DESK])
    kind = CA.kAudioDeviceTransportTypeBuiltIn
    built_in = [
        d for d in range(2, 600) if number(d, CA.kAudioDevicePropertyTransportType) == kind]
    hog = CA.kAudioDevicePropertyHogMode
    for each in built_in:
        error = put(each, hog, os.getpid().to_bytes(4, sys.byteorder))
        note(f"built-in {each} taken by another program -> {error}, holder {number(each, hog)}")
    try:
        captions = interrupted(note, lambda: unplug(DESK), goes_on=False)
        assert any("went away" in c for c in captions), "the pill does not say why"
    finally:
        for each in built_in:
            put(each, hog, (0xFFFFFFFF).to_bytes(4, sys.byteorder))
        plug(DESK, TRAVEL)


@check("78 a next microphone that does not open in time is passed over for the one after it")
def hangs(note):
    needs_loopback()
    plug(DESK, TRAVEL)
    kind = CA.kAudioDeviceTransportTypeBuiltIn
    inputs = CA.kAudioHardwarePropertyDefaultInputDevice
    built_in = number(SYSTEM, inputs)
    assert number(built_in, CA.kAudioDevicePropertyTransportType) == kind, "no built-in input"
    hog = CA.kAudioDevicePropertyHogMode
    held = [d for d in range(2, 600) if number(d, CA.kAudioDevicePropertyTransportType) == kind]

    def hold(on):
        for each in held:
            if (number(each, hog) == os.getpid()) != on:
                put(each, hog, os.getpid().to_bytes(4, sys.byteorder))
        holders = [number(each, hog) for each in held]
        say(f"built-in devices held by {holders}")
        assert all((h == os.getpid()) == on for h in holders), f"hold {on} gave {holders}"

    missed = []
    try:
        for pause in (8, 16, 8):
            hold(False)
            plug(DESK)
            relaunch(microphonePriority=[DESK, "Apple Virtual Sound Device", TRAVEL])
            app.tab("microphone")
            shot(f"hangs-order-{pause}")
            hold(True)
            path = f"{OUT}/witness-{len(missed)}-{pause}.wav"
            witness = subprocess.Popen(
                ["ffmpeg", "-loglevel", "error", "-y", "-f", "avfoundation", "-i",
                 ":BlackHole 2ch", "-ac", "1", "-ar", "16000", path],
                stdin=subprocess.PIPE, stderr=open(f"{path}.log", "w"))
            time.sleep(2)

            def pull():
                unplug(DESK)
                time.sleep(pause)

            note(f"second sentence {pause} s after the loss:")
            wrong = None
            try:
                captions = interrupted(note, pull)
                if not any("not heard" in c for c in captions):
                    wrong = "the pill does not say words were missed"
            except AssertionError as error:
                wrong = str(error)
            witness.communicate(b"q", timeout=20)
            missed.append(wrong)
            note(f"another program recorded: {sh(COMMAND, 'transcribe', path).strip()!r}")
    finally:
        hold(False)
        plug(DESK, TRAVEL)
    assert not any(missed), str(missed)


@check("74 a dictation right after cancelling a two-hour file is not held up")
def cancel(note):
    needs_loopback()
    relaunch()
    with wave.open(f"{OUT}/before.wav") as source:
        shape, piece = source.getparams(), source.readframes(source.getnframes())
    path = os.environ["RUNNER_TEMP"] + "/two-hours.wav"
    with wave.open(path, "wb") as sink:
        sink.setparams(shape)
        sink.writeframes(piece * (7100 * 16000 * 2 // len(piece)))

    def dictate():
        editor.fresh()
        begin()
        speak("plain")
        time.sleep(0.8)
        tap_talk_key()
        ended = time.time()
        return landed(240), time.time() - ended

    idle, idle_time = dictate()
    note(f"with nothing else going on: {idle!r}, {idle_time:.1f} s after the key")
    output = open(f"{OUT}/transcribe.log", "w")
    request = subprocess.Popen([COMMAND, "transcribe", path], stdout=output, stderr=output)
    time.sleep(40)
    if request.poll() is not None:
        raise RuntimeError(f"the file request ended by itself with {request.returncode}")
    begun = time.time()
    request.send_signal(signal.SIGINT)
    code = request.wait(30)
    note(f"Control-C answered in {time.time() - begun:.2f} s with {code}")
    got, took = dictate()
    note(f"right after the cancel: {got!r}, {took:.1f} s after the key")
    os.remove(path)
    assert heard("plain", got), "the words are wrong"
    assert took < idle_time + 3, "the dictation was held up"


@check("70 a failed undo of a deleted meeting says so and can be tried again")
def undo(note):
    needs_loopback()
    app.page("meetings")
    app.press(identifier="meetings.record")
    # The call's own sound needs a grant; it is refused, and the meeting goes on without it
    refused = wait("the system audio prompt", refuse_prompt, 60, 1)
    note(f"system audio refused in the prompt of {refused}")
    wait("the recording to start", lambda: app.find(identifier="meetings.row"), 150, 1)
    time.sleep(5)
    shot("meeting-recording")
    speak("before")
    speak("after")
    time.sleep(12)
    app.press(identifier="meetings.record")
    wait("the meeting to settle", lambda: "Recording" not in texts(
        app.need(identifier="meetings.row")), 180, 1)
    time.sleep(8)
    note(f"recorded: {texts(app.need(identifier='meetings.row'))!r}")
    app.front()
    app.press(identifier="meetings.row")
    app.press(identifier="meetings.delete", timeout=60)
    wait("the meeting to go", lambda: app.find(identifier="meetings.empty"), 15)
    app.front()
    shot("meeting-deleted")
    store = next(
        os.path.join(root, name) for root, _, files in os.walk(SUPPORT)
        for name in files if name == "awaaz.sqlite")
    # SQLite's own write locks, in either journal mode, taken by another program
    held = []
    for path, offset in ((store, 0x40000001), (store + "-shm", 120)):
        if os.path.exists(path):
            handle = open(path, "r+b")
            fcntl.lockf(handle, fcntl.LOCK_EX | fcntl.LOCK_NB, 1, offset)
            held.append(handle)
    try:
        command("z")
        said = wait("the message", lambda: app.find(containing="could not be put back"), 30)
        note(f"with the store held by another program: {text(said)!r}")
        shot("undo-failed")
    finally:
        for handle in held:
            handle.close()
    time.sleep(1)
    command("z")
    wait("the meeting back", lambda: app.find(identifier="meetings.row")
         or app.find(identifier="meetings.title"), 15)
    note("Undo again with the store free: the meeting is back")
    time.sleep(1)
    shot("undo-worked")


app.end()
for uid in (DESK, TRAVEL):
    unplug(uid)
report()
sys.exit(any(r["verdict"] == "FAIL" for r in RESULTS))
