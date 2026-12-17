# Offkey

I kept giving my Mac instructions and wondering why nothing happened. I’d forgotten to press the key. Again.

Offkey is a Mac menu bar app that listens locally for four English phrases. Say “Wispr Flow” to start dictating, “Stop Flow” to finish, “Enter” to press Return in a compatible field, or “Open Skydive” to bring up the launcher.

**Use either app independently.** You can dictate without Skydive, or open Skydive without Wispr Flow. With neither installed, you can still test phrase recognition. Offkey listens for all four phrases while active. There’s no per-command switch yet.

This is an early, source-only release for Apple silicon Macs running macOS 14 or later. [Build Offkey](#build-and-test) with Xcode Command Line Tools. The integrations require their respective apps and access. [Skydive currently requires macOS 26 or later](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac).

**Help wanted.** I’d love to hear which accents, editors and Mac setups work for you. See the [contribution guide](CONTRIBUTING.md) to report a missed command or send a fix.

## Try it

Open **Offkey**, look for the ear in your menu bar and allow access to your Mac’s default microphone. You can also grant access in **System Settings → Privacy & Security → Microphone**.

For text cleanup, voice Return and Skydive’s microphone button, choose **Enable device control…**. In **System Settings → Privacy & Security → Device Control and Data Access**, enable Offkey. Earlier versions of macOS call this **Accessibility**. This is a broad system permission that lets an app read and control other applications. You can leave it off to use the basic app launch and dictation commands alone.

Click the ear in the menu bar and choose **Test without opening apps**. Say a command, pause briefly and look for a checkmark. The menu shows which phrase Offkey heard. Turn off test mode to use the apps.

| Say | What happens |
| --- | --- |
| **Wispr Flow** | Starts [hands-free dictation](https://docs.wisprflow.ai/articles/6391241694-Use-Flow-hands-free). Put your cursor where you want to write first. Wait for Flow’s start sound before dictating. |
| **Stop Flow** | Ends dictation and inserts your text. Say it at the end of a sentence without pausing first. |
| **Enter** | Say “Enter” on its own as soon as **↩** appears. You have 3 seconds to finish saying it. Offkey presses Return once in the same field. Chat apps may send immediately. Other editors may insert a newline. |
| **Open Skydive** | Opens Skydive and looks for the **Speak to Skydive** button. Wait for the microphone indicator before talking. Offkey checks whether Skydive has started using its input and leaves an active microphone alone. |

Say the commands in English. Dictate in any language Wispr Flow supports. Recognition can vary with your accent, microphone and background noise.

## Reviewing your dictation

“Stop Flow” finishes dictation. The **↩** indicator appears once Offkey verifies the new text in a compatible field. You can say “Enter” immediately. Offkey can finish recognizing a word spoken before the 3 seconds run out. Staying silent never sends anything. Changing apps or moving the cursor cancels the command. If ↩ never appears, check device control and use the app’s own Send button. In **Test without opening apps**, recognizing “Enter” only shows a checkmark.

Flow records the command along with your dictation. In compatible fields, Offkey removes “Stop Flow” only from the end of newly inserted text, even if you said it twice. If Offkey also started the dictation in that field, it can remove a leading “Wispr Flow,” or “Whisper Flow.” followed by your message. Keep your cursor in place until the text settles. The command may appear briefly, remain in unsupported editors or stay in Flow’s history.

## Skydive voice

**Automatic microphone activation is experimental.** Say **Open Skydive** once and pause. The launcher can appear in typing mode even when Offkey recognizes your command. Offkey looks for one enabled **Speak to Skydive** control in a visible window owned by Skydive, even if another app has focus. It presses that control at most once and ignores repeated requests while the connection starts. If Skydive already has an active input, Offkey leaves it alone.

The checkmark means Offkey heard you. **Skydive microphone is on** means macOS reported active input for Skydive’s own process. Skydive still needs its own microphone permission and a working voice connection. If Offkey can’t identify the button or confirm the microphone, check the launcher. Offkey never uses a global shortcut or clicks a generic microphone, unmute or stop button.

If Skydive opens in typing mode, **Command + D** switches between voice and typing while Skydive is active. Check for a connection or usage prompt before continuing. [OpenAI’s guide to Skydive](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac) explains how to mute it. Skydive uses your allowance while it listens, even during silence. Minimizing the panel alone won’t mute it.

After a local rebuild, an enabled **Device Control and Data Access** switch can still refer to a previous build. If the menu keeps showing **Enable device control…**, remove the old Offkey entry in that panel, then add the current copy from your Applications folder. Only change the entry for Offkey.

## You control the microphone

Other voices and videos can trigger commands, including Return during its short active window. **Pause listening** releases Offkey’s microphone input until you choose **Resume listening**. Stop any other recordings in their respective apps.

Offkey pauses when your Mac locks or sleeps. **Open at login** starts it automatically. **Quit Offkey** closes it.

## How it works

Offkey listens locally with [sherpa-onnx](https://k2-fsa.github.io/sherpa/onnx/kws/index.html) and the [Zipformer GigaSpeech 3.3M model](https://k2-fsa.github.io/sherpa/onnx/kws/pretrained_models/index.html). After two quiet seconds, it monitors volume alone, keeping roughly half a second of audio in memory to catch your first syllable.

Offkey never sends your audio over the network or saves your voice or dictation to disk. Wispr Flow and Skydive handle their own sessions, permissions and data processing.

## Build and test

Download the source or clone this repository. In Terminal, run these commands from the project folder.

```sh
./build.sh
./Tests/test.sh --unit
```

The first build downloads [sherpa-onnx v2.0.4](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v2.0.4), its C header and the model, then verifies their SHA-256 checksums. The script signs `Offkey.app` locally with an ad hoc signature. This build hasn’t been notarized. Rebuilding can reset permissions.

Move `Offkey.app` to your Applications folder before opening it for the first time. Quit any older copy first. Keep a single copy running and grant permissions only to a build you trust.

- `./Tests/test.sh --unit` checks text cleanup, one-time Return and simulated Skydive sessions without launching either app or using a microphone.
- `./Tests/test.sh` also tests synthetic voices and CPU time. It uses the macOS voices Samantha, Daniel, Karen, Moira, Tessa and Paulina. The generated audio stays in `.build/` and is never played aloud.
- Optional when both apps are installed, run `./Offkey.app/Contents/MacOS/Offkey --check` from the project folder before moving the app. This diagnostic expects both integrations and exits with an error if either is missing. You can still use Offkey with just one.

### Verify one live voice command

Run just one copy of Offkey with test mode off. Start with Skydive idle. Have its mute button within reach. From the project folder after building, run `./Tests/observe-skydive.sh`. It watches process input status and window counts for up to 30 seconds without recording audio or controlling either app.

At the prompt, say **Open Skydive** once, stay silent and mute Skydive as soon as listening starts. Look for **SkydiveInput=active** followed by **idle** or **closed**. **Offkey=active** only describes the wake phrase listener. If the monitor times out, check that Skydive is muted. The monitor cannot mute it for you.

## License

Offkey’s source is available under the [MIT License](LICENSE). The build downloads third-party libraries and a model separately. Their own licenses apply. Wispr Flow and Skydive are independent products.
