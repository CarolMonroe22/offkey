# Helping with Offkey

I’m testing how much I can do on my Mac with my hands in my pockets. If you try Offkey, even one missed command is useful feedback.

## Try it without sending anything

Follow the [build instructions](README.md#get-started). Click the ear in the menu bar and enable **Test without opening apps**. Say one command at a time. Check which phrase the menu reports. This mode won’t open other apps or press Return.

To test dictation, turn test mode off and use a blank note. Dictate a made-up sentence. Say “Stop Flow” and look for ↩. Say “Enter” while it’s visible. A new line in the note is enough to verify Return. Avoid testing in a chat or email draft.

## Where help would make a difference

- **Accents and timing.** Which English commands are missed or triggered by similar words? Try “Enter” next to “Inter”, “Winter” and “Enterprise” in test mode.
- **Editors.** After dictation, does “Stop Flow” stay in the text? Does ↩ appear? Does changing fields cancel Return?
- **Pauses.** In a blank note, say “Open Wispr Flow”, dictate a sentence and pause for six seconds. Does the question come through by voice or on screen? Say “Keep listening”, wait for the start sound and add a second sentence. After the next question, say “I’m done”. Check that both sentences are in the note and neither reply was inserted.
- **Skydive.** Can you open the floating panel with one phrase? If you already use Skydive, the [optional live check](README.md#verify-one-live-voice-command) distinguishes a visible panel from an active microphone. Mute it immediately to avoid using more of your allowance.

Open a GitHub issue with your macOS version, app version, command, test mode setting, expected result and actual result. Include the editor name for dictation bugs. Please leave out real recordings, transcripts, private screenshots, full local paths and system logs.

## Send a change

Fork the repo, make a focused change and open a pull request. Describe the behavior you tested and include a regression test when possible. Run `./Tests/test.sh --unit` and, for detector changes, `./Tests/test.sh`. Include both missed commands and false activations in your results.

Keep recognition local. Preserve the focus, selection and text checks before Return. Never trigger a send on a timer or toggle an active Skydive session. Use synthetic samples and simulated inputs in automated tests.
