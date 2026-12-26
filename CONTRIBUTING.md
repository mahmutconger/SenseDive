# Contributing to SenseDive

Bug reports and pull requests are welcome, in English or Turkish.

## Before you open an issue

- Use made-up text only. Never include real answers, prompts, screenshots or keys.
- State your macOS, Skydive and SenseDive versions, the reply mode and the audio output type.
- Say what happened: no text arrived, text arrived but was not sent, the wrong window was used, speech did not start, or the answer was cut or repeated.

## Pull requests

- Change one behavior at a time and explain how it could affect answer delivery.
- Put rules that need no user interface in `SenseDiveCore` and add tests for them.
- When you add or change an interface text, write it in Turkish in the code and add the English one to `Tools/en.lproj/Localizable.strings`. Never translate the "Yanıt" field name or the "SenseDive" title, because Skydive looks for them.
- For a Turkish reading rule, add sentences to `sentences.json`, including one that looks similar but must stay unchanged.
- Run `./test.sh` and `./build.sh`, and say what you did not test. GitHub runs both on every pull request, but it cannot check windows or Skydive.
- Do not add screen reading, clipboard monitoring, microphone access or network calls without discussing it in an issue first.
- Do not log answer text.
- Contributions are released under the project's [MIT License](LICENSE).
