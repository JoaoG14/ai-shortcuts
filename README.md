<img src="docs/images/app-icon.png" width="80" height="80" alt="">

# AI Shortcuts

Select text in a Mac app and double-tap **left Control**. AI Shortcuts polishes the selection and puts it back where you were typing.

<img src="docs/images/actions.png" width="560" alt="AI Shortcuts’ Actions window showing Polish, Fix spelling, Expand, Simplify, and Take action with their keyboard shortcuts.">

## Run it

Requires macOS 14 or later and Xcode with its command-line tools.

```sh
git clone https://github.com/JoaoG14/ai-shortcuts.git
cd ai-shortcuts
./Scripts/build-app.sh
open ".build/AI Shortcuts.app"
```

1. Connect an account through its CLI. Choose [ChatGPT](https://developers.openai.com/codex/cli/), [Claude](https://code.claude.com/docs/en/quickstart), [Gemini](https://geminicli.com/docs/get-started/authentication/), or [Grok](https://docs.x.ai/build/overview).
2. Allow **AI Shortcuts** in **System Settings → Privacy & Security → Accessibility** so it can read and replace selected text.
3. Select a sentence in an editable field and double-tap **left Control**. Press **Esc** to cancel while it’s working.

## Make it yours

Click an action to edit its prompt, record a shortcut, or choose its model and effort. Gemini uses the reasoning settings of the model or preset you select. Choose **New action** to add your own, like “Turn these notes into a checklist.” Uncheck **Replace selected text** to copy the result instead.

Close the window with **⌘W** or **Close Window** in the Dock menu. Shortcuts keep working, and you can reopen the window from the menu bar.

Your actions stay on your Mac. When you trigger a shortcut, the selected text and prompt go to your chosen provider through its CLI.

<details>
<summary>Development</summary>

Run the tests with `swift test`. For everyday use, move the built app to Applications. To keep its Accessibility permission across rebuilds, use the same signing identity each time.

```sh
git config --local ditto.signingIdentity "Apple Development: Your Name (ID)"
```

</details>

[MIT license](LICENSE) · [Provider icon credits](Sources/Ditto/Marks/LICENSE)
