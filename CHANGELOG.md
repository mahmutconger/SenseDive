# Changelog

Notable changes to SenseDive. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

### Changed

- The settings window has a sidebar with five pages: Answers, Voice, Claude panel, Connections and General. The separate windows for voices, pronunciations and shortcuts are gone, and their options are on these pages.
- The Answers page shows what is being read and has the playback buttons at the top. The answer uses the rest of the window, which can now be resized.
- Each connection has its own switch, its last answer and its instructions on the Connections page. The Claude panel can be set up without going through the setup.

## [0.3.0] - 2026-12-27

### Added

- A panel for asking Claude a question from any app with Control-Shift-Return. The answer is read while it is still being written. It is off by default, needs your own Claude API key, and has a monthly spending limit.
- Ask by speaking: hold Control-Shift-Return down, say the question and let go. Speech is recognized on your Mac. This is off by default and needs the microphone.
- Ask about the window in front: its text goes to Claude together with the question, such as "Summarize this page". This is off by default, needs the Accessibility permission, and can be turned off in the panel.
- Let Claude click and type in the window in front. Each step is shown first and only done after you approve it. It can press buttons, choose from pop-up menus, select a row and write in text fields. This is off by default. Password fields, terminal apps and System Settings are left out.
- Commands in the question panel, typed or spoken: stop, continue, read again, next or previous sentence, faster, slower and new topic. They work in Turkish and English, are not sent to the API and cost nothing.
- A guided setup in four steps: choose what you want to hear, connect it, choose a voice and try it. It opens at the first launch.
- Claude Desktop can send an answer to be read, through a local MCP tool. This is off by default. The setup adds it to Claude as an extension.
- Volume for the voice, relative to the volume of your Mac.
- Choose your own keys for pausing and for skipping sentences.
- The panel opens where you left it. If that display is gone, it opens at its usual place.
- Larger or smaller text for the answer, in the settings window and in the panel.
- The setup shows how long the answer took to be typed, and how long it took from Return to the start of speech.
- More Turkish reading rules: dollars, euros and pounds, amounts such as "5 milyon TL", file sizes and speeds, minutes and seconds, Roman numerals as in "XIX. yüzyıl", and ranges as in "2019-2023 arasında".
- Claude Code answers can have their own voice for each language. By default they use the same one.
- A stopped answer can go on from the sentence where it stopped, also after the audio device changed. "Read again" still starts from the beginning.
- Read from any sentence by right-clicking it in the settings window.
- File paths are read as the file name only, without folders and line numbers.
- Mute automatic reading for 30 minutes, one hour or two hours. It also stays on after a restart of the app.
- The last step of the setup shows whether answers arrive, and can check SenseDive's side of the Claude Code connection.
- Final answers of Claude Code can be read too, through a plugin with a Stop hook. This is off by default and needs one command. Such an answer waits if another one is being read.
- Headings and list items are read line by line instead of running into each other.
- Markdown tables are read row by row, with the column name before each value. This also works when the whole table arrives on one line or each row is submitted on its own.
- The status line says when code or a bare link was left out of the reading.
- The last ten answers can be shown and read again from the settings window. They are only kept in memory and are cleared at the same moments as before, such as when the screen locks.
- Six reading languages, each with its own voice: Turkish, English, German, French, Spanish and Italian. Answers that are clearly in another language than the main one are read with the voice for it. Short or unclear ones are read in the main language. Turkish stays the main language unless you change it, and the voice you chose before is kept.
- The sentence being read is marked in the settings window, which scrolls along. The panel shows that sentence instead of the beginning of the answer.
- Skip to the previous or next sentence, from the panel, the menu bar or with Control-Shift-Command and an arrow key. These keys are only taken while an answer is read.
- Your own pronunciations for names and foreign words. Only the spoken copy changes.
- SenseDive can open when you log in. It then waits in the menu bar until Skydive opens. The setting is off by default.
- An English interface. SenseDive follows the language of your Mac: Turkish if you prefer it, otherwise English. The "Yanıt" field and the custom instruction stay the same in both.
- Pause and resume, from the panel, the menu bar or with Control-Shift-Space in any app. When nothing is being read, the shortcut reads the last answer again. It can be turned off and needs no permission.
- The voice list marks enhanced and premium voices.
- The answer field has a green outline while it receives typing.
- SenseDive returns to the app you were using a few seconds after an answer is submitted. It waits longer if a key is pressed, and stays if you click the panel or a draft is in the field.
- Turkish reading rules for dates, times, lira amounts, large numbers, percentages, negative numbers, units and common abbreviations. The text on screen does not change.
- The Turkish reading rules are a separate library, `TurkishSpeechText`, with its test sentences in a JSON file.
- Voices installed while the app runs appear in the list.
- A brake against echo loops: after three automatic reads within a minute, the next answer is kept but not read. It does not apply to wired headphones.
- The settings window warns when sound goes to speakers.
- The custom instruction now asks for `[son]` at the end of each answer. The app removes the mark and warns when an answer arrives without it. **Replace the instruction in Skydive to use this.** The old one keeps working without the warning.

### Changed

- When Skydive closes, only its own answers are cleared.
- Paragraphs submitted one after another, less than four seconds apart, are read in order as one answer. Before, each one cut off the one before it. The same text sent twice in a row that quickly is read once.
- Answers are read sentence by sentence.
- If a paragraph is refused, the paragraphs that follow it right away are ignored too.

### Fixed

- The insertion point left the field after each answer, so the next one could be lost if it was typed without a click.
- Hiding the app with Command-H left the panel marked as visible, and the panel did not appear when Skydive opened.

### Known limits

- Most of this version has only been tried on the developer's Mac without the real services. Not tried yet: the question panel with the real Claude API, spoken questions with a real microphone, reading and steps in windows of other apps with the real Accessibility permission, and the extension and the plugin in real Claude sessions.
- Delivery by Skydive has not been measured again with the new instruction in longer series.
- Steps cannot open menus inside menus or the menu bar, open a row with a double click, or drag.

## [0.2.1] - 2026-12-25

### Added

- MIT License

### Fixed

- Opening the app again while it runs brought the settings window forward. It now brings the answer field forward if the panel is open. A hidden panel stays hidden, and the settings window opens instead.

### Known limits

- Opening the app again while another app is in full screen takes you back to the desktop. The panel is already visible over the full screen app, so it does not need to be reopened there.
- One typed question right after a Skydive restart was delivered and read. Voice commands and longer series are still not measured.

## [0.2.0] - 2026-12-25

### Added

- Session counts of received, read and refused answers in the settings window. Answer text is never recorded.
- "Ses hazırlanıyor" (preparing speech) status until the system reports that speech began, and an error if it does not begin within 10 seconds

### Changed

- Answers over 4,000 characters are kept and can be read on request instead of being lost.
- The secret filter needs a value next to a label such as "password". Explanations about passwords and bare years are no longer refused. A password without digits written in plain prose can pass.
- The setup steps say where Skydive keeps its own custom instructions and how to check that it knows them.
- The app is now called SenseDive everywhere, including the panel title. **Update the Skydive custom instruction** when you upgrade from 0.1.0.
- New bundle identifier `io.github.mahmutconger.SenseDive`. Mode, voice and speed settings start fresh.
- The app comes to the front at launch, even when it is opened in the background.

### Fixed

- The answer panel was hidden while another app was in full screen.
- A Return sent through accessibility was added to the draft as a line break and did not submit it.
- An unsent draft could join the next answer. A draft left alone for 30 seconds is now selected on focus and replaced by new text.
- Changing the reply mode while text was arriving cut off its beginning.
- A refused answer stopped the one being read, and the older answer looked like the new one.
- The display could sleep during a long answer, which stopped speech and cleared the answer.
- An audio device change could hide the last error message.
- Uppercase Turkish labels such as "ŞİFRE" bypassed the secret filter.

### Known limits

- Checked live with six typed questions in one Skydive run. All six answers arrived and were read. Delivery right after a Skydive restart, voice commands and longer series are not measured.
- Full screen support was found by measurement on macOS 27 and has not been checked on macOS 26.
- Opening the app again while it runs shows the settings window, not the answer field.

## [0.1.0] - 2026-12-25

First public version. Source only.

### Added

- Floating answer panel that ChatGPT Skydive can type into
- Text, voice and combined reply modes
- On-device Turkish speech with voice and speed settings
- Spoken copy without Markdown marks, fenced code or raw URLs
- Basic secret filter and a 4,000 character limit
- Menu bar control and automatic panel display when Skydive opens

### Known limits

- Verified end to end with a single natural question
- Long answers, repeated sessions, voice commands and speaker echo are not measured

[Unreleased]: https://github.com/mahmutconger/SenseDive/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/mahmutconger/SenseDive/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/mahmutconger/SenseDive/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/mahmutconger/SenseDive/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/mahmutconger/SenseDive/releases/tag/v0.1.0
