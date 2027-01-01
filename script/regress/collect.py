#!/usr/bin/env -S python3 -I
# ADR 0013 D458
"""Uses two builds of Awaaz on one of GitHub's Macs as a person does, and writes down everything it sees, for
script/regress/report.py to compare. `base` is the app before a change and `head` the app after it.

    collect.py build SIDE CHECKOUT WORK           builds CHECKOUT's app into WORK/apps/SIDE
    collect.py reuse CHECKOUT WORK                takes base's build for head too, when the change leaves the app alone
    collect.py run WORK OUT [--parts a,b]         needs both sides built; fills OUT

The parts, in order:
  walk     each app from its first launch: setup with a real model download, dictation by a real key into TextEdit, every
           page and settings tab, a meeting, a quit, a crash. Then `head` opens the folder `base` left, as an update does.
  screens  every page of the app with made-up data, light and dark, at two window sizes. `base` is drawn twice, so what
           differs between two pictures of the same app is known to be noise.
  speed    launches, page changes, the pill after a press, the words after a release, scrolling, memory and idle work,
           the two apps by turns.
  words    the same recordings through both apps' speech engine.

WHAT IS NOT THE PERSON'S OWN APP. Both apps are signed with a certificate made for the run, and the Accessibility switch is
written into the Mac's own list; the dialogs of macOS are answered with the pointer. On a Mac with no Secure Enclave the
key of the history is kept in a file: one call in StoreOpener.swift is changed in both apps alike before the build, and
results.json says so.
The microphone is a virtual device that hears what the Mac plays.
"""
import argparse
import contextlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
HOME = Path.home()
PROGRAM = "Awaaz E2E"
BUNDLE = "com.razah.awaaz.dev"
SCRIPTED = "com.razah.awaaz.e2e.dev"
EDITOR = "com.apple.TextEdit"
STAGE = "com.razah.awaaz.regress.stage"
INSTALLED = HOME / "Applications" / "Awaaz Dev.app"
DATA = HOME / "Library/Application Support/Awaaz Dev"
CUSTODY = ("Sources/Awaaz/App/StoreOpener.swift", "EnclaveKeyCustody(directory: directory)", "E2EMode.custody(in: directory)")
PARTS = ("walk", "screens", "speed", "words")
PAGES = {"today": "today.headline", "takes": "takes.dayTitle", "meetings": "meetings.recordLine", "dictionary": "dictionary.tab.all",
         "privacy": "privacy.exportAll", "settings": "settings.tab.general"}
TABS = ("general", "keys", "microphone", "models", "dictionary", "meetings", "history")
SCREENS = tuple(f"{name}-{size}" for size in ("standard", "small") for name in (
    *PAGES, *(f"settings-{tab}" for tab in TABS), *(f"dictionary-{tab}" for tab in ("learned", "snippets", "neverLearn", "all")))) + (
    "add-word", "add-word-closed", "delete-everything")
SENTENCES = {
    "review": "Could we move the review to Thursday morning instead?",
    "ferns": "Remember to water the ferns before the weekend.",
    "picnic": "The picnic starts at noon near the lake.",
    "discard": "This sentence should never be typed anywhere.",
    "address": "Please send it to my office address.",
    "invoice": "Please ask Marisol about the invoice.",
    "long": "We looked at three options for the summer trip. The first one was a cabin by the river, which is quiet but far from "
            "the station. The second one was a small hotel in the old town, close to the market and the museum. The third one was a "
            "house near the beach with a garden, and everybody liked the garden. We agreed to ask for the price of the house and "
            "to decide on Friday after lunch.",
    "numbers": "The meeting is on March 14th at 3:30 PM, and the budget is $2,500.",
    "names": "Tell Jonathan that the train to Edinburgh leaves from platform nine.",
    "fillers": "So, um, I think we should, uh, start with the kitchen.",
}


class Failed(Exception):
    pass


def run(*command, check=True, timeout=600, **more):
    done = subprocess.run([str(word) for word in command], text=True, capture_output=True, timeout=timeout, **more)
    if check and done.returncode:
        raise Failed(f"{command[0]} left with {done.returncode}: {(done.stderr or done.stdout).strip()[-600:]}")
    return done.stdout


def say(text):
    print(text, flush=True)


TURNS = []


def crashes():
    """The crash reports of the app but for the one the walk asks for, each with the app that was in use at the time."""
    time.sleep(5)
    found = []
    for file in sorted((HOME / "Library/Logs/DiagnosticReports").glob("Awaaz*.ips")):
        try:
            report = json.loads(file.read_text().split("\n", 1)[1])
        except (ValueError, IndexError):
            found.append({"side": "head", "file": file.name, "exception": "a report that cannot be read", "at": [], "top": []})
            continue
        if (report.get("termination") or {}).get("byProc", "").lower().startswith("python"):
            continue
        when = datetime.strptime(report["captureTime"][:19] + report["captureTime"][-6:], "%Y-%m-%d %H:%M:%S %z").timestamp()
        sides = [side for began, side in TURNS if began <= when]
        frames = report["threads"][report["faultingThread"]]["frames"] if "faultingThread" in report else []
        images = report.get("usedImages", [])
        own = [frame.get("symbol", f"+{frame.get('imageOffset', 0)}") for frame in frames
               if "awaaz" in images[frame["imageIndex"]].get("name", "").lower()] if images else []
        found.append({"side": sides[-1] if sides else "base", "file": file.name, "exception": report.get("exception", {}).get("signal", ""),
                      "at": own[:6], "top": [frame["symbol"] for frame in frames if "symbol" in frame][:6]})
    return found


class Hand:
    """The running hand.swift: `hand(do=...)` asks and gives the answer, or raises Failed with its reason."""

    def __init__(self, program):
        self.process = subprocess.Popen([str(program)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)

    def __call__(self, do, **request):
        self.process.stdin.write(json.dumps({"do": do, **request}) + "\n")
        self.process.stdin.flush()
        line = self.process.stdout.readline()
        if not line:
            raise Failed(f"the hand is gone after {do}")
        answer = json.loads(line)
        if not answer["ok"]:
            raise Failed(answer["why"])
        return answer

    def close(self):
        self.process.stdin.close()
        self.process.wait(timeout=10)


def has_enclave(work):
    hand = Hand(tool(work, "hand"))
    try:
        return hand("enclave")["enclave"]
    finally:
        hand.close()


def tool(work, name):
    program = work / "tools" / name
    if not program.exists():
        program.parent.mkdir(parents=True, exist_ok=True)
        run("xcrun", "swiftc", "-O", "-swift-version", "5", HERE / f"{name}.swift", "-o", program)
    return program


def with_file_key(checkout):
    """Has the app keep its key in a file, as its own end-to-end launch does, and fails when that call has moved."""
    path, old, new = CUSTODY
    source = checkout / path
    text = source.read_text()
    if new in text:
        return
    if text.count(old) != 1:
        raise Failed(f"{path} has {text.count(old)} of {old}, not 1: say in collect.py where the app takes its key now")
    source.write_text(text.replace(old, new))


FAULTS = {
    "look": ("Sources/Awaaz/Brand/Brand+Shell.swift", "static let bottom: CGFloat = 22", "static let bottom: CGFloat = 30"),
    "feature": ("Sources/Awaaz/Take/TakeCoordinator.swift", "    func copyLastTake() {\n",
                "    func copyLastTake() {\n        guard sessions.count > 99 else { return }\n"),
    "words": ("Sources/AwaazWriting/SpokenCleanup.swift", '["um", "uh", "er",', '["um", "er",'),
    "feel": ("Sources/Awaaz/Preview/PreviewPanel.swift", "    private func present() {\n",
             "    private func present() {\n        Thread.sleep(forTimeInterval: 0.15)\n"),
    "hearing": ("Sources/AwaazParakeet/FluidAudio/WholeUnifiedEngine.swift", "from: merged,", "from: Array(merged.dropLast(merged.count > 60 ? 12 : 0)),"),
}


def break_on_purpose(checkout):
    for kind, (path, old, new) in FAULTS.items():
        text = (checkout / path).read_text()
        if text.count(old) != 1:
            raise Failed(f"the {kind} fault finds {text.count(old)} of its text in {path}, not 1: give it another place in collect.py")
        (checkout / path).write_text(text.replace(old, new))


def commit_of(checkout):
    return {"commit": run("git", "-C", checkout, "log", "-1", "--format=%H").strip(),
            "subject": run("git", "-C", checkout, "log", "-1", "--format=%s").strip()}


def reuse(checkout, work):
    """The change leaves the app alone, so the build of the app before serves for both."""
    run("cp", "-cR", work / "apps/base", work / "apps/head")
    note = work / "apps/head/note.json"
    note.write_text(json.dumps({**json.loads(note.read_text()), **commit_of(checkout), "same": True}))
    say("the app is the same in both, so one build serves for both")


def build(side, checkout, work, faults):
    apps = work / "apps" / side
    note = {**commit_of(checkout), "file_key": not has_enclave(work)}
    if faults:
        break_on_purpose(checkout)
        note["faults"] = list(FAULTS)
    if note["file_key"]:
        with_file_key(checkout)
    environment = {**os.environ, "AWAAZ_FLAVOR": "e2e", "AWAAZ_NO_MODELS": "1", "AWAAZ_CONFIG": "release", "AWAAZ_SIGN_IDENTITY": "-",
                   "AWAAZ_SCRATCH_PATH": str(work / "build"), "AWAAZ_DIST_DIR": str(apps)}
    began = time.monotonic()
    with open(work / f"build-{side}.log", "w") as log:
        code = subprocess.call([str(checkout / "script/build.sh")], cwd=checkout, env=environment, stdout=log, stderr=log)
    if code:
        say((work / f"build-{side}.log").read_text()[-6000:])
        raise Failed(f"{side} did not build")
    note["build_s"] = round(time.monotonic() - began, 1)
    same_commit(apps / "Awaaz E2E.app", work)
    everyday(apps / "Awaaz E2E.app", apps / "Awaaz Dev.app", work)
    files = [f for f in (apps / "Awaaz E2E.app").rglob("*") if f.is_file() and not f.is_symlink()]
    note["app_mb"] = round(sum(f.stat().st_size for f in files) / 1048576, 2)
    (apps / "note.json").write_text(json.dumps(note))
    say(f"{side}: {note}")


def everyday(scripted, app, work):
    """The same program under the id of Awaaz Dev, so it starts as a person's app does and not as the scripted one."""
    shutil.rmtree(app, ignore_errors=True)
    run("ditto", scripted, app)
    plist = app / "Contents/Info.plist"
    info = plistlib.loads(plist.read_bytes())
    info.update(CFBundleIdentifier=BUNDLE, CFBundleName="Awaaz Dev", CFBundleDisplayName="Awaaz Dev", AwaazDownloadsModels=True)
    plist.write_bytes(plistlib.dumps(info))
    speakers = Path(os.environ.get("AWAAZ_MODELS_DIR", HOME / "awaaz-models")) / "speaker-diarization"
    if speakers.is_dir():
        run("ditto", speakers, app / "Contents/Resources/Models/speaker-diarization")
    sign(app, BUNDLE, scripted, work)


def sign(app, bundle, like, work):
    entitlements = work / "entitlements.plist"
    entitlements.write_text(run("codesign", "-d", "--entitlements", "-", "--xml", like))
    run("codesign", "--force", "--sign", "-", "--identifier", bundle, "--options", "runtime", "--timestamp=none", "--entitlements",
        entitlements, app)


def make_identity(work):
    """A certificate of this Mac's own. With it a grant given to one of the two apps holds for the other, as it does between two versions."""
    chain, key, cert, pack = (work / f"identity.{end}" for end in ("keychain-db", "key", "crt", "p12"))
    run("openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "30", "-subj", "/CN=Awaaz Regress", "-addext",
        "keyUsage=critical,digitalSignature", "-addext", "extendedKeyUsage=critical,codeSigning", "-keyout", key, "-out", cert)
    run("/usr/bin/openssl", "pkcs12", "-export", "-inkey", key, "-in", cert, "-out", pack, "-passout", "pass:regress")
    chain.unlink(missing_ok=True)
    run("security", "create-keychain", "-p", "regress", chain)
    run("security", "set-keychain-settings", chain)
    run("security", "unlock-keychain", "-p", "regress", chain)
    run("security", "import", pack, "-k", chain, "-P", "regress", "-T", "/usr/bin/codesign")
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", "regress", chain)
    others = re.findall(r'"(.+?)"', run("security", "list-keychains", "-d", "user"))
    run("security", "list-keychains", "-d", "user", "-s", chain, *others)
    run("sudo", "security", "add-trusted-cert", "-d", "-r", "trustRoot", "-p", "codeSign", "-k", "/Library/Keychains/System.keychain", cert)
    for side in ("base", "head"):
        app = work / "apps" / side / "Awaaz Dev.app"
        entitlements = work / "entitlements.plist"
        entitlements.write_text(run("codesign", "-d", "--entitlements", "-", "--xml", app))
        run("codesign", "--force", "--sign", "Awaaz Regress", "--keychain", chain, "--identifier", BUNDLE, "--timestamp=none", "--entitlements",
            entitlements, app)


def same_commit(app, work):
    """The app shows its commit and build number in Settings, and that alone would make every pair of pictures differ."""
    like = work / "like.app"
    shutil.rmtree(like, ignore_errors=True)
    run("ditto", app, like)
    plist = app / "Contents/Info.plist"
    info = plistlib.loads(plist.read_bytes())
    info.update(AwaazCommit="compared", CFBundleVersion="1")
    plist.write_bytes(plistlib.dumps(info))
    sign(app, SCRIPTED, like, work)


class App:
    def __init__(self, side, work, out, hand):
        self.side, self.work, self.out, self.hand = side, work, out, hand
        self.apps = work / "apps" / side
        self.steps, self.facts = [], {}
        self.holds = False
        self.asked = 0
        self.shots = out / "walk" / side
        self.shots.mkdir(parents=True, exist_ok=True)


    def install(self):
        self.stop()
        TURNS.append((time.time(), self.side))
        shutil.rmtree(INSTALLED, ignore_errors=True)
        INSTALLED.parent.mkdir(exist_ok=True)
        run("ditto", self.apps / "Awaaz Dev.app", INSTALLED)
        grant(INSTALLED, self.work)

    def stop(self):
        with contextlib.suppress(Failed):
            self.hand("quit", app=BUNDLE)
            self.hand("wait", app=BUNDLE, ended=True, seconds=10)
        subprocess.run(["pkill", "-f", "Awaaz Dev.app/Contents/Helpers"], check=False)
        subprocess.run(["pkill", "-9", "-f", "Awaaz Dev.app/Contents/MacOS"], check=False)
        time.sleep(0.5)

    def is_asked(self, seconds):
        until = time.monotonic() + seconds
        while time.monotonic() < until:
            if any(one["owner"] == "UserNotificationCenter" for one in self.hand("windows")["windows"]):
                return True
            time.sleep(0.3)
        return False

    def allow(self, seconds=20):
        """Presses Allow in the dialog macOS shows, the right one of its two buttons."""
        until = time.monotonic() + seconds
        while time.monotonic() < until:
            asked = [one for one in self.hand("windows")["windows"] if one["owner"] == "UserNotificationCenter" and one["box"][3] > 150]
            if asked:
                x, y, width, height = asked[0]["box"]
                time.sleep(1)
                self.look(f"asked-{self.asked}")
                self.asked += 1
                self.hand("click_at", x=x + width * 0.73, y=y + height - 30)
                time.sleep(1.5)
                if asked[0]["id"] not in [one["id"] for one in self.hand("windows")["windows"]]:
                    return
            time.sleep(0.3)
        raise Failed("no dialog of macOS went away with Allow" if self.asked else "macOS asked nothing")

    def launch(self, *arguments):
        return self.hand("time", act={"do": "launch", "arguments": [str(INSTALLED), "--args", "-ApplePersistenceIgnoreState", "YES", *arguments]},
                         until={"app": BUNDLE, "part": "item", "role": "AXMenuBarItem", "seconds": 40, "every_ms": 5})["ms"]

    def wait(self, seconds=10, **what):
        return self.hand("wait", **{"app": BUNDLE, **what}, seconds=seconds)["ms"]

    def there(self, seconds=0.3, **what):
        try:
            self.wait(seconds, **what)
            return True
        except Failed:
            return False

    def click(self, **what):
        self.hand("wait", **{"app": BUNDLE, **what}, seconds=what.pop("within", 10))
        self.hand("click", **{"app": BUNDLE, **what})

    def tap(self, key, hold=40.0):
        self.hand("tap", key=key, hold=hold)

    def front(self, app=BUNDLE):
        self.hand("front", app=app)
        time.sleep(0.4)

    def menu(self, title=None, has=None):
        """Opens the menu bar item with the pointer, and chooses from it when told what. It gives what the menu says."""
        def is_open():
            return any(one["box"][3] > 5 for one in self.hand("find", app=BUNDLE, part="item", role="AXMenuItem")["found"])
        for tries in range(1, 5):
            self.click(part="item", role="AXMenuBarItem")
            until = time.monotonic() + 3
            while not (opened := is_open()) and time.monotonic() < until:
                time.sleep(0.15)
            if opened:
                items = [text for one in self.hand("find", app=BUNDLE, part="item", role="AXMenuItem")["found"] for text in one["texts"][:1]]
                try:
                    if title or has:
                        self.click(part="item", role="AXMenuItem", **({"text": title} if title else {"has": has}))
                    else:
                        self.tap("escape")
                except Failed as error:
                    if "no place on the screen" not in str(error):
                        raise
                    say(f"    the menu closed again before the choice: {error}")
                else:
                    if tries > 1:
                        say(f"    the menu opened at click {tries}")
                    time.sleep(0.5)
                    return items
            self.look(f"menu-closed-{len(self.steps)}-{tries}")
            mine = self.hand("pid", app=BUNDLE)["pid"]
            place = [one["box"] for one in self.hand("find", app=BUNDLE, part="item", role="AXMenuBarItem")["found"]]
            say(f"    click {tries} at {place} left no menu; windows {[(one['layer'], one['box']) for one in self.hand('windows')['windows'] if one['pid'] == mine]}")
            self.tap("escape")
            time.sleep(1)
        raise Failed("the menu did not open in four clicks")

    def page(self, name):
        if not self.there(role="AXWindow", id="main") and not self.there(id=f"sidebar.{name}"):
            self.menu("Takes...")
        self.front()
        self.click(id=f"sidebar.{name}")
        time.sleep(0.6)

    def tab(self, name):
        self.page("settings")
        self.click(id=f"settings.tab.{name}")
        time.sleep(0.5)

    def switch(self, id, on):
        """Turns a settings switch with the pointer, and sees that it turned."""
        def state():
            found = self.hand("find", app=BUNDLE, id=id, control=True)["found"]
            boxes = [one for one in found if one["role"] in ("AXCheckBox", "AXSwitch")]
            if not boxes:
                raise Failed(f"{id} is no switch")
            return any(text in ("=1", "1") for text in boxes[0]["texts"])
        if state() != on:
            self.click(id=id, control=True)
            time.sleep(0.5)
        if state() != on:
            raise Failed(f"{id} did not turn {'on' if on else 'off'}")


    def fact(self, name, value):
        self.facts[name] = value

    def look(self, name):
        run("screencapture", "-x", "-m", self.shots / f"{name}.png", check=False)

    def tree(self, name):
        """What the app's windows say, one line a thing, in the order of the window."""
        with contextlib.suppress(Failed):
            tree = self.hand("tree", app=BUNDLE)["tree"]
            lines = [f"{'  ' * min(one['depth'], 12)}{one['role']} {one['id']} {' | '.join(one['texts'])}{'' if one.get('enabled', True) else ' (off)'}"
                     for one in tree if one["texts"] or one["id"]]
            (self.shots / f"{name}.txt").write_text("\n".join(lines) + "\n")

    @contextlib.contextmanager
    def step(self, name, title, sees=False):
        began = time.monotonic()
        why = None
        try:
            yield
        except (Failed, subprocess.SubprocessError, OSError, ValueError, KeyError, IndexError, NameError) as error:
            why = f"{error}"[:500] or type(error).__name__
        self.look(name)
        if sees or why:
            self.tree(name)
        self.steps.append({"name": name, "title": title, "ok": why is None, "why": why, "seconds": round(time.monotonic() - began, 1)})
        say(f"  {self.side} {'ok ' if why is None else 'NO '} {title}{'' if why is None else ': ' + why}")
        if why:
            with contextlib.suppress(Failed):
                self.tap("escape")


    def dictate(self, sentence, field, hold=False, key="ropt", live=None):
        """Speaks a sentence between two taps of the key, or while it is held. It gives the new text of the field and the two waits a person feels."""
        before = self.hand("value", **field)["value"]
        self.wait(gone=True, window={"floats": True, "width": 100}, seconds=15)
        press = {"do": "down" if hold else "tap", "key": key}
        shown = self.hand("time", act=press, until={"app": BUNDLE, "window": {"floats": True, "width": 100}, "seconds": 8, "every_ms": 2})["ms"]
        time.sleep(0.7)
        run("afplay", self.work / "speech" / f"{sentence}.wav")
        if live:
            self.wait(20, has=live)
        time.sleep(0.6)
        release = {"do": "up" if hold else "tap", "key": key}
        wrote = self.hand("time", act=release, until={**field, "not_value": before, "seconds": 90, "every_ms": 4})["ms"]
        time.sleep(0.5)
        return self.hand("value", **field)["value"][len(before):] if before else self.hand("value", **field)["value"], shown, wrote

    def notes(self, text=""):
        """A new, empty TextEdit window in front."""
        folder = self.work / "notes"
        folder.mkdir(exist_ok=True)
        subprocess.run(["pkill", "-x", "TextEdit"], check=False)
        time.sleep(0.5)
        note = folder / f"note-{self.side}-{time.monotonic_ns()}.txt"
        note.write_text(text)
        run("open", "-F", "-a", "TextEdit", note)
        self.hand("wait", app=EDITOR, role="AXTextArea", seconds=20)
        self.front(EDITOR)
        self.hand("click", app=EDITOR, role="AXTextArea")
        return {"app": EDITOR, "role": "AXTextArea"}

    def stage(self, kind):
        subprocess.run(["pkill", "-x", "stage"], check=False)
        time.sleep(0.3)
        run("open", "-n", self.work / "tools" / "Stage.app", "--args", kind)
        self.hand("wait", app=STAGE, id="stage.field", seconds=10)
        self.front(STAGE)
        return {"app": STAGE, "id": "stage.field"}


def grant(app, work):
    """Turns on the Accessibility switch, which System Settings gives only for a password. The other grants are given in the app's own dialogs."""
    who = re.search(r"designated => (.*)", run("codesign", "-d", "-r-", app)).group(1)
    code = work / "who.bin"
    run("csreq", "-r", f"={who}", "-b", code)
    run("sudo", "sqlite3", "/Library/Application Support/com.apple.TCC/TCC.db",
        "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,csreq,flags,"
        f"indirect_object_identifier) VALUES('kTCCServiceAccessibility','{BUNDLE}',0,2,4,1,X'{code.read_bytes().hex()}',0,'UNUSED')")
    subprocess.run(["sudo", "killall", "tccd"], check=False, capture_output=True)
    time.sleep(1.5)


def norm(text):
    return re.sub(r"[^a-z0-9 ]", "", text.lower()).split()


def has_words(text, *wanted):
    missing = [word for word in wanted if word not in norm(text)]
    if missing:
        raise Failed(f"\"{text[:200]}\" has no {', '.join(missing)}")


def got_on(app):
    """Setup is a road with one way through: past a step that failed there is nothing to see."""
    if app.steps and not app.steps[-1]["ok"]:
        raise Failed(f"setup stopped at \"{app.steps[-1]['title']}\", so nothing after it was tried: {app.steps[-1]['why']}")


def setup(app):
    app.stop()
    shutil.rmtree(DATA, ignore_errors=True)
    subprocess.run(["defaults", "delete", BUNDLE], check=False, capture_output=True)
    run("tccutil", "reset", "All", BUNDLE, check=False)
    app.install()
    with app.step("first-launch", "The first launch opens setup", sees=True):
        app.fact("first_launch_ms", app.launch())
        app.wait(20, has="Nothing you say leaves this Mac")
        if app.is_asked(6):
            app.allow()
        app.click(text="Set up")
    got_on(app)
    with app.step("setup-permissions", "Setup asks for the microphone, and shows both permissions as given", sees=True):
        app.wait(text="Two permissions")
        if app.is_asked(10):
            app.allow()
        app.click(text="Allow", role="AXButton")
        app.allow()
        for _ in range(20):
            if len([one for one in app.hand("find", app=BUNDLE, text="Granted")["found"]]) >= 2:
                break
            time.sleep(0.5)
        else:
            raise Failed("not both say Granted")
    got_on(app)
    with app.step("setup-model", "The English model downloads and is ready"):
        began = time.monotonic()
        app.wait(900, has="On this Mac. Nothing you say leaves it.")
        app.fact("model_ready_s", round(time.monotonic() - began))
        app.tree("setup-model")
    got_on(app)
    with app.step("setup-key", "Another key is recorded, and the first one again", sees=True):
        app.click(text="Continue")
        app.wait(text="Your key")
        for key, spoken in (("rcmd", "Right Command"), ("ropt", "Right Option")):
            app.click(has="Choose another key")
            app.wait(has="Press the key or keys you want")
            time.sleep(0.4)
            app.tap(key, 300)
            app.wait(has=f"{spoken}")
            app.wait(has="Choose another key")
    got_on(app)
    with app.step("setup-try", "The first take lands in setup's own box", sees=True):
        app.click(text="Continue")
        app.wait(has="Click in the box")
        app.click(role="AXTextArea")
        time.sleep(1)
        app.tap("ropt")
        time.sleep(1)
        run("afplay", app.work / "speech" / "review.wav")
        time.sleep(0.6)
        app.tap("ropt")
        app.wait(90, text="That is the whole app.")
        app.wait(5, has="Thursday")
    got_on(app)
    with app.step("setup-done", "Setup closes"):
        app.click(text="Done")
        app.wait(gone=True, text="That is the whole app.")
    got_on(app)


def dictation(app):
    with app.step("take-tap", "Tap, speak, tap: the words are in TextEdit and the clipboard is as it was"):
        field = app.notes()
        run("pbcopy", input="what was on the clipboard")
        landed, app.facts["press_to_pill_ms"], app.facts["release_to_text_ms"] = app.dictate("review", field, live="review")
        app.fact("take-tap", landed)
        has_words(landed, "move", "review", "thursday", "morning")
        time.sleep(1)
        kept = run("pbpaste")
        if kept != "what was on the clipboard":
            raise Failed(f"the clipboard holds \"{kept[:80]}\"")
    with app.step("take-second", "A second take goes behind the first with a space"):
        landed, _, _ = app.dictate("picnic", field)
        app.fact("take-second", landed)
        has_words(landed, "picnic", "noon", "lake")
        whole = app.hand("value", **field)["value"]
        if not re.search(r"\? +The", whole):
            raise Failed(f"the two takes do not join: \"{whole}\"")
    with app.step("undo", "Undo Last Take takes the last one out again"):
        before = app.hand("value", **field)["value"]
        app.tap("ctrl+opt+shift+z")
        app.hand("wait", **field, not_value=before, seconds=8)
        time.sleep(0.5)
        left = app.hand("value", **field)["value"]
        if "picnic" in left or "review" not in left:
            raise Failed(f"left with \"{left}\"")
    with app.step("copy", "Copy Last Take puts it on the clipboard"):
        app.tap("ctrl+opt+shift+c")
        time.sleep(1)
        has_words(run("pbpaste"), "picnic", "lake")
    with app.step("escape", "Escape in the middle types nothing"):
        before = app.hand("value", **field)["value"]
        app.tap("ropt")
        time.sleep(0.8)
        run("afplay", app.work / "speech" / "discard.wav")
        app.wait(20, has="sentence")
        app.tap("escape")
        time.sleep(6)
        if app.hand("value", **field)["value"] != before:
            raise Failed("something was typed")
    with app.step("escape-late", "Escape right after the end, while it still writes"):
        before = app.hand("value", **field)["value"]
        app.tap("ropt")
        time.sleep(0.8)
        run("afplay", app.work / "speech" / "discard.wav")
        app.wait(20, has="sentence")
        app.tap("ropt")
        app.tap("escape")
        time.sleep(8)
        app.fact("escape-late", app.hand("value", **field)["value"][len(before):])
    with app.step("take-overlap", "A take begun while the one before it is still written: both land, in order"):
        before = app.hand("value", **field)["value"]
        for sentence in ("ferns", "picnic"):
            app.tap("ropt")
            time.sleep(0.8)
            run("afplay", app.work / "speech" / f"{sentence}.wav")
            time.sleep(0.6)
            app.tap("ropt")
            time.sleep(0.15)
        until = time.monotonic() + 60
        while "lake" not in (landed := app.hand("value", **field)["value"][len(before):]) and time.monotonic() < until:
            time.sleep(0.3)
        app.fact("take-overlap", landed)
        has_words(landed, "ferns", "weekend", "picnic", "lake")
        if landed.index("ferns") > landed.index("picnic"):
            raise Failed(f"the second is before the first: \"{landed}\"")
    with app.step("take-numbers", "Numbers, dates and money are written as a person writes them"):
        landed, _, _ = app.dictate("numbers", field)
        app.fact("take-numbers", landed)
        has_words(landed, "march", "budget")
    with app.step("take-fillers", "Um and uh are left out"):
        landed, _, _ = app.dictate("fillers", field)
        app.fact("take-fillers", landed)
        has_words(landed, "start", "kitchen")
        if {"um", "uh"} & set(norm(landed)):
            raise Failed(f"\"{landed}\"")
    with app.step("take-long", "A take of half a minute lands whole"):
        landed, _, app.facts["long_release_to_text_ms"] = app.dictate("long", app.notes())
        app.fact("take-long", landed)
        has_words(landed, "options", "cabin", "station", "museum", "garden", "friday", "lunch")
    with app.step("secret", "A password field gets nothing"):
        field = app.stage("secret")
        app.tap("ropt")
        time.sleep(0.8)
        run("afplay", app.work / "speech" / "ferns.wav")
        time.sleep(0.6)
        app.tap("ropt")
        app.wait(60, has="password field")
        if app.hand("value", **field)["value"]:
            raise Failed("the field is not empty")
    with app.step("carry", "With nowhere to land, the next click into a box drops it there"):
        field = app.stage("open")
        app.hand("move", x=900.0, y=120.0)
        app.tap("ropt")
        time.sleep(0.8)
        run("afplay", app.work / "speech" / "ferns.wav")
        time.sleep(0.6)
        app.tap("ropt")
        app.wait(60, has="Click a text box")
        app.hand("click", **field)
        app.hand("wait", **field, not_value="", seconds=8)
        has_words(app.hand("value", **field)["value"], "water", "ferns")
    with app.step("pointed", "With nowhere to land, it goes into the box under the pointer"):
        field = app.stage("open")
        x, y, width, height = app.hand("find", **field)["found"][0]["box"]
        app.hand("move", x=x + width / 2, y=y + height / 2)
        landed, _, _ = app.dictate("picnic", field)
        has_words(landed, "picnic", "lake")
    subprocess.run(["pkill", "-x", "stage"], check=False)


def dictionary(app):
    with app.step("snippet-add", "A snippet is typed into the dictionary", sees=True):
        app.page("dictionary")
        app.click(id="dictionary.tab.snippets")
        app.click(id="dictionary.addSnippet")
        app.click(id="dictionary.addSnippet.heard")
        app.hand("type", string="my office address")
        app.tap("tab")
        app.hand("type", string="12 Harbour Street, Leith")
        app.tap("return")
        app.wait(gone=True, id="dictionary.addSnippet.sheet")
        app.wait(has="12 Harbour Street")
    with app.step("snippet-said", "Saying it writes the snippet out"):
        landed, _, _ = app.dictate("address", app.notes())
        app.fact("snippet-said", landed)
        has_words(landed, "harbour", "leith")
    with app.step("fix-learned", "A name corrected in TextEdit twice joins the dictionary"):
        for time_of in ("fix-heard", "fix-heard-again", "fix-heard-once-more"):
            field = app.notes()
            landed, _, _ = app.dictate("invoice", field)
            app.fact(time_of, landed)
            name = re.search(r"ask (.+?) about", landed)
            if not name:
                raise Failed(f"\"{landed}\"")
            app.hand("select", **field, **{"from": landed.index(name[1]), "length": len(name[1])})
            time.sleep(0.5)
            app.hand("type", string="Maryssol")
            if time_of == "fix-heard":
                time.sleep(20)
            elif app.there(40, has="Added to your dictionary"):
                break
            else:
                say("    a fix was not noticed")
        else:
            raise Failed("three fixes, and the name is not in the dictionary")
    with app.step("dictionary-learned", "The learned name is in the dictionary", sees=True):
        app.page("dictionary")
        app.click(id="dictionary.tab.learned")
        app.wait(has="Maryssol")
    with app.step("dictionary-keys", "Arrow and Return open a word", sees=True):
        app.click(id="dictionary.tab.all")
        app.click(id="dictionary.addWord")
        app.click(id="dictionary.addWord.written")
        app.hand("type", string="Kubernetes")
        app.tap("return")
        app.wait(has="Kubernetes")
        app.wait(gone=True, id="dictionary.addWord.sheet")
        app.click(has="Kubernetes")
        app.tap("down")
        app.tap("up")
        app.tap("return")
        app.wait(5, has="Save")
    with app.step("dictionary-edit", "The open word is changed and kept", sees=True):
        app.click(id="dictionary.editWord.written")
        app.tap("cmd+a")
        app.hand("type", string="Kubernetes Engine")
        app.tap("return")
        app.wait(gone=True, id="dictionary.editWord.sheet")
        app.wait(has="Kubernetes Engine")
    with app.step("learned-undo", "Undo beside the last learned word takes it out again", sees=True):
        app.wait(3, has="Learned, 1")
        app.click(id="dictionary.learnStrip.undo")
        app.wait(5, has="Learned, 0")


def rows(app, id):
    return app.hand("find", app=BUNDLE, id=id)["found"]


def pages(app):
    with app.step("page-today", "Today counts the takes", sees=True):
        app.page("today")
        app.wait(id="today.headline")
        app.wait(has="Today you said")
    with app.step("page-takes", "Takes lists them, the stopped one as Cancelled", sees=True):
        app.page("takes")
        app.wait(id="takes.row")
        app.fact("takes_listed", len(rows(app, "takes.row")))
        app.hand("scroll", app=BUNDLE, id="takes.list", seconds=1.3)
        app.wait(has="Cancelled")
    with app.step("take-open", "A take opens with what can be done to it", sees=True):
        app.click(id="takes.row", role="AXStaticText")
        app.wait(id="takes.copy")
        app.wait(id="takes.play")
    with app.step("take-play", "A take plays its sound"):
        app.click(id="takes.play")
        app.wait(3, has="Pause")
        app.click(id="takes.play")
    with app.step("take-delete", "Delete removes the open take, and Undo puts it back"):
        said = app.hand("find", app=BUNDLE, id="takes.detail")["found"]
        if not said:
            raise Failed("no take is open")
        count = len(rows(app, "takes.row"))
        app.click(id="takes.delete")
        time.sleep(1.5)
        if app.there(has="Undo puts them back"):
            app.click(text="Delete")
            time.sleep(1.5)
        if app.there(id="takes.detail") and len(rows(app, "takes.row")) >= count:
            raise Failed("the take is still there")
        app.tap("cmd+z")
        for _ in range(20):
            if len(rows(app, "takes.row")) + len(rows(app, "takes.detail")) > count:
                return
            time.sleep(0.3)
        raise Failed("Undo did not put it back")


def more_pages(app):
    with app.step("takes-search", "Search narrows the takes"):
        app.page("takes")
        app.click(id="takes.search")
        app.hand("type", string="cabin")
        time.sleep(1.5)
        found = rows(app, "takes.row") + rows(app, "takes.detail")
        if len(found) != 1:
            raise Failed(f"{len(found)} takes, not 1")
        app.tap("cmd+a")
        app.tap("delete")
        time.sleep(0.5)
    with app.step("page-dictionary", "The dictionary", sees=True):
        app.page("dictionary")
        app.wait(id="dictionary.addWord")
    with app.step("page-privacy", "Privacy", sees=True):
        app.page("privacy")
        app.wait(id="privacy.exportAll")
    for tab in TABS:
        with app.step(f"settings-{tab}", f"Settings, {tab}", sees=True):
            app.tab(tab)
    with app.step("menu", "The menu bar menu"):
        items = app.menu()
        app.fact("menu", items)
        for wanted in ("Pause Listening", "Takes...", "Settings...", "Quit awaaz"):
            if wanted not in items:
                raise Failed(f"no {wanted} in {items}")
    with app.step("pause", "Paused, the key does nothing, and it works again after"):
        field = app.notes()
        app.menu("Pause Listening")
        app.front(EDITOR)
        app.tap("ropt")
        time.sleep(1.5)
        if app.there(window={"floats": True, "width": 100}):
            app.tap("escape")
            raise Failed("the pill came up")
        app.menu("Resume Listening")
        app.front(EDITOR)
        landed, _, _ = app.dictate("ferns", field)
        has_words(landed, "water", "ferns")


def held(app):
    with app.step("hold", "Set to hold, a take lasts as long as the key is down"):
        app.tab("keys")
        app.switch("settings.keys.tapsToToggle", False)
        app.holds = True
        landed, _, _ = app.dictate("picnic", app.notes(), hold=True)
        app.fact("hold", landed)
        has_words(landed, "picnic", "noon", "lake")
    with app.step("lock", "Set to hold, a double tap keeps it listening"):
        field = app.notes()
        for tries in range(3):
            app.hand("tap", key="ropt", hold=60.0, times=2, gap=100.0)
            if app.there(5, id="pill.lockBadge"):
                break
            app.tap("escape")
            time.sleep(1.5)
        else:
            raise Failed("three double taps did not lock it")
        run("afplay", app.work / "speech" / "review.wav")
        time.sleep(0.6)
        app.tap("ropt", 60)
        app.hand("wait", **field, not_value="", seconds=90)
        has_words(app.hand("value", **field)["value"], "review", "thursday")
    with app.step("microphone-lost", "The microphone goes away in the middle and another takes over: the words before it are kept"):
        field = app.notes()
        app.hand("down", key="ropt")
        try:
            time.sleep(1)
            run("afplay", app.work / "speech" / "picnic.wav")
            time.sleep(1)
            others = [name for name in run("SwitchAudioSource", "-a", "-t", "input").splitlines() if name and name != "BlackHole 2ch"]
            if not others:
                raise Failed("the Mac has no other microphone")
            run("SwitchAudioSource", "-t", "input", "-s", "Null Audio Device" if "Null Audio Device" in others else others[0])
            time.sleep(3)
        finally:
            app.hand("up", key="ropt")
            run("SwitchAudioSource", "-t", "input", "-s", "BlackHole 2ch")
        app.hand("wait", **field, not_value="", seconds=60)
        landed = app.hand("value", **field)["value"]
        app.fact("microphone-lost", landed)
        has_words(landed, "picnic", "lake")
        time.sleep(3)
    with app.step("mute", "Sound that plays when the key goes down is muted while it listens, and comes back"):
        field = app.notes()
        tone = subprocess.Popen(["afplay", str(app.work / "speech" / "long.wav")])
        try:
            time.sleep(1.5)
            app.hand("down", key="ropt")
            time.sleep(5)
            app.look("mute-listening")
        finally:
            app.hand("up", key="ropt")
            tone.kill()
            tone.wait()
        time.sleep(12)
        leaked = norm(app.hand("value", **field)["value"])
        if len(leaked) > 4:
            raise Failed(f"it heard the sound that was playing: \"{' '.join(leaked)[:200]}\"")
        app.tap("escape")
        landed, _, _ = app.dictate("picnic", app.notes(), hold=True)
        has_words(landed, "picnic", "lake")


def meeting(app):
    with app.step("meeting-record", "A meeting starts from the menu and shows it is recording"):
        items = app.menu(has="Record Meeting")
        app.fact("meeting_item", [one for one in items if "Record Meeting" in one])
        time.sleep(3)
        run("afplay", app.work / "speech" / "long.wav")
        time.sleep(3)
        for number, (voice, name) in enumerate((("Samantha", "names"), ("Daniel", "invoice"), ("Samantha", "ferns"), ("Daniel", "review"),
                                                ("Samantha", "picnic"), ("Daniel", "address"))):
            file = app.work / "speech" / f"talk-{number}.wav"
            if not speak(voice, SENTENCES[name], file):
                raise Failed(f"the Mac has no voice {voice}")
            run("afplay", file)
            time.sleep(0.7)
        time.sleep(3)
    with app.step("meeting-stop", "It stops from the page and the meeting is listed"):
        app.page("meetings")
        app.tree("meeting-live")
        app.click(id="meetings.record")
        app.wait(180, id="meetings.row")
    with app.step("meeting-read", "The meeting holds what was said", sees=True):
        app.page("meetings")
        app.click(id="meetings.row")
        app.wait(30, id="meetings.turn")
        time.sleep(2)
        text = " ".join(" ".join(one["texts"]) for one in app.hand("find", app=BUNDLE, id="meetings.turn")["found"])
        app.fact("meeting", text)
        app.fact("meeting_people", [text for one in rows(app, "meetings.person") for text in one["texts"][:1]])
        has_words(text, "cabin", "station", "garden", "jonathan", "ferns", "lake")


def command(app):
    with app.step("command", "The awaaz command hears a file once its switch is on"):
        program = INSTALLED / "Contents/Helpers/awaaz"
        file = app.work / "speech" / "review.wav"
        off = subprocess.run([str(program), "transcribe", str(file)], text=True, capture_output=True, timeout=120)
        if off.returncode == 0:
            raise Failed("it answered with the switch off")
        app.tab("general")
        app.switch("settings.general.otherApps.hearFiles", True)
        time.sleep(1)
        heard = run(program, "transcribe", file, timeout=180)
        app.fact("command", heard.strip())
        has_words(heard, "review", "thursday")


def comes_back(app):
    with app.step("relaunch", "Quit from the menu and started again, everything is still there", sees=True):
        app.page("takes")
        app.menu("Quit awaaz")
        app.wait(15, ended=True)
        app.launch("--open", "takes")
        app.wait(15, id="takes.row")
        if app.there(text="Two permissions"):
            raise Failed("setup came up again")
        app.tab("keys")
        if app.hand("find", app=BUNDLE, id="settings.keys.tapsToToggle", control=True)["found"][0]["texts"][-1] not in ("=0", "0"):
            raise Failed("the setting was forgotten")
    with app.step("crash", "After a crash it starts again by itself"):
        pid = app.hand("pid", app=BUNDLE)["pid"]
        time.sleep(12)
        os.kill(pid, 11)
        for _ in range(60):
            time.sleep(1)
            with contextlib.suppress(Failed):
                if app.hand("pid", app=BUNDLE)["pid"] != pid:
                    return
        raise Failed("it stayed away for a minute")


def updated(app):
    """The changed app opens the folder the app before it left."""
    app.install()
    with app.step("update-open", "The new version opens the old one's takes, words, meetings and settings", sees=True):
        app.launch("--open", "takes")
        app.wait(20, id="sidebar.takes")
        app.page("takes")
        app.wait(20, id="takes.row")
        app.page("dictionary")
        app.wait(has="Kubernetes")
        app.page("meetings")
        app.wait(id="meetings.row")
        app.tab("keys")
        if app.hand("find", app=BUNDLE, id="settings.keys.tapsToToggle", control=True)["found"][0]["texts"][-1] not in ("=0", "0"):
            raise Failed("the setting was forgotten")
    with app.step("update-take", "And a take is heard, typed and kept"):
        time.sleep(15)
        landed, _, _ = app.dictate("ferns", app.notes(), hold=True)
        has_words(landed, "water", "ferns")
        app.page("takes")
        app.wait(has="ferns")


WALK = (setup, dictation, dictionary, pages, more_pages, held, meeting, command, comes_back)


def walk(apps, keep):
    results = {}
    for side in ("base", "head"):
        say(f"== walk, {side}")
        app = apps[side]
        subprocess.run(["pkill", "-x", "TextEdit"], check=False)
        subprocess.run(["pkill", "-x", "stage"], check=False)
        results[side] = {"steps": app.steps, "facts": app.facts}
        try:
            for part in WALK:
                part(app)
        except Failed as error:
            app.stop()
            results["why"] = f"{side}: {error}"
            return results
        keep_folder(app, keep)
    say("== update")
    old = apps["base"].steps, apps["head"].steps
    bring_back(keep / "base")
    head = apps["head"]
    head.steps = []
    updated(head)
    head.stop()
    results["update"] = {"steps": head.steps}
    head.steps = old[1]
    return results


def keep_folder(app, keep):
    """Keeps the folder and the settings an app left, for the parts after the walk."""
    app.stop()
    kept = keep / app.side
    shutil.rmtree(kept, ignore_errors=True)
    kept.mkdir(parents=True)
    run("cp", "-cR", DATA, kept / "data")
    run("defaults", "export", BUNDLE, kept / "defaults.plist")


def bring_back(kept):
    if not (kept / "data").is_dir():
        raise Failed(f"{kept.name} did not get through its setup, so there is no app to compare with")
    shutil.rmtree(DATA, ignore_errors=True)
    run("cp", "-cR", kept / "data", DATA)
    run("defaults", "delete", BUNDLE, check=False)
    run("defaults", "import", BUNDLE, kept / "defaults.plist")


def scripted(app, folder, moment, appearance):
    """The app with its made-up data, on a page of its own folder. It stays behind and takes no real key."""
    TURNS.append((time.time(), app.side))
    root = Path("/tmp") / f"screens-{appearance}"
    shutil.rmtree(root, ignore_errors=True)
    hand = app.hand
    folder.mkdir(parents=True, exist_ok=True)
    problems = []
    hand("launch", arguments=["-n", str(app.apps / "Awaaz E2E.app"), "--args", "--e2e", str(root), "--e2e-now", str(moment),
                              "--e2e-appearance", appearance, "-ApplePersistenceIgnoreState", "YES", "--open", "takes"])

    def shoot(name):
        time.sleep(0.5)
        pid = hand("pid", app=SCRIPTED)["pid"]
        for window in hand("windows")["windows"]:
            if window["pid"] == pid and window["layer"] == 0 and window["box"][2] >= 400:
                run("screencapture", "-x", "-o", "-l", window["id"], folder / f"{name}-{appearance}.png")
                return
        raise Failed("no window")

    def screen(name, *acts, wait=None):
        try:
            for do, what in acts:
                hand("wait", app=SCRIPTED, seconds=8, **{k: v for k, v in what.items() if k in ("id", "has", "text", "role")} or {"role": "AXWindow"})
                hand(do, app=SCRIPTED, **what)
                time.sleep(0.3)
            if wait:
                hand("wait", app=SCRIPTED, seconds=8, **wait)
            shoot(name)
        except Failed as error:
            problems.append({"screen": f"{name}-{appearance}", "why": str(error)})
            say(f"  {app.side} NO  {name}-{appearance}: {error}")

    def turn_to(page):
        for tries in range(3):
            hand("choose", app=SCRIPTED, id=f"sidebar.{page}")
            with contextlib.suppress(Failed):
                hand("wait", app=SCRIPTED, id=PAGES[page], seconds=5)
                return
            say(f"    {page} did not come at choice {tries + 1}")
        raise Failed(f"{page} did not come")

    def on(page, name, *acts, wait=None):
        try:
            turn_to(page)
        except Failed as error:
            problems.append({"screen": f"{name}-{appearance}", "why": str(error)})
            say(f"  {app.side} NO  {name}-{appearance}: {error}")
            return
        screen(name, *acts, wait=wait)

    try:
        hand("wait", app=SCRIPTED, id="sidebar.today", seconds=30)
        hand("choose", app=SCRIPTED, id="sidebar.takes")
        hand("wait", app=SCRIPTED, id="takes.row", seconds=30)
        for size, (width, height) in (("standard", (980.0, 680.0)), ("small", (760.0, 520.0))):
            hand("resize", app=SCRIPTED, width=width, height=height)
            for page in PAGES:
                on(page, f"{page}-{size}")
            for tab in TABS:
                on("settings", f"settings-{tab}-{size}", ("press", {"id": f"settings.tab.{tab}"}))
            for tab in ("learned", "snippets", "neverLearn", "all"):
                on("dictionary", f"dictionary-{tab}-{size}", ("press", {"id": f"dictionary.tab.{tab}"}))
        hand("resize", app=SCRIPTED, width=980.0, height=680.0)
        on("dictionary", "add-word", ("press", {"id": "dictionary.addWord"}), wait={"id": "dictionary.addWord.sheet"})
        screen("add-word-closed", ("press", {"id": "dictionary.addWord.sheet.cancel"}))
        on("privacy", "delete-everything", ("press", {"id": "privacy.deleteAll"}))
    except Failed as error:
        problems.append({"screen": f"all-{appearance}", "why": str(error)})
        say(f"  {app.side} NO  the screens: {error}")
        with contextlib.suppress(Failed):
            shoot("stuck")
        with contextlib.suppress(Failed):
            tree = hand("tree", app=SCRIPTED)["tree"]
            (folder / f"stuck-{appearance}.txt").write_text("\n".join(f"{one['role']} {one['id']} {one['texts']}" for one in tree))
    finally:
        with contextlib.suppress(Failed):
            hand("quit", app=SCRIPTED)
        time.sleep(1)
        subprocess.run(["pkill", "-9", "-f", "Awaaz E2E.app/Contents/MacOS"], check=False)
        shutil.rmtree(root, ignore_errors=True)
    return problems


def screens(apps, out):
    moment = datetime.now().replace(second=0, microsecond=0).timestamp()
    problems = {"planned": [f"{name}-{appearance}" for appearance in ("light", "dark") for name in SCREENS]}
    for take, side in (("base", "base"), ("head", "head"), ("again", "base")):
        say(f"== screens, {take}")
        problems[take] = [one for appearance in ("light", "dark") for one in scripted(apps[side], out / "screens" / take, moment, appearance)]
    return problems


def speed(apps, keep, rounds, out):
    samples = []

    def note(side, name, value):
        samples.append({"side": side, "name": name, "value": round(value, 2)})

    def tried(side, name, measure):
        try:
            value = measure()
            for key, one in (value.items() if isinstance(value, dict) else [(name, value)]):
                note(side, key, one)
        except (Failed, subprocess.SubprocessError) as error:
            samples.append({"side": side, "name": name, "why": str(error)[:300]})
            say(f"  {side} NO  {name}: {error}")

    for number in range(rounds):
        for side in (("base", "head") if number % 2 == 0 else ("head", "base")):
            say(f"== speed, round {number + 1}, {side}")
            app = apps[side]
            app.install()
            bring_back(keep / side)
            app.launch()
            app.stop()
            tried(side, "launch_to_menu_bar_ms", app.launch)
            app.stop()
            tried(side, "launch_to_window_ms", lambda: app.hand(
                "time", act={"do": "launch", "arguments": [str(INSTALLED), "--args", "-ApplePersistenceIgnoreState", "YES", "--open", "takes"]},
                until={"app": BUNDLE, "window": {"width": 400, "height": 300}, "seconds": 40, "every_ms": 3})["ms"])
            time.sleep(25)
            tried(side, "footprint_mb", lambda: app.hand("usage", app=BUNDLE)["footprint_mb"])
            if number == 0:
                parts = subprocess.run(["sudo", "-n", "footprint", str(app.hand("pid", app=BUNDLE)["pid"])], capture_output=True, text=True, check=False)
                (out / f"memory-{side}.txt").write_text(parts.stdout + parts.stderr)
            tried(side, "idle", lambda: {f"idle_{k}": v for k, v in app.hand("idle", app=BUNDLE, seconds=10.0).items() if k != "ok"})
            with contextlib.suppress(Failed):
                app.front()
            for page, marker in (("today", "today.headline"), ("dictionary", "dictionary.addWord"), ("privacy", "privacy.exportAll"),
                                 ("settings", "settings.tab.general"), ("takes", "takes.row")):
                tried(side, f"page_{page}_ms", lambda page=page, marker=marker: app.hand(
                    "time", act={"do": "click", "app": BUNDLE, "id": f"sidebar.{page}"},
                    until={"app": BUNDLE, "id": marker, "seconds": 10, "every_ms": 2})["ms"])
            tried(side, "scroll", lambda: {f"scroll_{k}": v for k, v in app.hand("scroll", app=BUNDLE, id="takes.list", seconds=3.0).items() if k != "ok"})
            for sentence in ("review", "ferns"):
                try:
                    _, shown, wrote = app.dictate(sentence, app.notes(), hold=app.holds)
                    note(side, "press_to_pill_ms", shown)
                    note(side, "release_to_text_ms", wrote)
                except (Failed, subprocess.SubprocessError) as error:
                    samples.append({"side": side, "name": "release_to_text_ms", "why": str(error)[:300]})
                    say(f"  {side} NO  take: {error}")
            tried(side, "footprint_after_takes_mb", lambda: app.hand("usage", app=BUNDLE)["footprint_mb"])
            app.stop()
    return samples


def words(apps, work, keep, clips):
    heard_how = {"whole": ["--whole-take-wait"], "live": ["--streaming-only"], "rolling": ["--whole-take-wait", "--rolling"]}
    listed, long, references = [], [], {}
    for voice in ("Samantha", "Daniel", "Karen", "Moira"):
        for name, text in SENTENCES.items():
            file = work / "speech" / f"{name}-{voice}.wav"
            if speak(voice, text, file):
                listed.append(file)
                references[file.name] = {"text": text, "kind": "spoken by the Mac"}
    for voice, times in (("Samantha", 1), ("Daniel", 1), ("Samantha", 3)):
        file = work / "speech" / f"minutes-{times}-{voice}.wav"
        if speak(voice, " [[slnc 700]] ".join([*SENTENCES.values()] * times), file):
            long.append(file)
            references[file.name] = {"text": " ".join([*SENTENCES.values()] * times), "kind": "of a minute or more"}
    if clips and (clips / "clips.jsonl").is_file():
        for line in (clips / "clips.jsonl").read_text().splitlines():
            clip = json.loads(line)
            listed.append(clips / clip["wav"])
            references[Path(clip["wav"]).name] = {"text": clip["reference"], "kind": "of people"}
    files_of = {how: long if how == "rolling" else listed + long for how in heard_how}
    results = {"references": {f"{how}/{file.name}": {**references[file.name], "kind": f"{references[file.name]['kind']}, {how}"}
                              for how, files in files_of.items() for file in files}}
    for side, app in (*apps.items(), ("again", apps["base"])):
        app.install()
        bring_back(keep / app.side)
        results[side] = {"heard": {}, "why": None}
        for how, flags in heard_how.items():
            files = files_of[how]
            say(f"== words, {side}, {how}: {len(files)} recordings")
            paths = work / "clips.txt"
            paths.write_text("".join(f"{file}\n" for file in files))
            began = time.monotonic()
            done = subprocess.run([str(INSTALLED / "Contents/MacOS" / PROGRAM), "--transcribe-list", str(paths), "--locale", "en_US", *flags],
                                  text=True, capture_output=True, timeout=2400)
            lines = [json.loads(line) for line in done.stdout.splitlines() if line.startswith("{")]
            results[side]["heard"].update({f"{how}/{Path(one['file']).name}": one for one in lines})
            if done.returncode or len(lines) != len(files):
                results[side]["why"] = f"{how} left with {done.returncode} after {len(lines)} of {len(files)}: {done.stderr[-300:]}"
            say(f"  {len(lines)} heard in {time.monotonic() - began:.0f} s")
    return results


def speak(voice, text, file):
    done = subprocess.run(["say", "-v", voice, "-o", str(file), "--data-format=LEI16@16000", text], capture_output=True, text=True)
    return done.returncode == 0 and file.exists() and file.stat().st_size > 20000


def prepare(work):
    run("defaults", "write", "com.apple.CrashReporter", "DialogType", "none")
    say("== the Mac")
    for name, app in (("hand", None), ("stage", "Stage.app")):
        program = tool(work, name)
        if app:
            contents = work / "tools" / app / "Contents"
            (contents / "MacOS").mkdir(parents=True, exist_ok=True)
            shutil.copy2(program, contents / "MacOS" / name)
            contents.joinpath("Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": STAGE, "CFBundleExecutable": name, "CFBundleName": "Stage", "CFBundlePackageType": "APPL"}))
            run("codesign", "--force", "--sign", "-", work / "tools" / app)
    say(run("sudo", "killall", "coreaudiod", check=False))
    time.sleep(4)
    for kind in ("input", "output"):
        run("SwitchAudioSource", "-t", kind, "-s", "BlackHole 2ch")
    run("osascript", "-e", "set volume output volume 100", check=False)
    run("osascript", "-e", "set volume input volume 100", check=False)
    run("defaults", "write", EDITOR, "NSQuitAlwaysKeepsWindows", "-bool", "false")
    run("defaults", "write", EDITOR, "ApplePersistenceIgnoreState", "-bool", "true")
    run("defaults", "write", "com.apple.dock", "autohide", "-bool", "true")
    run("killall", "Dock", check=False)
    run("defaults", "write", EDITOR, "RichText", "-int", "0")
    for name in ("NSAutomaticSpellingCorrectionEnabled", "NSAutomaticCapitalizationEnabled", "NSAutomaticPeriodSubstitutionEnabled",
                 "NSAutomaticTextCompletionEnabled", "NSAutomaticInlinePredictionEnabled"):
        run("defaults", "write", "-g", name, "-bool", "false")
    (work / "speech").mkdir(exist_ok=True)
    for name, text in SENTENCES.items():
        if not speak("Samantha", text, work / "speech" / f"{name}.wav"):
            raise Failed("the Mac did not speak")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    verbs = parser.add_subparsers(dest="verb", required=True)
    verb = verbs.add_parser("build")
    verb.add_argument("side", choices=("base", "head"))
    verb.add_argument("checkout", type=Path)
    verb.add_argument("work", type=Path)
    verb.add_argument("--faults", action="store_true", help="break the app in known ways first, to test the report")
    verb = verbs.add_parser("reuse")
    verb.add_argument("checkout", type=Path)
    verb.add_argument("work", type=Path)
    verb = verbs.add_parser("run")
    verb.add_argument("work", type=Path)
    verb.add_argument("out", type=Path)
    verb.add_argument("--parts", default=",".join(PARTS))
    verb.add_argument("--rounds", type=int, default=6)
    verb.add_argument("--clips", type=Path)
    arguments = parser.parse_args()
    if os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("collect.py uses the pointer and the keyboard and replaces Awaaz Dev, so it runs on GitHub's runners only")
    work = arguments.work.resolve()
    work.mkdir(parents=True, exist_ok=True)
    if arguments.verb == "build":
        build(arguments.side, arguments.checkout.resolve(), work, arguments.faults)
        return
    if arguments.verb == "reuse":
        reuse(arguments.checkout.resolve(), work)
        return
    parts = [part for part in arguments.parts.split(",") if part]
    if not parts:
        sys.exit(f"no part to run; there are {', '.join(PARTS)}")
    if unknown := set(parts) - set(PARTS):
        sys.exit(f"no part {', '.join(sorted(unknown))}; there are {', '.join(PARTS)}")
    if arguments.clips:
        arguments.clips = arguments.clips.resolve()
    out = arguments.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    results = {"parts": parts, "took_s": {}, "apps": {side: json.loads((work / "apps" / side / "note.json").read_text()) for side in ("base", "head")},
               "mac": {"macos": run("sw_vers", "-productVersion").strip(), "chip": run("sysctl", "-n", "machdep.cpu.brand_string").strip()}}
    prepare(work)
    make_identity(work)
    hand = Hand(tool(work, "hand"))
    ratio = hand("clock")["ratio"]
    say(f"the hand counts processor time at {ratio:.2f} of what the system says")
    if not 0.8 < ratio < 1.25:
        raise Failed("the hand counts processor time in the wrong unit")
    apps = {side: App(side, work, out, hand) for side in ("base", "head")}
    keep = work / "kept"
    calls = {"walk": lambda: walk(apps, keep), "screens": lambda: screens(apps, out), "speed": lambda: speed(apps, keep, arguments.rounds, out),
             "words": lambda: words(apps, work, keep, arguments.clips)}
    try:
        if "walk" not in parts and {"speed", "words"} & set(parts):
            for app in apps.values():
                results.setdefault("setup", {})[app.side] = {"steps": app.steps}
                with contextlib.suppress(Failed):
                    setup(app)
                    keep_folder(app, keep)
        for part in PARTS:
            if part not in parts:
                continue
            began = time.monotonic()
            try:
                results[part] = calls[part]()
            except (Failed, subprocess.SubprocessError, OSError) as error:
                results[part] = {"why": str(error)[:600]}
                say(f"NO  {part} broke off: {error}")
            results["took_s"][part] = round(time.monotonic() - began)
            (out / "results.json").write_text(json.dumps(results, indent=1))
    finally:
        with contextlib.suppress(Failed, subprocess.SubprocessError, OSError, ValueError):
            apps["head"].stop()
            hand.close()
        results["crashes"] = crashes()
        (out / "results.json").write_text(json.dumps(results, indent=1))


if __name__ == "__main__":
    main()
