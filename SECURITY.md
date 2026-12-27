# Security policy

## Reporting

Please report vulnerabilities through **Security → Report a vulnerability** on GitHub, not in a public issue. Use made-up data only.

## What to expect from the app

- Any local app or person can type into the answer field. Its author is not verified.
- With the Claude Code or Claude Desktop switch on, any program that runs as the same user can send text through a local socket. Other accounts cannot.
- The tool for Claude Desktop only accepts text to read. It opens no files or links and returns no data from your Mac.
- Submitted text is displayed or spoken. It is never run as a command.
- The secret filter is a last line of defense, not a guarantee.
- The app opens no network connection, with one exception: questions asked in the optional Claude panel go to `api.anthropic.com` over HTTPS. Redirects are refused, so the key and the question go to no other address.
- The API key is stored in the login keychain only. It is not written to logs, preferences or files.
- The microphone is off unless spoken questions are turned on, and then only open while the user holds the shortcut or uses the microphone button, for at most one minute. Speech is recognized on the Mac, and the sound is not stored or sent.
- Other windows are not read unless questions about the window in front are turned on and the Accessibility permission is given. Then one window is read each time a question is sent, and its text goes to the Claude API. Password fields and common password managers are skipped.
- Text of a window can contain instructions meant to mislead Claude. Claude is told not to follow them, but that is no guarantee. Without the option below, a wrong answer is the most it can cause, because Claude has no tools then.
- If the user also lets Claude click and type in that window, misleading text can make it propose a wrong step. No step is done without a click on its approval, which shows the name of the control as the app gives it and the whole text to be written. Fields for passwords and common card fields are not offered, and terminal apps, System Settings and script apps are never acted on. These lists cannot cover every app or field.
- Answers of the Claude panel are shown and read. They cannot run commands, and the only tools are the two for approved steps.
- No answer history is stored on disk.

Only the latest release receives fixes.
