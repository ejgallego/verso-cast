/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Vir.React
public import Vir.ProofWidgets.Jsx
public import SubVerso.Highlighting
public import SubVerso.Highlighting.Export

/-! Highlighted Lean as React nodes, with Verso's own markup: each token is a
`<span class="{Token.Kind.cssClass} token" data-verso-token="true">`, with
`data-binding` naming the variable, constant or keyword occurrence it refers
to, and the caller wraps the tree in `code.hl.lean`. Colours come from
`Style.sheet`, so React, static pages and Verso themes style the same classes. -/

public section
namespace VersoCast.Highlighting
open Lean.Vir Lean.Vir.React SubVerso.Highlighting
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- One token, as Verso's HTML draws it. -/
private def renderToken (key : String) (token : Token) : ReactM (Js Node) := do
  let props ← js%{ "key" := (← JsValue.ofString key),
    "className" := (← JsValue.ofString (token.kind.cssClass ++ " token")),
    "data-verso-token" := (← js#"true") }
  let binding := token.kind.binding
  unless binding.isEmpty do Js.Object.set props (← js#"data-binding") (← JsValue.ofString binding)
  jsx%{<span @props={props}>{ProofWidgets.Html.text token.content}</span>}

/-- Render the typed highlighting tree, preserving source whitespace and escaping. -/
private partial def renderAt (key : String) : Highlighted → ReactM (Js Node)
  | .token token => renderToken key token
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

/-- Render SubVerso's deduplicated export (`SubVerso.Highlighting.Export`, with
its tables as arrays indexed by key) from the code node `root`, without first
rebuilding the `Highlighted` tree: shared subtrees are drawn where they occur,
and messages and goals are not decoded. `none` if a key is missing or the code
nodes form a cycle. -/
def renderExport (tokens : Array Token) (code : Array Export.Highlighted) (root : Nat)
    (key : String := "root") : ReactM (Option (Js Node)) :=
  -- A path in an acyclic table visits each code node at most once.
  go (code.size + 1) key root
where
  go : Nat → String → Nat → ReactM (Option (Js Node))
  | 0, _, _ => pure none
  | fuel + 1, key, index => do
    let some node := code[index]? | return none
    match node with
    | .token token =>
      let some token := tokens[token]? | return none
      return some (← renderToken key token)
    | .text text | .unparsed text => return some (← Node.text (← JsValue.ofString text))
    | .seq children =>
      let mut nodes := #[]
      for child in children do
        let some node ← go fuel (toString nodes.size) child | return none
        nodes := nodes.push node
      return some (← Node.fragment (← js%{ "key" := (← JsValue.ofString key) }) (← Js.Array.ofArray nodes))
    | .span _ content | .tactics _ _ _ content => go fuel key content
    | .point .. => return some (← Node.text (← js#""))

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
