/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module

/-! Cast's stylesheet as plain text: zero-specificity `:where(...)` rules over
`--verso-*` design tokens, which fall back to VS Code theme variables and then
to `light-dark(...)` pairs. No imports, so a static HTML emitter can ship the
same sheet as React. Hosts own `color-scheme`. -/
public section
namespace VersoCast.Renderer.Style

def vscodeColor (name light dark : String) : String :=
  "var(--vscode-" ++ name ++ ", light-dark(" ++ light ++ ", " ++ dark ++ "))"

/-- A `--verso-*` design token falling back to a VS Code theme variable and
then `light-dark(...)`. Reading `--verso-*` directly (rather than redefining
it on `.vir-verso-document`) lets overrides on any ancestor take effect. -/
def versoToken (versoName vscodeName light dark : String) : String :=
  "var(--verso-" ++ versoName ++ ", " ++ vscodeColor vscodeName light dark ++ ")"

def border (color : String) : String :=
  "1px solid " ++ color

def foreground : String := versoToken "text" "editor-foreground" "#24292f" "#e6edf3"
def muted : String := versoToken "muted" "descriptionForeground" "#57606a" "#9198a1"
def background : String := versoToken "surface" "editor-background" "#ffffff" "#0d1117"
def codeBackground : String := versoToken "code-bg" "textCodeBlock-background" "#f6f8fa" "#161b22"
def borderColor : String := versoToken "border-soft" "panel-border" "#d0d7de" "#3d444d"
def linkColor : String := "var(--verso-link, var(--vscode-textLink-foreground, LinkText))"
def linkActiveColor : String := "var(--verso-link-active, var(--vscode-textLink-activeForeground, LinkText))"
def focusColor : String := versoToken "focus" "focusBorder" "#0969da" "#4493f8"
def changeColor : String := versoToken "change" "editorGutter-modifiedBackground" "#bf8700" "#d29922"
/-- Prose and monospace families and sizes shared by plain and highlighted code. -/
def proseFamily : String :=
  "var(--verso-font-prose, Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, Segoe UI, sans-serif)"
def monoFamily : String :=
  "var(--verso-font-mono, var(--vscode-editor-font-family, ui-monospace, SFMono-Regular, Menlo, Consolas, monospace))"
def codeBlockSize : String := "var(--verso-code-font-size, var(--vscode-editor-font-size, 0.88em))"
def codeLineHeight : String := "var(--verso-code-line-height, 1.45)"
def inlineCodeSize : String := "var(--verso-inline-code-font-size, 0.92em)"
def blockGap : String := "var(--verso-block-gap, 10px)"
def radius : String := "var(--verso-radius, 6px)"

def tokenKeywordColor : String := versoToken "token-keyword" "symbolIcon-keywordForeground" "#8250df" "#d2a8ff"
def tokenNameColor : String := versoToken "token-name" "symbolIcon-functionForeground" "#0969da" "#79c0ff"
def tokenLiteralColor : String := versoToken "token-literal" "symbolIcon-stringForeground" "#0a7a48" "#7ee787"
def tokenCommentColor : String := "var(--verso-token-comment, " ++ muted ++ ")"

def errorColor : String := versoToken "error" "errorForeground" "#cf222e" "#ff7b72"
def warningColor : String := versoToken "warning" "editorWarning-foreground" "#9a6700" "#d29922"
def infoColor : String := versoToken "info" "editorInfo-foreground" "#0969da" "#58a6ff"

/-- Token hovers: VS Code's hover widget colours, and the highlight of the
token a hover belongs to. -/
def hoverBackground : String := versoToken "hover-bg" "editorHoverWidget-background" "#ffffff" "#161b22"
def hoverForeground : String := versoToken "hover-text" "editorHoverWidget-foreground" "#24292f" "#e6edf3"
def hoverBorder : String := versoToken "hover-border" "editorHoverWidget-border" "#d0d7de" "#3d444d"
def hoverHighlight : String :=
  versoToken "token-hover" "editor-hoverHighlightBackground" "rgb(9 105 218 / 0.12)" "rgb(56 139 253 / 0.22)"
/-- How long the pointer rests on a token before its hover shows. -/
def hoverDelay : String := "var(--verso-hover-delay, 300ms)"

/-- Relative sizes for h1–h6, so sections keep a visible hierarchy and
scale with the host's font size. -/
def headingSizes : List String := ["1.45em", "1.25em", "1.1em", "1em", "0.92em", "0.85em"]

/-- Token colours by the class words of SubVerso's `Token.Kind.cssClass`, the
markup Verso's own HTML emits (`<span class="{cssClass} token">` inside
`code.hl.lean`), so Verso themes and Cast colour the same tokens. `typed` and
`unknown` tokens stay plain. -/
def tokenColors : List (String × List String) := [
  (tokenKeywordColor, ["keyword", "delim", "sort", "option"]),
  (tokenLiteralColor, ["literal", "level-const"]),
  (tokenCommentColor, ["comment", "doc-comment"]),
  (tokenNameColor, ["var", "wildcard", "const", "level-var", "level-op", "module-name", "punctuation"])
]

/-- Element selectors use `:where(...)`. The caption's `::before` follows
the selector, so a host class can override any rule without `!important`. -/
def rules : List String := [
  -- Document chrome (card) vs bare embedded snippet chrome.
  ":where(.vir-verso-document) { display: grid; gap: " ++ blockGap ++ "; min-width: 0; " ++
    "padding: 10px 12px; border: " ++ border borderColor ++ "; border-radius: " ++ radius ++
    "; background: " ++ background ++ "; color: " ++ foreground ++ "; font-family: " ++ proseFamily ++
    "; overflow-wrap: anywhere; }",
  ":where(.vir-verso-bare) { display: grid; gap: " ++ blockGap ++
    "; min-width: 0; color: inherit; overflow-wrap: anywhere; }",
  ":where(.vir-verso-part) { display: grid; gap: " ++ blockGap ++ "; min-width: 0; }",
  -- Block margins belong to grid containers; list items, descriptions and cells space children.
  ":where(.vir-verso-document, .vir-verso-bare) :where(p, pre, ul, ol, dl, dd, blockquote, figure, h1, h2, h3, h4, h5, h6) { margin: 0; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(li, dd, th, td) > * + * { margin-top: 0.5em; }"
  ] ++ headingSizes.zipIdx.map (fun (size, index) =>
    s!":where(.vir-verso-document, .vir-verso-bare) :where(h{index + 1}) " ++
    "{ font-size: " ++ size ++ "; line-height: 1.3; }") ++ [
  ":where(.vir-verso-document, .vir-verso-bare) :where(p) { line-height: 1.5; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(ul, ol) { display: grid; gap: 6px; padding-left: 1.5rem; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(li) { padding-left: 0.15rem; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(blockquote) { display: grid; gap: 8px; padding: 2px 0 2px 12px; border-left: " ++
    border borderColor ++ "; color: " ++ muted ++ "; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(dl) { display: grid; grid-template-columns: fit-content(40%) minmax(0, 1fr); gap: 6px 10px; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(dt) { font-weight: 700; }",
  -- Inline code & code blocks.
  ":where(.vir-verso-document, .vir-verso-bare, .vir-verso-inline) :where(code) { padding: 0.08em 0.3em; border-radius: 3px; background: " ++
    codeBackground ++ "; font-family: " ++ monoFamily ++ "; font-size: " ++ inlineCodeSize ++ "; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(pre) { padding: 9px 10px; overflow: auto; border-radius: 5px; background: " ++
    codeBackground ++ "; color: " ++ foreground ++ "; font-family: " ++ monoFamily ++ "; font-size: " ++
    codeBlockSize ++ "; line-height: " ++ codeLineHeight ++ "; white-space: pre; }",
  ":where(.vir-verso-document, .vir-verso-bare, .vir-verso-inline) :where(:not(pre) > code.hl.lean) { white-space: pre-wrap; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(pre > code) { padding: 0; border-radius: 0; background: transparent; font-size: inherit; }",
  -- Math, footnotes, images, links.
  ":where(.vir-verso-math.inline) { padding: 0 0.08em; font-family: KaTeX_Main, Cambria Math, STIX Two Math, serif; font-size: 1.02em; white-space: pre-wrap; }",
  ":where(.vir-verso-math.display) { display: block; padding: 8px 10px; overflow-x: auto; border-radius: 5px; background: " ++
    codeBackground ++ "; font-family: KaTeX_Main, Cambria Math, STIX Two Math, serif; font-size: 1.02em; line-height: 1.5; text-align: center; white-space: pre-wrap; }",
  ":where(.vir-verso-footnote > span) { margin-inline: 0.25em; color: " ++ muted ++ "; font-size: 0.9em; }",
  ":where(.vir-verso-document, .vir-verso-bare, .vir-verso-inline) :where(img) { max-width: 100%; }",
  ":where(.vir-verso-document, .vir-verso-bare, .vir-verso-inline) :where(a) { color: " ++ linkColor ++ "; }",
  ":where(.vir-verso-document, .vir-verso-bare, .vir-verso-inline) :where(a:hover) { color: " ++ linkActiveColor ++ "; }",
  -- Focus, change, and label decorations.
  ":where(.vir-verso-document, .vir-verso-bare) :where(.vir-verso-block-focused) { outline: 2px solid " ++
    focusColor ++ "; outline-offset: 2px; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(.vir-verso-block-changed) { box-shadow: -7px 0 0 -4px " ++
    changeColor ++ "; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where([data-verso-label])::before { content: attr(data-verso-label); display: block; " ++
    "font-size: 0.75em; font-weight: 600; letter-spacing: 0.04em; text-transform: uppercase; color: " ++ muted ++ "; }",
  -- Unsupported extension fallbacks.
  ":where(span.vir-verso-extension-unsupported) { text-decoration-line: underline; text-decoration-style: dotted; text-decoration-color: " ++
    muted ++ "; text-underline-offset: 0.2em; }",
  ":where(code.vir-verso-extension-unsupported), :where([data-verso-kind=\"unsupported-extension\"] > code) { margin-inline: 0.2em; color: " ++
    muted ++ "; font-family: " ++ monoFamily ++ "; font-size: 0.78em; }",
  ":where([data-verso-kind=\"unsupported-extension\"]) { display: grid; gap: 8px; padding: 7px 9px; border: " ++
    border borderColor ++ "; border-radius: 5px; color: " ++ muted ++ "; }",
  -- Host components that failed to render (`verso-cast/boundary`'s default fallback).
  ":where([data-verso-kind=\"host-error\"]) { display: block; padding: 4px 9px; color: " ++ errorColor ++
    "; border-left: 3px solid " ++ errorColor ++ "; }",
  ":where(span[data-verso-kind=\"host-error\"]) { display: inline; padding: 0 4px; border-left-width: 2px; }",
  ":where([data-verso-kind=\"host-error\"] > button) { margin-inline-start: 0.4em; font: inherit; font-size: 0.85em; }",
  -- Tables.
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-kind=\"table\"]) { border-collapse: collapse; margin: 12px auto; max-width: 100%; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-table-alignment=\"left\"]) { margin: 12px auto 12px 0; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-table-alignment=\"right\"]) { margin: 12px 0 12px auto; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-kind=\"table\"] :is(th, td)) { padding: 6px 10px; text-align: left; vertical-align: top; border: " ++
    border borderColor ++ "; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-kind=\"table\"] th) { font-weight: 600; background: " ++
    codeBackground ++ "; }"
  ] ++ tokenColors.map (fun (color, classes) =>
    ":where(" ++ ", ".intercalate (classes.map (".hl.lean .token." ++ ·)) ++ ") { color: " ++ color ++ "; }") ++ [
  -- Compiler diagnostics.
  ":where([data-verso-message-severity=\"error\"]) { color: " ++ errorColor ++ "; border-left: 3px solid " ++
    errorColor ++ "; padding-left: 10px; white-space: pre-wrap; }",
  ":where([data-verso-message-severity=\"warning\"]) { color: " ++ warningColor ++ "; border-left: 3px solid " ++
    warningColor ++ "; padding-left: 10px; white-space: pre-wrap; }",
  ":where([data-verso-message-severity=\"info\"]) { color: " ++ infoColor ++ "; border-left: 3px solid " ++
    infoColor ++ "; padding-left: 10px; white-space: pre-wrap; }",
  -- Token hovers (`Highlighting.Highlighter`). The default popover sits in the code
  -- element, at the end of its text unless anchor positioning places it at
  -- its token; it, and its token's highlight, show once the pointer has
  -- rested for `hoverDelay`. Leave room for a line of code near the viewport
  -- midpoint so at least one vertical placement fits without covering it.
  ":where([data-verso-hover-popover]) { position: absolute; z-index: 1000; display: block; box-sizing: border-box; " ++
    "width: max-content; max-width: min(36rem, calc(100vw - 16px)); max-height: min(20rem, calc(50vh - 1.5rem)); overflow: auto; " ++
    "margin: 0; padding: 6px 9px; border: " ++ border hoverBorder ++ "; border-radius: " ++ radius ++ "; background: " ++
    hoverBackground ++ "; color: " ++ hoverForeground ++ "; box-shadow: 0 4px 12px rgb(0 0 0 / 0.18); font-family: " ++
    proseFamily ++ "; font-size: 0.85rem; font-style: normal; font-weight: 400; line-height: 1.45; text-align: start; " ++
    "white-space: normal; animation: vir-verso-hover-in 0s " ++ hoverDelay ++ " both; }",
  ":where([data-verso-hover-popover] > .sep) { display: block; margin-block: 6px; border-top: " ++ border hoverBorder ++ "; }",
  ":where([data-verso-hover-popover] > code) { display: block; padding: 0; background: transparent; font-family: " ++
    monoFamily ++ "; font-size: 0.95em; white-space: pre-wrap; }",
  ":where([data-verso-hover-popover] > .docstring) { display: block; white-space: pre-wrap; }",
  ":where([data-verso-hover-popover] > .docstring > .vir-verso-bare) { white-space: normal; grid-template-columns: minmax(0, 1fr); }",
  ":where([data-verso-hover-popover] > .docstring > .vir-verso-bare :not(pre) > code) { white-space: pre-wrap; }",
  "@keyframes vir-verso-hover-in { from { visibility: hidden; } }",
  "@keyframes vir-verso-hover-mark { from { background: transparent; } }",
  -- Anchor names stay within their code element; clickable tokens point.
  ":where(code.hl.lean[data-verso-hovers]) { anchor-scope: all; }",
  ":where(.hl.lean [data-verso-token-action]) { cursor: pointer; }",
  ":where(.hl.lean [data-verso-token-index]:focus-visible) { outline: 2px solid " ++
    focusColor ++ "; outline-offset: 1px; border-radius: 2px; }",
  -- Keep the delay off as focus moves from the token into a host control.
  ":where([data-verso-keyboard] > [data-verso-hover-popover], [data-verso-hover-portal=keyboard]) { animation: none; }",
  -- Keep the floating surface offscreen until VIR measures and positions it.
  ":where([data-verso-hover-portal]) { position: fixed; top: -100vh; left: -100vw; }",
  ":where([data-verso-hover-anchor]) { padding-block: 0.25em; border-radius: 2px; background: " ++
    hoverHighlight ++ "; animation: vir-verso-hover-mark 0s " ++ hoverDelay ++ " both; }",
  ":where([data-verso-keyboard] > [data-verso-hover-anchor]) { animation: none; }",
  -- Fixed, so fallbacks flip against the viewport, not a scrolling ancestor.
  "@supports (anchor-name: --verso) { :where([data-verso-hover-popover]:not([data-verso-hover-portal])) { position: fixed; " ++
    "position-anchor: --verso-hover; position-area: block-end span-inline-end; " ++
    "position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline; } }"
]

/-- The shared stylesheet, one rule per line. -/
def sheet : String := "\n".intercalate rules

/-- The stylesheet's hoisting/deduplication id. React keeps the first sheet with
a given id on a page, so the id follows the content (FNV-1a over its characters):
two Cast builds with different sheets never share an id. -/
def sheetId : String :=
  let hash := sheet.foldl (fun (h : UInt32) c => (h ^^^ c.val) * 16777619) 2166136261
  "vir-verso-cast-" ++ String.ofList (Nat.toDigits 16 hash.toNat)

end VersoCast.Renderer.Style
