/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Vir.React
public import VersoCast.JsStrings

/-! Zero-specificity CSS stylesheet and `--verso-*` theming tokens.

Visual defaults live in `Style.sheet` wrapped in `:where(...)` selectors
reading `--verso-*` custom properties (falling back to `--vscode-*` and then
`light-dark(...)`). Inline `style` props are avoided on rendered elements so
host stylesheets can override any rule with a single class selector, and
`color-scheme` is never forced inline so light-only hosts remain light under OS
dark mode. -/
public section
namespace VersoCast.Renderer
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

namespace Style

/-- A VS Code theme variable whose browser fallback follows the host's
inherited `color-scheme`. -/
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
def faint : String := versoToken "faint" "disabledForeground" "#8c959f" "#6e7681"
def background : String := versoToken "surface" "editor-background" "#ffffff" "#0d1117"
def surfaceMuted : String := versoToken "surface-muted" "textBlockQuote-background" "#f6f8fa" "#161b22"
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

/-- Relative sizes for h1–h6, so sections keep a visible hierarchy and
scale with the host's font size. -/
def headingSizes : Array String := #["1.45em", "1.25em", "1.1em", "1em", "0.92em", "0.85em"]

/-- Zero-specificity shared stylesheet rendered once per page through React's
hoisted `<style>`. Every visual default uses `:where(...)` so any single host
class selector overrides it without `!important`. `color-scheme` is inherited
from the host (never set inline or forced to `light dark`). -/
def sheet : String := String.intercalate "\n" [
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
  ":where(.vir-verso-document, .vir-verso-bare) :where(li, dd, th, td) > * + * { margin-top: 0.5em; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(h1) { font-size: 1.45em; line-height: 1.3; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(h2) { font-size: 1.25em; line-height: 1.3; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(h3) { font-size: 1.1em; line-height: 1.3; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(h4) { font-size: 1em; line-height: 1.3; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(h5) { font-size: 0.92em; line-height: 1.3; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(h6) { font-size: 0.85em; line-height: 1.3; }",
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
  ":where(.vir-verso-document, .vir-verso-bare) :where([data-verso-label]::before) { content: attr(data-verso-label); display: block; " ++
    "font-size: 0.75em; font-weight: 600; letter-spacing: 0.04em; text-transform: uppercase; color: " ++ muted ++ "; }",
  -- Unsupported extension fallbacks.
  ":where(span.vir-verso-extension-unsupported) { text-decoration-line: underline; text-decoration-style: dotted; text-decoration-color: " ++
    muted ++ "; text-underline-offset: 0.2em; }",
  ":where(code.vir-verso-extension-unsupported), :where([data-verso-kind=\"unsupported-extension\"] > code) { margin-inline: 0.2em; color: " ++
    muted ++ "; font-family: " ++ monoFamily ++ "; font-size: 0.78em; }",
  ":where([data-verso-kind=\"unsupported-extension\"]) { display: grid; gap: 8px; padding: 7px 9px; border: " ++
    border borderColor ++ "; border-radius: 5px; color: " ++ muted ++ "; }",
  -- Tables.
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-kind=\"table\"]) { border-collapse: collapse; margin: 12px auto; max-width: 100%; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-table-alignment=\"left\"]) { margin: 12px auto 12px 0; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-table-alignment=\"right\"]) { margin: 12px 0 12px auto; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-kind=\"table\"] :is(th, td)) { padding: 6px 10px; text-align: left; vertical-align: top; border: " ++
    border borderColor ++ "; }",
  ":where(.vir-verso-document, .vir-verso-bare) :where(table[data-verso-kind=\"table\"] th) { font-weight: 600; background: " ++
    codeBackground ++ "; }",
  -- Highlighted Lean tokens (zero-specificity, keyed by semantic `data-verso-token-kind`).
  ":where([data-verso-token=\"true\"][data-verso-token-kind=\"keyword\"], [data-verso-token=\"true\"][data-verso-token-kind=\"delim\"], " ++
    "[data-verso-token=\"true\"][data-verso-token-kind=\"sort\"], [data-verso-token=\"true\"][data-verso-token-kind=\"option\"]) { color: " ++
    tokenKeywordColor ++ "; }",
  ":where([data-verso-token=\"true\"][data-verso-token-kind=\"str\"], [data-verso-token=\"true\"][data-verso-token-kind=\"strInterpolation\"], " ++
    "[data-verso-token=\"true\"][data-verso-token-kind=\"char\"], [data-verso-token=\"true\"][data-verso-token-kind=\"num\"], " ++
    "[data-verso-token=\"true\"][data-verso-token-kind=\"levelConst\"]) { color: " ++ tokenLiteralColor ++ "; }",
  ":where([data-verso-token=\"true\"][data-verso-token-kind=\"docComment\"], [data-verso-token=\"true\"][data-verso-token-kind=\"lineComment\"], " ++
    "[data-verso-token=\"true\"][data-verso-token-kind=\"blockComment\"], [data-verso-token=\"true\"][data-verso-token-kind=\"commentDelim\"]) { color: " ++
    tokenCommentColor ++ "; }",
  ":where([data-verso-token=\"true\"][data-verso-token-kind=\"const\"], [data-verso-token=\"true\"][data-verso-token-kind=\"anonCtor\"], " ++
    "[data-verso-token=\"true\"][data-verso-token-kind=\"var\"], [data-verso-token=\"true\"][data-verso-token-kind=\"wildcard\"], " ++
    "[data-verso-token=\"true\"][data-verso-token-kind=\"levelVar\"], [data-verso-token=\"true\"][data-verso-token-kind=\"levelOp\"], " ++
    "[data-verso-token=\"true\"][data-verso-token-kind=\"moduleName\"], [data-verso-token=\"true\"][data-verso-token-kind=\"operator\"], " ++
    "[data-verso-token=\"true\"][data-verso-token-kind=\"bracket\"], [data-verso-token=\"true\"][data-verso-token-kind=\"separator\"]) { color: " ++
    tokenNameColor ++ "; }",
  -- Compiler diagnostics.
  ":where([data-verso-message-severity=\"error\"]) { color: " ++ errorColor ++ "; border-left: 3px solid " ++
    errorColor ++ "; padding-left: 10px; white-space: pre-wrap; }",
  ":where([data-verso-message-severity=\"warning\"]) { color: " ++ warningColor ++ "; border-left: 3px solid " ++
    warningColor ++ "; padding-left: 10px; white-space: pre-wrap; }",
  ":where([data-verso-message-severity=\"info\"]) { color: " ++ infoColor ++ "; border-left: 3px solid " ++
    infoColor ++ "; padding-left: 10px; white-space: pre-wrap; }"
]

/-- The stylesheet's hoisting/deduplication id. React keeps the first sheet with
a given id on a page, so the id follows the content (FNV-1a over its characters):
two Cast builds with different sheets never share an id. -/
def sheetId : String :=
  let hash := sheet.foldl (fun (h : UInt32) c => (h ^^^ c.val) * 16777619) 2166136261
  "vir-verso-cast-" ++ String.ofList (Nat.toDigits 16 hash.toNat)

-- Standard elements are styled by zero-specificity rules in `sheet`; these
-- helpers remain empty objects for callers that pass them as `style` props.
def document : ReactM (Js Props) := Js.Object.empty
def part : ReactM (Js Props) := Js.Object.empty
def heading (_fontSize : String) : ReactM (Js Props) := Js.Object.empty
def paragraph : ReactM (Js Props) := Js.Object.empty
def list : ReactM (Js Props) := Js.Object.empty
def listItem : ReactM (Js Props) := Js.Object.empty
def blockquote : ReactM (Js Props) := Js.Object.empty
def descriptionList : ReactM (Js Props) := Js.Object.empty
def descriptionTerm : ReactM (Js Props) := Js.Object.empty
def descriptionValue : ReactM (Js Props) := Js.Object.empty
def inlineCode : ReactM (Js Props) := Js.Object.empty
def codeBlock : ReactM (Js Props) := Js.Object.empty
def mathInline : ReactM (Js Props) := Js.Object.empty
def mathDisplay : ReactM (Js Props) := Js.Object.empty
/-- A set-off container for primary content, such as docstrings and example
files: a side rule like a blockquote, but without muting its text. -/
def aside : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← js#"8px"),
    "padding" := (← js#"2px 0 2px 12px"),
    "borderLeft" := (← JsValue.ofString ("3px solid " ++ borderColor))
  }
def footnote : ReactM (Js Props) := Js.Object.empty
def unsupportedMarker : ReactM (Js Props) := Js.Object.empty
def unsupportedInline : ReactM (Js Props) := Js.Object.empty
def image : ReactM (Js Props) := Js.Object.empty
def unsupported : ReactM (Js Props) := Js.Object.empty

end Style

/-- Constant styles owned by one component factory. Treat these objects as read-only;
node attributes remain fresh. CSS variables keep theme changes independent of React updates. -/
structure Styles where
  strings : JsStrings.Fixed
  /-- The shared stylesheet text, see `Style.sheet`. -/
  sheet : Js String
  sheetId : Js String
  document : Js Props
  part : Js Props
  /-- Heading styles for h1–h6; use `Styles.heading`. -/
  headings : Array (Js Props)
  paragraph : Js Props
  list : Js Props
  listItem : Js Props
  blockquote : Js Props
  descriptionList : Js Props
  descriptionTerm : Js Props
  descriptionValue : Js Props
  inlineCode : Js Props
  codeBlock : Js Props
  mathInline : Js Props
  mathDisplay : Js Props
  aside : Js Props
  footnote : Js Props
  image : Js Props
  unsupported : Js Props
  unsupportedMarker : Js Props
  unsupportedInline : Js Props

def Styles.create : ReactM Styles := do
  return {
    strings := ← JsStrings.Fixed.create
    sheet := ← JsValue.ofString Style.sheet
    sheetId := ← JsValue.ofString Style.sheetId
    document := ← Style.document, part := ← Style.part
    headings := ← Style.headingSizes.mapM Style.heading
    paragraph := ← Style.paragraph, list := ← Style.list, listItem := ← Style.listItem
    blockquote := ← Style.blockquote, descriptionList := ← Style.descriptionList
    descriptionTerm := ← Style.descriptionTerm, descriptionValue := ← Style.descriptionValue
    inlineCode := ← Style.inlineCode, codeBlock := ← Style.codeBlock
    mathInline := ← Style.mathInline, mathDisplay := ← Style.mathDisplay
    aside := ← Style.aside, footnote := ← Style.footnote
    image := ← Style.image, unsupported := ← Style.unsupported
    unsupportedMarker := ← Style.unsupportedMarker
    unsupportedInline := ← Style.unsupportedInline
  }

/-- The style for a heading level, clamped to h1–h6. -/
def Styles.heading (styles : Styles) (level : Nat) : Js Props :=
  styles.headings.getD ((min (max level 1) 6) - 1) styles.part

end VersoCast.Renderer
