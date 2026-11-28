# AI Shortcuts

A native Mac app for editing selected text with your own AI account. Select a passage in an editable field and double-tap **left Control** to polish it. AI Shortcuts shows a loading pill and replaces the selection as soon as the result is ready. Its menu bar icon spins while the action runs and shows a checkmark for three seconds after the text is replaced or copied. Press Escape while it’s working to cancel.

## Build and run

Requires macOS 14 or later and a current Xcode toolchain with Swift Package Manager.

```sh
swift test
./Scripts/build-app.sh
open ".build/AI Shortcuts.app"
```

For everyday use, install AI Shortcuts in Applications and use the same signing identity across builds so macOS can recognize its Accessibility permission. Set it once per checkout with `git config --local ditto.signingIdentity "Apple Development: Your Name (ID)"`, or override it with `CODE_SIGN_IDENTITY`. Without an identity the build is ad-hoc signed, and changing the binary can require a new permission grant. The package also opens in Xcode.

## First run

1. Choose a provider, or use **Set up later** to explore the app.
2. Click **Connect** to use an existing CLI session. If the CLI is missing, AI Shortcuts links to its installer and checks again when you return. ChatGPT and Claude report their sign-in status directly. Gemini and Grok use a short sample request to check the connection. When sign-in is needed, follow the provider’s browser flow, or use Terminal for Gemini. AI Shortcuts selects the connected account automatically.
3. At **Allow Accessibility**, click **Allow access** and enable AI Shortcuts in System Settings → Privacy & Security → Accessibility. Return to AI Shortcuts and click **Continue**. If macOS asks you to restart, reopen the same app bundle to resume setup.
4. If you connected an account, try the shortcut on the sample sentence. You can also defer Accessibility and enable it later in System Settings → Privacy & Security → Accessibility.

| Account | CLI |
| --- | --- |
| ChatGPT | [Codex CLI](https://developers.openai.com/codex/cli/) |
| Claude | [Claude Code](https://code.claude.com/docs/en/quickstart) |
| Gemini | [Gemini CLI](https://geminicli.com/docs/get-started/authentication/) |
| Grok | [Grok Build](https://docs.x.ai/build/overview) |

Use recent CLI versions with the headless options in `Provider.swift`. Available sign-in methods and usage limits depend on the provider. AI Shortcuts uses the authentication configured by that CLI. Closing the window leaves shortcuts running. The menu bar icon reopens AI Shortcuts.

## Actions

Polish starts on **left Control ×2**. Fix spelling, Expand, Simplify, and Take action use **Control–Option** plus **S**, **E**, **J**, and **A** respectively. Click a row to edit its prompt or record a different shortcut. Shortcuts apply while another app is active, so choose combinations that are free in the apps you use.

**Replace selected text** is checked by default. Uncheck it to copy the result to the clipboard automatically.

## How it works

SwiftUI draws the windows. AppKit provides the menu bar item and a nonactivating panel. The loading pill follows the source window and hides while you work in another window. A macOS event tap matches shortcuts. Accessibility provides the focused selection and its bounds. Before replacing text, AI Shortcuts checks the app, element, selected range, and text again. If the selection changes or the app disallows replacement, AI Shortcuts offers to copy the result. Secure fields and apps that do not expose a selection are unsupported.

AI Shortcuts stores actions and provider choices in UserDefaults. Each request passes the instruction and selected passage to the chosen provider CLI in a private temporary directory, which AI Shortcuts removes after the request. Provider-side processing and the CLI’s own storage follow that provider’s settings. There is no AI Shortcuts server or analytics.

## License

MIT. Provider marks are adapted from [Lobe Icons](https://github.com/lobehub/lobe-icons) under the included third-party license. Provider names and marks belong to their respective owners.

