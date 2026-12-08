/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Vir.React
public import VersoCast.JsStrings

/-! Factory-owned native styles. Values are borrowed by each fresh node's props. -/
public section
namespace VersoCast.Renderer
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

namespace Style

/-- A VS Code theme variable whose browser fallback follows the document's
used color scheme. The document root declares `color-scheme: light dark`. -/
def vscodeColor (name light dark : String) : String :=
  "var(--vscode-" ++ name ++ ", light-dark(" ++ light ++ ", " ++ dark ++ "))"

def border (color : String) : String :=
  "1px solid " ++ color

def foreground : String := vscodeColor "editor-foreground" "#24292f" "#e6edf3"
def muted : String := vscodeColor "descriptionForeground" "#57606a" "#9198a1"
def background : String := vscodeColor "editor-background" "#ffffff" "#0d1117"
def codeBackground : String := vscodeColor "textCodeBlock-background" "#f6f8fa" "#161b22"
def borderColor : String := vscodeColor "panel-border" "#d0d7de" "#3d444d"
def linkColor : String := "var(--vscode-textLink-foreground, LinkText)"
def linkActiveColor : String := "var(--vscode-textLink-activeForeground, LinkText)"
def focusColor : String := vscodeColor "focusBorder" "#0969da" "#4493f8"
def changeColor : String := vscodeColor "editorGutter-modifiedBackground" "#bf8700" "#d29922"
/-- Monospace family and sizes shared by plain and highlighted code. -/
def monoFamily : String := "var(--vscode-editor-font-family, ui-monospace, SFMono-Regular, Menlo, Consolas, monospace)"
def codeBlockSize : String := "var(--vscode-editor-font-size, 0.88em)"
def inlineCodeSize : String := "0.92em"

/-- Rules that inline styles cannot express: block spacing that depends on
siblings, element resets, link states and focus/change markers. Every rule is
scoped to the document class with low specificity, so client CSS can override
it. Rendered once per page through React's hoisted `<style>`. -/
def sheet : String := String.intercalate "\n" [
  -- Cast blocks are spaced by their grid containers, so own the margins here
  -- instead of inline: list items, descriptions and cells then space their blocks.
  ".vir-verso-document :is(p, pre, ul, ol, dl, dd, blockquote, figure, h1, h2, h3, h4, h5, h6) { margin: 0; }",
  ".vir-verso-document :is(li, dd, th, td) > * + * { margin-top: 0.5em; }",
  ".vir-verso-document a { color: " ++ linkColor ++ "; }",
  ".vir-verso-document a:hover { color: " ++ linkActiveColor ++ "; }",
  ".vir-verso-document .vir-verso-block-focused { outline: 2px solid " ++ focusColor ++
    "; outline-offset: 2px; }",
  -- A gutter bar just left of the block, outside its own background.
  ".vir-verso-document .vir-verso-block-changed { box-shadow: -7px 0 0 -4px " ++ changeColor ++ "; }",
  -- A small caption naming a container, e.g. speaker notes. Generated content
  -- keeps the label out of the document's text while assistive technology reads it.
  ".vir-verso-document [data-verso-label]::before { content: attr(data-verso-label); display: block; " ++
    "font-size: 0.75em; font-weight: 600; letter-spacing: 0.04em; text-transform: uppercase; color: " ++
    muted ++ "; }"
]

/-- The stylesheet's hoisting/deduplication id. React keeps the first sheet with
a given id on a page, so the id follows the content (FNV-1a over its characters):
two Cast builds with different sheets never share an id. -/
def sheetId : String :=
  let hash := sheet.foldl (fun (h : UInt32) c => (h ^^^ c.val) * 16777619) 2166136261
  "vir-verso-cast-" ++ String.ofList (Nat.toDigits 16 hash.toNat)

def document : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← js#"10px"),
    "minWidth" := (← js#"0"),
    "padding" := (← js#"10px 12px"),
    "border" := (← JsValue.ofString (border borderColor)),
    "borderRadius" := (← js#"6px"),
    "background" := (← JsValue.ofString background),
    "color" := (← JsValue.ofString foreground),
    "colorScheme" := (← js#"light dark"),
    "fontFamily" := (← js#"Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, Segoe UI, sans-serif"),
    "overflowWrap" := (← js#"anywhere")
  }
def part : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← js#"10px"),
    "minWidth" := (← js#"0")
  }
/-- Relative sizes for h1–h6, so sections keep a visible hierarchy and
scale with the host's font size. -/
def headingSizes : Array String := #["1.45em", "1.25em", "1.1em", "1em", "0.92em", "0.85em"]

def heading (fontSize : String) : ReactM (Js Props) :=
  js%{
    "fontSize" := (← JsValue.ofString fontSize),
    "lineHeight" := (← js#"1.3")
  }
def paragraph : ReactM (Js Props) :=
  js%{
    "lineHeight" := (← js#"1.5")
  }
def list : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← js#"6px"),
    "paddingLeft" := (← js#"1.5rem")
  }
def listItem : ReactM (Js Props) :=
  js%{
    "paddingLeft" := (← js#"0.15rem")
  }
def blockquote : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← js#"8px"),
    "padding" := (← js#"2px 0 2px 12px"),
    "borderLeft" := (← JsValue.ofString (border borderColor)),
    "color" := (← JsValue.ofString muted)
  }
def descriptionList : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    -- Long terms wrap instead of squeezing the descriptions in a narrow pane.
    "gridTemplateColumns" := (← js#"fit-content(40%) minmax(0, 1fr)"),
    "gap" := (← js#"6px 10px")
  }
def descriptionTerm : ReactM (Js Props) :=
  js%{
    "fontWeight" := (← js#"700")
  }
def descriptionValue : ReactM (Js Props) := Js.Object.empty
def inlineCode : ReactM (Js Props) :=
  js%{
    "padding" := (← js#"0.08em 0.3em"),
    "borderRadius" := (← js#"3px"),
    "background" := (← JsValue.ofString codeBackground),
    "fontFamily" := (← JsValue.ofString monoFamily),
    "fontSize" := (← JsValue.ofString inlineCodeSize)
  }
def codeBlock : ReactM (Js Props) :=
  js%{
    "padding" := (← js#"9px 10px"),
    "overflow" := (← js#"auto"),
    "borderRadius" := (← js#"5px"),
    "background" := (← JsValue.ofString codeBackground),
    "fontFamily" := (← JsValue.ofString monoFamily),
    "fontSize" := (← JsValue.ofString codeBlockSize),
    "lineHeight" := (← js#"1.45"),
    "whiteSpace" := (← js#"pre")
  }
def mathInline : ReactM (Js Props) :=
  js%{
    "padding" := (← js#"0 0.08em"),
    "fontFamily" := (← js#"KaTeX_Main, Cambria Math, STIX Two Math, serif"),
    "fontSize" := (← js#"1.02em"),
    "whiteSpace" := (← js#"pre-wrap")
  }
def mathDisplay : ReactM (Js Props) :=
  js%{
    "display" := (← js#"block"),
    "padding" := (← js#"8px 10px"),
    "overflowX" := (← js#"auto"),
    "borderRadius" := (← js#"5px"),
    "background" := (← JsValue.ofString codeBackground),
    "fontFamily" := (← js#"KaTeX_Main, Cambria Math, STIX Two Math, serif"),
    "fontSize" := (← js#"1.02em"),
    "lineHeight" := (← js#"1.5"),
    "textAlign" := (← js#"center"),
    "whiteSpace" := (← js#"pre-wrap")
  }
/-- A set-off container for primary content, such as docstrings and example
files: a side rule like a blockquote, but without muting its text. -/
def aside : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← js#"8px"),
    "padding" := (← js#"2px 0 2px 12px"),
    "borderLeft" := (← JsValue.ofString ("3px solid " ++ borderColor))
  }
/-- Footnote text runs inside its paragraph; set it apart from the sentence. -/
def footnote : ReactM (Js Props) :=
  js%{
    "marginInline" := (← js#"0.25em"),
    "color" := (← JsValue.ofString muted),
    "fontSize" := (← js#"0.9em")
  }
/-- The name of an unsupported extension: present, but quieter than content. -/
def unsupportedMarker : ReactM (Js Props) :=
  js%{
    "marginInline" := (← js#"0.2em"),
    "color" := (← JsValue.ofString muted),
    "fontFamily" := (← JsValue.ofString monoFamily),
    "fontSize" := (← js#"0.78em")
  }
/-- Visible children of an unsupported inline extension: a quiet dotted
underline marks them without interrupting the sentence. -/
def unsupportedInline : ReactM (Js Props) :=
  js%{
    "textDecorationLine" := (← js#"underline"),
    "textDecorationStyle" := (← js#"dotted"),
    "textDecorationColor" := (← JsValue.ofString muted),
    "textUnderlineOffset" := (← js#"0.2em")
  }
def image : ReactM (Js Props) :=
  js%{
    "maxWidth" := (← js#"100%")
  }
def unsupported : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← js#"8px"),
    "padding" := (← js#"7px 9px"),
    "border" := (← JsValue.ofString (border borderColor)),
    "borderRadius" := (← js#"5px"),
    "color" := (← JsValue.ofString muted)
  }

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
