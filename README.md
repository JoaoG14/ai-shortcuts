<img src="docs/images/app-icon.png" width="80" height="80" alt="">

# AI Shortcuts

**English** · [Português (Brasil)](README.pt-BR.md)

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

1. Connect an account through its CLI. Choose [ChatGPT](https://developers.openai.com/codex/cli/), [Claude](https://code.claude.com/docs/en/quickstart), [Gemini](https://geminicli.com/docs/get-started/authentication/), or [Grok](https://docs.x.ai/build/overview). **More providers** adds DeepSeek, OpenCode, Qwen, Ollama, Copilot, and Mistral.
2. Allow **AI Shortcuts** in **System Settings → Privacy & Security → Accessibility** so it can read and replace selected text.
3. Select a sentence in an editable field and double-tap **left Control**. Press **Esc** to cancel while it’s working.

## Make it yours

Tap **Tab twice** in an editable field to **Continue writing**. With no text selected, it inserts a short continuation at the cursor. Keep typing to cancel, or press **⌘Z** after insertion to undo it.

Press **Control–Option–O** to open the selection in a session with your default provider. The action appears as **Open in Codex**, **Open in Claude Code**, or the corresponding CLI name.

Click an action to edit its prompt, record a shortcut, or choose its model and effort. Leave the prompt blank to use the selected text as the request. Use **Provider** to follow the default account or choose a connected CLI for that action. The editor loads models from your CLI and shows the effort levels available for the selected model. A built-in list is available when the CLI catalog cannot be read. Choose **New action** to add your own, like “Turn these notes into a checklist.” Choose **Replace text**, **Copy result**, **Insert at cursor**, or **Open session**. Replace text copies the result to the clipboard when the selection is read-only, such as a passage on a web page. Copy result puts the generated text on the clipboard. Open session starts a fresh conversation with the action prompt and selected passage. **Settings → Terminal app** lists the supported terminals installed on your Mac (Terminal, Ghostty, and iTerm2). Each conversation starts in its own folder under `~/Library/Application Support/AI Shortcuts/Sessions/`.

An **Insert at cursor** action can share a shortcut with one selection action. With text highlighted, the shortcut runs **Replace text**, **Copy result**, or **Open session**, depending on the action you assigned. With a caret, it runs **Insert at cursor**.

Press **Option–Shift–4** for **Transcribe screenshot**. Drag over text anywhere on screen. AI Shortcuts sends the selected area to your provider and copies the transcription. Press **Esc** to cancel the selection. Edit the action to change its prompt, provider, or shortcut.

The editor’s **Input** menu also lets you include the active window with a text action, or use a screen area as the only input for a **Copy result** action. macOS asks for Screen Recording permission on first use. ChatGPT, Claude, Gemini, Qwen, and OpenCode receive the image and need an image-capable model. For other providers, AI Shortcuts recognizes the text locally and sends it to the model.

**Settings → Shortcut toasts** controls the success and error banners at the top of the screen.

Close the window with **⌘W** or **Close Window** in the Dock menu. Shortcuts keep working, and you can reopen the window from the menu bar.

Your actions stay on your Mac. When you trigger a shortcut, the selected text (or nearby paragraph text for insertion) and prompt go to your chosen provider through its CLI.

## Computer use (beta)

Turn on **Settings → Computer use** and choose **Install** to download [Cua Driver](https://github.com/trycua/cua) (69 MB). AI Shortcuts verifies the download and installs it privately under `~/Library/Application Support/AI Shortcuts/CuaDriver/`. The beta starts off. Other shortcuts use no driver.

Choose **New action → Computer use**, describe the task, and record a shortcut. For example, “Fill the empty fields using my studio name Example Studio and city São Paulo. Leave the rest blank.” Press the shortcut in the target window. You can switch apps while it works. Keep the original tab open. Press **Esc** or choose **Stop Computer use** in the menu bar to cancel.

AI Shortcuts sends the prompt and accessible text and controls from that window to your chosen provider. It skips recognized secure fields and requests no screenshot. Use it only in windows you're comfortable sharing. Computer use can write to text fields, scroll, and click named controls with your approval. It stops if it cannot verify a write. Custom controls and some web editors may be unsupported.

Turning the beta off stops the current task and pauses saved Computer use shortcuts. The private driver stays installed for next time.

<details>
<summary>Development</summary>

Run the tests with `swift test`. For everyday use, move the built app to Applications. To keep its Accessibility permission across rebuilds, use the same signing identity each time.

```sh
git config --local ditto.signingIdentity "Apple Development: Your Name (ID)"
```

</details>

[MIT license](LICENSE) · [Provider icon credits](Sources/Ditto/Marks/LICENSE)
