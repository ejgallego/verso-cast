/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Vir.React
public import Vir.ProofWidgets.Jsx
public import SubVerso.Highlighting
public import VersoCast.Renderer.Style
public import VersoCast.DocIR.ExportTable.Types

public section
namespace VersoCast.Highlighting
open Lean.Vir Lean.Vir.React SubVerso.Highlighting VersoCast.DocIR
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Native values created once per renderer factory, never per token.
Token colors and code-block defaults now live in zero-specificity `:where(...)`
rules in `VersoCast.Renderer.Style.sheet`; the legacy fields remain available
for downstream callers. -/
structure Styles where
  block : Js Props
  inlineCode : Js Props
  keyword : Js Props
  name : Js Props
  literal : Js Props
  comment : Js Props
  plain : Js Props
  error : Js Props
  warning : Js Props
  info : Js Props

def Styles.create : ReactM Styles := do
  -- Messages keep their own line breaks, including several joined diagnostics.
  let message := fun value => do js%{ "color" := (← JsValue.ofString value),
    "borderLeft" := (← JsValue.ofString s!"3px solid {value}"), "paddingLeft" := (← js#"10px"),
    "whiteSpace" := (← js#"pre-wrap") }
  let empty ← Js.Object.empty
  return {
    block := empty
    inlineCode := empty
    keyword := empty
    name := empty
    literal := empty
    comment := empty
    plain := empty
    error := ← message VersoCast.Renderer.Style.errorColor
    warning := ← message VersoCast.Renderer.Style.warningColor
    info := ← message VersoCast.Renderer.Style.infoColor
  }

def Styles.message (styles : Styles) : Highlighted.Span.Kind → Js Props
  | .error => styles.error | .warning => styles.warning | .info => styles.info

private def tokenKindTag : Token.Kind → TokenKindTag
  | .keyword .. => .keyword
  | .delim .. => .delim
  | .const .. => .const
  | .anonCtor .. => .anonCtor
  | .var .. => .var
  | .wildcard .. => .wildcard
  | .str _ true => .strInterpolation
  | .str _ false => .str
  | .option .. => .option
  | .docComment => .docComment
  | .sort .. => .sort
  | .levelVar .. => .levelVar
  | .levelOp .. => .levelOp
  | .levelConst .. => .levelConst
  | .moduleName .. => .moduleName
  | .withType .. => .withType
  | .num .. => .num
  | .char .. => .char
  | .lineComment => .lineComment
  | .blockComment => .blockComment
  | .commentDelim => .commentDelim
  | .operator .. => .operator
  | .bracket .. => .bracket
  | .separator .. => .separator
  | .unknown => .unknown

/-- Render the typed highlighting tree, preserving source whitespace and escaping.
Emits semantic `data-verso-token-kind` and `.token <cssClass>` classes with zero
inline `style` props so static HTML and React share one stylesheet. -/
private partial def renderAt (styles : Styles) (key : String) : Highlighted → ReactM (Js Node)
  | .token token => do
    let tag := tokenKindTag token.kind
    jsx%{<span key={← JsValue.ofString key}
      className={← JsValue.ofString ("token " ++ tag.cssClass)}
      data-verso-token="true"
      data-verso-token-kind={← JsValue.ofString tag.dataKind}>
      {ProofWidgets.Html.text token.content}</span>}
  | .text text | .unparsed text => do Node.text (← JsValue.ofString text)
  | .seq values => do
    let values ← values.mapIdxM fun index => renderAt styles (toString index)
    let props ← js%{ "key" := (← JsValue.ofString key) }
    Node.fragment props (← Js.Array.ofArray values)
  | .span _ content | .tactics _ _ _ content => renderAt styles key content
  | .point .. => do Node.text (← js#"")

/-- The caller may provide a sibling-local root key when composing highlighting
leaves into another typed renderer. Descendant token keys stay local. -/
def render (styles : Styles) (value : Highlighted) (key : String := "root") : ReactM (Js Node) :=
  renderAt styles key value

/-- Shared compiler-message presentation. The caller supplies fresh outer props
with its source identity and a factory-created label style. Summarized messages
use native details state; ordinary messages remain expanded. -/
def renderMessage (_styles : Styles) (labelStyle props : Js Props)
    (message : Highlighted.Message) (summarize : Bool)
    (expandTraces : List Lean.Name := []) : ReactM (Js Node) := do
  let severity := message.severity.toString
  Js.Object.set props (← js#"data-verso-message-severity") (← JsValue.ofString severity)
  let content ← jsx%{<pre><code className="hl lean">
    {ProofWidgets.Html.text (message.toString expandTraces)}</code></pre>}
  if summarize then
    return ← jsx%{<details @props={props}><summary style={labelStyle}>
      {ProofWidgets.Html.text severity}</summary>{pure content}</details>}
  else
    return ← jsx%{<div @props={props}><div style={labelStyle}>
      {ProofWidgets.Html.text severity}</div>{pure content}</div>}

end VersoCast.Highlighting
