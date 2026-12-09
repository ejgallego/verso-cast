/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Vir.React
public import Vir.ProofWidgets.Jsx
public import SubVerso.Highlighting

/-! Highlighted Lean as React nodes, with Verso's own markup: each token is a
`<span class="{Token.Kind.cssClass} token" data-verso-token="true">`, and the
caller wraps the tree in `code.hl.lean`. Colours come from `Style.sheet`, so
React, static pages and Verso themes style the same classes. -/

public section
namespace VersoCast.Highlighting
open Lean.Vir Lean.Vir.React SubVerso.Highlighting
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Render the typed highlighting tree, preserving source whitespace and escaping. -/
private partial def renderAt (key : String) : Highlighted → ReactM (Js Node)
  | .token token => do
    jsx%{<span key={← JsValue.ofString key}
      className={← JsValue.ofString (token.kind.cssClass ++ " token")}
      data-verso-token="true">
      {ProofWidgets.Html.text token.content}</span>}
  | .text text | .unparsed text => do Node.text (← JsValue.ofString text)
  | .seq values => do
    let values ← values.mapIdxM fun index => renderAt (toString index)
    let props ← js%{ "key" := (← JsValue.ofString key) }
    Node.fragment props (← Js.Array.ofArray values)
  | .span _ content | .tactics _ _ _ content => renderAt key content
  | .point .. => do Node.text (← js#"")

/-- The caller may provide a sibling-local root key when composing highlighting
leaves into another typed renderer. Descendant token keys stay local. -/
def render (value : Highlighted) (key : String := "root") : ReactM (Js Node) :=
  renderAt key value

/-- Mark fresh props as a compiler message of this severity: the sheet frames
it with the severity's colour and keeps its line breaks. -/
def markSeverity (props : Js Props) (severity : Highlighted.Span.Kind) : ReactM Unit := do
  Js.Object.set props (← js#"data-verso-message-severity") (← JsValue.ofString severity.toString)

/-- Shared compiler-message presentation. The caller supplies fresh outer props
with its source identity and a factory-created label style. Summarized messages
use native details state; ordinary messages remain expanded. -/
def renderMessage (labelStyle props : Js Props)
    (message : Highlighted.Message) (summarize : Bool)
    (expandTraces : List Lean.Name := []) : ReactM (Js Node) := do
  markSeverity props message.severity
  let severity := message.severity.toString
  let content ← jsx%{<pre><code className="hl lean">
    {ProofWidgets.Html.text (message.toString expandTraces)}</code></pre>}
  if summarize then
    return ← jsx%{<details @props={props}><summary style={labelStyle}>
      {ProofWidgets.Html.text severity}</summary>{pure content}</details>}
  else
    return ← jsx%{<div @props={props}><div style={labelStyle}>
      {ProofWidgets.Html.text severity}</div>{pure content}</div>}

end VersoCast.Highlighting
