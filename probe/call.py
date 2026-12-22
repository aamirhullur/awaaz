"""call.py <out folder>: two spoken calls, each as the other side's sound and the person's own."""
import array, pathlib, subprocess, sys, wave

RATE = 16000
OUT = pathlib.Path(sys.argv[1])
YOU, TOM, INES = "Samantha", "Daniel", "Karen"
CALLS = {
    "group": [
        (INES, "Good morning everyone. Shall we start with the delivery plan for the new boxes? I have the numbers from last week, and they look better than I expected."),
        (YOU, "Yes, let us start there. Tom, can you tell us where the delivery stands?"),
        (TOM, "Sure. The first two trucks left on Monday, and the third one leaves tomorrow morning. We are still waiting for the labels, but the supplier promised them for Thursday afternoon."),
        (YOU, "Thanks, Tom. That settles the delivery."),
        (INES, "Then I will write to the customers this afternoon and tell them when to expect the boxes. I also want to check the price list once more before it goes out."),
        (YOU, "Thank you, Ines. Please send me the price list too."),
        (TOM, "One more thing from my side. The warehouse asked if we can move the next pick up to Friday, because they are short of people on Thursday. I told them that it should be fine."),
        (YOU, "Friday works for me."),
        (INES, "Friday works for me as well. I will tell the customers that the second part comes next week."),
        (YOU, "Good. That is everything. Bye."),
    ],
    "one": [
        (TOM, "Hello, can you hear me? I wanted to go through the budget for the spring before we send it to the whole team."),
        (YOU, "Yes, I can hear you well. Let us start with the travel costs."),
        (TOM, "The travel costs are lower than last year, because we moved two of the visits online. The hotel is the only part that went up."),
        (YOU, "Good. Then we can keep the total as it is."),
        (TOM, "I agree. I will put the new numbers in the sheet tonight, and you can read them tomorrow morning."),
        (YOU, "Perfect. Bye."),
    ],
}


def spoken(voice, text):
    file = OUT / "part.wav"
    subprocess.run(["say", "-v", voice, "-o", file, f"--data-format=LEI16@{RATE}", text], check=True)
    with wave.open(str(file)) as sound:
        assert (sound.getframerate(), sound.getnchannels(), sound.getsampwidth()) == (RATE, 1, 2)
        samples = array.array("h", sound.readframes(sound.getnframes()))
    file.unlink()
    return samples


for name, lines in CALLS.items():
    folder = OUT / name
    folder.mkdir(parents=True, exist_ok=True)
    you, them = array.array("h", bytes(2 * RATE * 2)), array.array("h", bytes(2 * RATE * 2))
    for voice, text in lines:
        said = spoken(voice, text) + array.array("h", bytes(2 * int(RATE * 0.9)))
        quiet = array.array("h", bytes(2 * len(said)))
        you += said if voice == YOU else quiet
        them += quiet if voice == YOU else said
    for track, samples in (("you", you), ("them", them)):
        with wave.open(str(folder / f"{track}.wav"), "wb") as sound:
            sound.setnchannels(1)
            sound.setsampwidth(2)
            sound.setframerate(RATE)
            sound.writeframes(samples.tobytes())
    print(name, round(len(you) / RATE, 1), "seconds")
