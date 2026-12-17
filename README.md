# Offkey

**Dictate into the app you’re using, or ask Skydive for help. Say which one you want and keep your hands in your pockets.**

[Get started](#get-started) · [Voice commands](#voice-commands) · [Taking a pause](#taking-a-pause) · [Switching apps](#switching-apps) · [Contribute](CONTRIBUTING.md)

## Why I built this

I’d be halfway through a thought before I remembered I hadn’t pressed the dictation key. My Mac and I were having a very one-sided conversation.

I’m building my own dictation tool so I can eventually replace Wispr Flow in my workflow. In the meantime, I use Flow a lot. I also use Skydive. Sometimes they get in each other’s way. If Flow is still listening when I ask Skydive for help, my request can end up in the message I was writing.

The same sentence can mean two different things.

> Can you move our meeting to Friday?

| What I want | What I say first | What happens next |
| --- | --- | --- |
| Write to a teammate | **“Open Wispr Flow”** | I wait for the start sound, dictate the sentence and say “Close Wispr Flow”. The words appear in my draft. I decide when to send it. |
| Get help with my calendar | **“Open Skydive”** | I wait for Skydive’s microphone, then ask it directly for help rescheduling the meeting. |

Offkey is the little ear in my Mac’s menu bar that listens for those commands. **You can use either integration on its own.** Flow handles transcription. Skydive handles requests for help. You install each one separately.

## Get started

You’ll need an Apple silicon Mac running macOS 14 or later and Xcode Command Line Tools. This repository ships source code. Set up [Wispr Flow](https://docs.wisprflow.ai/articles/6391241694-use-flow-hands-free), [Skydive](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac), or both. Skydive requires macOS 26 or later and an eligible ChatGPT account.

Run these commands in Terminal. If you already downloaded the source, open its folder in Terminal and skip the first two lines.

```sh
git clone https://github.com/CarolMonroe22/offkey.git
cd offkey
./build.sh
./Tests/test.sh --unit
```

Quit any older copy of Offkey. Move `Offkey.app` to your Applications folder, open it and allow microphone access. Look for the ear in the menu bar.

- **Try a command safely.** Click the ear and choose **Test without opening apps**. Say “Open Wispr Flow”. A checkmark means Offkey heard you. You can try this even with neither app installed. Turn off test mode when you’re ready.
- **Enable optional controls.** Choose **Enable device control…** for text cleanup, spoken Return and the Skydive voice button. Enable Offkey in **System Settings → Privacy & Security → Device Control and Data Access** (called **Accessibility** on earlier versions). This is a broad permission to read and control other apps. Basic dictation commands and launching Skydive work without it.
- **Try a blank note first.** Put the cursor in the note, say “Open Wispr Flow”, wait for the start sound and dictate a sentence. Say “Close Wispr Flow” to insert it. Nothing is sent automatically.

## Voice commands

Say each command in English, with a brief pause before and after it. You can dictate in any language Flow supports.

| Say | When to use it |
| --- | --- |
| **“Open Wispr Flow”** or **“Wispr Flow”** | Start hands-free dictation at the cursor. Wait for Flow’s start sound. |
| **“Close Wispr Flow”** or **“Stop Flow”** | Finish dictation and insert the text. Flow stays installed and running. |
| **“Keep listening”** | After Offkey asks about a pause, start the next part of your dictation. Wait for the start sound before speaking. |
| **“I’m done”** | Finish an active Offkey dictation, or close the pause question. Say it on its own. It never presses Return. |
| **“Enter”** | Say it as soon as **↩** appears. You have 3 seconds to finish saying it. This presses Return once in the same field. A chat app may send immediately. |
| **“Open Skydive”** | Open the launcher. Wait for Skydive’s microphone before speaking. Voice activation is experimental. |

## Taking a pause

When you start Flow through Offkey, speak and then pause for about **6 seconds**, Offkey finishes that part of the dictation. Flow can already paste it into your draft. Once Flow releases the microphone, Offkey asks a question using your Mac’s voice.

> **Offkey** · Would you like to continue dictating?<br>
> **You** · Keep listening.<br>
> **Flow** · *Start sound*<br>
> **You** · And let’s leave the afternoon open.

If another app is using the microphone, such as during a call, Offkey shows **Continue dictating?** on screen and stays quiet. You can answer by voice either way.

You have **12 seconds** to reply after the question. **“Keep listening”** starts a fresh dictation. Leave your cursor in place and wait for Flow’s start sound. **“I’m done”** or no answer leaves your draft as it is. Neither reply sends it.

Offkey checks which app has focus, and the field when it can. It skips the question if it can’t confirm Flow and Skydive are idle. Background noise can affect pause detection. For longer pauses, turn off **Ask after 6 seconds of silence** in the ear menu.

## Switching apps

Offkey checks for active input before starting the other tool. It doesn’t mute a live session for you.

**From Flow to Skydive**<br>
Say “Close Wispr Flow”. Wait for your text to appear, then say “Open Skydive”. Give your instruction only after you see that Skydive is listening. Skydive can begin acting while you speak, so review its actions.

**From Skydive to Flow**<br>
Expand Skydive’s text field and click its microphone to mute it. Minimizing the panel leaves listening on and can use your allowance. Put your cursor in the destination app and say “Open Wispr Flow”. “Stop Flow” only controls Flow.

**If Skydive opens in typing mode**<br>
The checkmark means Offkey heard the command. Offkey looks for one visible, enabled **Speak to Skydive** button and presses it at most once. **Skydive microphone is on** means macOS confirmed active input for Skydive’s own process. If the panel stays in typing mode, check Skydive’s own microphone permission and connection. You can click the microphone yourself or use **Command + D** with Skydive active. [OpenAI’s guide](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac) covers setup, controls and usage.

## If a command stays in your text

Flow can transcribe a spoken command along with your words. In compatible editors, Offkey checks the newly inserted text and trims a recognized closing phrase at the end. For a dictation Offkey started, it can also remove a leading wake phrase. Commands can remain in unsupported editors or in Flow’s history.

**↩** appears only after a spoken finish command and a verified insertion. Moving the cursor or changing fields cancels Return. If ↩ never appears, check the ear menu and use your editor’s own Send button.

After a local rebuild, macOS can still show an enabled switch for a previous signature. If Offkey keeps showing **Enable device control…**, remove only the old Offkey entry and add the current copy from your Applications folder.

## Privacy and controls

Offkey detects commands locally with [sherpa-onnx](https://k2-fsa.github.io/sherpa/onnx/kws/index.html) and the [Zipformer GigaSpeech 3.3M model](https://k2-fsa.github.io/sherpa/onnx/kws/pretrained_models/index.html). It uses audio levels to estimate pauses. Offkey doesn’t save your speech or dictation to disk or send your audio over the network. Wispr Flow and Skydive handle their own sessions and data.

Nearby voices or videos can trigger commands. **Pause listening** releases Offkey’s microphone. Stop other recordings in their own apps. Offkey pauses when the Mac locks or sleeps. The ear menu also includes **Open at login** and **Quit Offkey**.

## Help improve Offkey

I’d love to hear how your accent, editor and microphone work with Offkey. [Report a missed command](https://github.com/CarolMonroe22/offkey/issues) or [send a fix](CONTRIBUTING.md). Please use made-up examples and keep recordings, private text and logs out of public issues.

<details>
<summary><strong>Build details and test commands</strong></summary>

The first build downloads [sherpa-onnx v2.0.4](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v2.0.4), its C header and the model. The build verifies SHA-256 checksums and signs the app locally with an ad hoc signature. It hasn’t been notarized.

- `./Tests/test.sh --unit` checks text cleanup, Return, pauses, voice replies and simulated Skydive sessions without opening apps or using a microphone.
- `./Tests/test.sh` adds synthetic speech and CPU tests. It uses the macOS voices Samantha, Daniel, Karen, Moira, Tessa and Paulina. Generated audio stays in `.build/` and is never played aloud.
- `./Offkey.app/Contents/MacOS/Offkey --check` checks the model and both integrations before you move the app. This optional diagnostic expects both apps, even if you use only one.

</details>

### Verify one live voice command

Run just one copy of Offkey with test mode off. Start with Skydive idle and have its mute button within reach. Run `./Tests/observe-skydive.sh` after building. It watches process input status and window counts for up to 30 seconds without recording audio or controlling either app.

Say **Open Skydive** once, stay silent and mute Skydive as soon as listening starts. Look for **SkydiveInput=active** followed by **idle** or **closed**. **Offkey=active** describes only the wake phrase listener. The monitor cannot mute Skydive for you.

## License

[MIT](LICENSE) for Offkey’s source. Third-party libraries and the model retain their own licenses.
