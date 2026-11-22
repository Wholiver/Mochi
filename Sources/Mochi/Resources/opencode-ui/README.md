# OpenCode prompt UI

Runtime frontend for the notch composer. Only `prompt-input.html` is loaded by `NotchMultilineEditor`.

| File | Role |
|------|------|
| `prompt-input.html` | Contenteditable editor (text, pills, keyboard, paste) |
| `theme/oc-2.json` | OC-2 dark tokens mirrored by `OpenCodeTheme.swift` |

Swift bridge: `Sources/Mochi/UI/NotchMultilineEditor.swift`  
Composer chrome: `Sources/Mochi/UI/OpenCodePromptBar.swift`

Native AppKit owns file-URL drops (`PromptWKWebView`); the HTML only renders pills and text.
