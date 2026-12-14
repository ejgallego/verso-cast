/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Highlighting
public import VersoSlides.SlideCode.Export
public import Verso.Code.Highlighted

public section
namespace VersoCast.Slides.Code
open VersoSlides SubVerso.Highlighting Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Upstream exports use decimal table keys. Check them before the upstream
decoder's `toNat!`, then reuse its schema and typed reconstruction. These are
checked compiler exports, not an untrusted graph-validation/transport API. -/
private def parseExport (source : String) : Except String Lean.Json := do
  let json ← Lean.Json.parse source
  for name in ["tokens", "messageContents", "goals", "code"] do
    let table ← (← json.getObjVal? name).getObj?
    for (key, _) in table.toArray do
      if key.toNat?.isNone then throw s!"Invalid export table key: {key}"
  return json

def decodeHighlighted (source : String) : Except String Highlighted := do
  let data ← SubVerso.Highlighting.ExportCode.fromJson? (← parseExport source)
  data.toHighlighted

def decode (source : String) : Except String SlideCode := do
  let data ← ExportSlideCode.fromJson? (← parseExport source)
  data.toSlideCode

private def severity (info : Array (Highlighted.Span.Kind × α)) : Highlighted.Span.Kind :=
  info.foldl (fun previous (kind, _) => match previous, kind with
    | .error, _ | _, .error => .error
    | .warning, _ | _, .warning => .warning
    | _, _ => .info) .info

/-- Code wrappers use phrasing content, including block-like fragments/output,
so the same tree is valid inside both inline code and pre/code containers. -/
structure Styles where
  block : Props
  fragmentIndex : Js.String

def Styles.create : ReactM Styles := do
  let block ← js%{ "display" := (← js#"block") }
  let fragmentIndex ← js#"data-fragment-index"
  return { block, fragmentIndex }

/-- Always-visible native preview; annotations do not install a click/reveal
runtime. Hover spans/goals are not rendered as hidden DOM or serialized again. -/
partial def render (styles : Styles) (key : String) : SlideCode → ReactM Node
  | .hl content => VersoCast.Highlighting.render content key
  | .seq parts => do
    let nodes ← parts.mapIdxM fun index part => render styles (toString index) part
    Node.fragment (← js%{ "key" := (← key.toJs) }) (← Js.Array.ofArray nodes)
  | .tactics _ startPos endPos content =>
    jsx%{<span key={← key.toJs} className={← js#"tactic"}
      data-tactic-range={← (s!"{startPos}-{endPos}").toJs}>{render styles "content" content}</span>}
  | .span info content =>
    jsx%{<span key={← key.toJs}
      className={← (if info.isEmpty then "has-info" else "has-info " ++ (severity info).«class»).toJs}>
      {render styles "content" content}</span>}
  | .fragment wrapper isBlock content => do
    let props ← js%{ "key" := (← key.toJs),
      "className" := (← ("fragment" ++ (wrapper.style.map (" " ++ ·)).getD "").toJs) }
    if let some index := wrapper.index then Js.Object.set props styles.fragmentIndex (← (toString index).toJs)
    if isBlock then
      Js.Object.set props (← js#"style") styles.block
      Js.Object.set props (← js#"data-slide-code-block") (← js#"true")
    return ← jsx%{<span @props={props}>{render styles "content" content}</span>}
  | .click target index => do
    let props ← js%{ "key" := (← key.toJs), "className" := (← js#"fragment slide-click-only") }
    if let some index := index then Js.Object.set props styles.fragmentIndex (← (toString index).toJs)
    return ← jsx%{<span @props={props}>{render styles "target" target}</span>}
  | .commandOutput info => do
    let nodes ← info.mapIdxM fun index (kind, message) => do
      let props ← js%{ "key" := (← (toString index).toJs),
        "className" := (← ("verso-message " ++ kind.«class»).toJs) }
      VersoCast.Highlighting.markSeverity props kind
      jsx%{<code @props={props}>{ProofWidgets.Html.text (message.toString [])}</code>}
    return ← jsx%{<span key={← key.toJs}
      className={← ("command-output " ++ (severity info).«class»).toJs}
      style={styles.block}>{Js.Array.ofArray nodes}</span>}

end VersoCast.Slides.Code
