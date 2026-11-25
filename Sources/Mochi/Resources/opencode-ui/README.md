# OpenCode prompt UI

Runtime frontend for the notch composer. Loaded by `NotchMultilineEditor`.

| File | Role |
|------|------|
| `prompt-input.html` | Native `<textarea>` + pills. Caret/IME/newline = browser. Grow/wide = [Beautiful UI PromptBar](https://www.beautifului.dev/) measure + [autosize](https://github.com/jackmoore/autosize). |
| `autosize.min.js` | jackmoore/autosize (MIT), inlined for WKWebView. |
| `theme/oc-2.json` | OC-2 dark tokens mirrored by `OpenCodeTheme.swift` |

Layout algorithm (Beautiful UI / BoringUI MIT): unconstrained `#measure` width vs cached inline slot → `wide`; `scrollHeight` → pixel `height` to Swift (no discrete line jumps).

Swift bridge: `Sources/Mochi/UI/NotchMultilineEditor.swift`  
Composer chrome: `Sources/Mochi/UI/OpenCodePromptBar.swift`
