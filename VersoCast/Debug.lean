/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoCast.Debug.Types
public import Vir.React
public import Vir.Browser
public import Vir.ProofWidgets.Jsx
public import VersoCast.Renderer.Style

/-!
# Debug timing panel

A preview's optional diagnostics: the last completed update as one bar of
consecutive phases, with each phase's value in the legend. The panel only
displays measurements; each preview decides what to measure and supplies it.
-/

public section

namespace VersoCast.Debug

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private def summary (measurement : Measurement) : String :=
  s!"{measurement.label}: {formatMs measurement.total}; " ++ String.intercalate ", "
    (measurement.phases.toList.map fun phase => s!"{phase.label} {formatMs phase.nanos}")

/-- The panel component. Its only state is the selected scale, which survives
new measurements and the panel being hidden by its parent's key-stable layout. -/
def Panel : RuntimeM (FunctionComponent (Props.WithData Report)) := do
  let muted := Renderer.Style.muted
  let panelStyle ← js%{
    "display" := (← js#"grid"), "gap" := (← js#"6px"),
    "padding" := (← js#"8px 10px"), "marginTop" := (← js#"8px"),
    "border" := (← JsValue.ofString (Renderer.Style.border Renderer.Style.borderColor)),
    "borderRadius" := (← js#"5px"), "fontSize" := (← js#"0.85em"),
    "fontVariantNumeric" := (← js#"tabular-nums") }
  let headerStyle ← js%{ "display" := (← js#"flex"), "alignItems" := (← js#"center"),
    "justifyContent" := (← js#"space-between"), "gap" := (← js#"12px") }
  let titleStyle ← js%{ "fontWeight" := (← js#"600") }
  let headlineStyle ← js%{ "display" := (← js#"flex"), "justifyContent" := (← js#"space-between"),
    "gap" := (← js#"12px") }
  let totalStyle ← js%{ "fontWeight" := (← js#"600"), "whiteSpace" := (← js#"nowrap") }
  let scrollStyle ← js%{ "overflowX" := (← js#"auto"), "minWidth" := (← js#"0") }
  let unavailableStyle ← js%{ "color" := (← JsValue.ofString muted), "fontStyle" := (← js#"italic") }
  let legendStyle ← js%{ "display" := (← js#"flex"), "flexWrap" := (← js#"wrap"),
    "gap" := (← js#"4px 12px") }
  let legendItemStyle ← js%{ "display" := (← js#"inline-flex"), "alignItems" := (← js#"center"),
    "gap" := (← js#"4px") }
  let noteStyle ← js%{ "margin" := (← js#"0"), "color" := (← JsValue.ofString muted) }
  let autoValue ← js#"auto"
  FunctionComponent.ofLean fun props => do
    let report : Report ← LeanRef.fromJSL (← Props.WithData.data props)
    js#let (choice, setChoice) ← Hooks.useState (α := String) autoValue
    let choiceText ← JsValue.toString choice
    let fixed? := scales.find? fun tick => toString tick == choiceText
    let measurement := report.measurement?
    let total := measurement.map (·.total) |>.getD 0
    let range := autoRange total
    -- Auto widths are shares of the range; fixed ones are pixels per tick.
    let width := fun nanos => match fixed? with
      | some tickMs => widthCss tickMs nanos
      | none => percentCss range nanos
    let tickLabel := match fixed? with
      | some tickMs => s!"{tickMs} ms / tick"
      | none => s!"{formatMs (range / 10)} / tick"
    let change ← Js.Function.ofLeanVoid fun (event : Js SyntheticEvent) => Browser.DomM.toRuntime do
      match ← Js.Nullable.toOption (← Browser.Event.formValueNullable
          (← ReactM.run (SyntheticEvent.nativeEvent event))) with
      | none => pure ()
      | some next => Js.Function.callVoid setChoice (SetStateAction.ofValue next)
    let options ← (#[("auto", s!"Auto ({formatMs (range / 10)} / tick)")] ++
        scales.map fun tick => (toString tick, s!"{tick} ms / tick")).mapM fun (value, text) => do
      let value ← JsValue.ofString value
      jsx%{<option key={value} value={value}>{Node.text (← JsValue.ofString text)}</option>}
    let select ← jsx%{<label>{Node.text (← js#"Scale ")}
      <select value={choice} onChange={change} data-verso-debug-scale="true">{Js.Array.ofArray options}</select></label>}
    let ruler := match fixed? with
      | some _ => s!"{tickPixels}px"
      | none => "10%"
    let trackStyle ← js%{ "width" := (← JsValue.ofString (if fixed?.isSome then "max-content" else "100%")),
      "minWidth" := (← js#"100%"), "paddingBlock" := (← js#"3px"),
      "backgroundImage" := (← JsValue.ofString s!"repeating-linear-gradient(to right, {Renderer.Style.borderColor} 0 1px, transparent 1px {ruler})") }
    let body ← match measurement with
      | none => jsx%{<p style={noteStyle}>{Node.text (← js#"No completed update yet.")}</p>}
      | some measurement => do
        let headline ← jsx%{<div style={headlineStyle}>
          <span>{Node.text (← JsValue.ofString (if measurement.span.isEmpty then measurement.label
            else s!"{measurement.label} · {measurement.span}"))}</span>
          <span style={totalStyle}>{Node.text (← JsValue.ofString
            (if measurement.phases.isEmpty then "–" else formatMs total))}</span></div>}
        let bar ← if measurement.phases.isEmpty then
            jsx%{<span style={unavailableStyle}>{Node.text (← js#"timing unavailable")}</span>}
          else do
            let segments ← measurement.phases.mapIdxM fun index phase => do
              let style ← js%{ "flexShrink" := (← js#"0"), "height" := (← js#"12px"),
                "width" := (← JsValue.ofString (if fixed?.isSome then width phase.nanos
                  else percentCss total phase.nanos)),
                "backgroundColor" := (← JsValue.ofString (colorAt index)) }
              jsx%{<span key={← JsValue.ofString phase.key} style={style}
                title={← JsValue.ofString s!"{phase.label}: {formatMs phase.nanos}"}
                data-verso-phase={← JsValue.ofString phase.key}
                data-verso-nanos={← JsValue.ofString (toString phase.nanos)}/>}
            let inner ← js%{ "display" := (← js#"flex"), "width" := (← JsValue.ofString (width total)) }
            jsx%{<div style={scrollStyle}><div style={trackStyle}>
              <div role="img" aria-label={← JsValue.ofString (summary measurement)} style={inner}
                data-verso-total-nanos={← JsValue.ofString (toString total)}>{Js.Array.ofArray segments}</div>
            </div></div>}
        -- Values in the legend, so the numbers read without hovering.
        let legend ← measurement.phases.mapIdxM fun index phase => do
          let swatch ← js%{ "display" := (← js#"inline-block"), "width" := (← js#"9px"),
            "height" := (← js#"9px"), "borderRadius" := (← js#"2px"),
            "backgroundColor" := (← JsValue.ofString (colorAt index)) }
          jsx%{<span key={← JsValue.ofString phase.key} style={legendItemStyle}>
            <span aria-hidden="true" style={swatch}/>
            {Node.text (← JsValue.ofString s!"{phase.label} {formatMs phase.nanos}")}</span>}
        jsx%{<div style={(← js%{ "display" := (← js#"grid"), "gap" := (← js#"6px") })}>
          {pure headline}{pure bar}
          <div style={legendStyle}>{Js.Array.ofArray legend}</div></div>}
    let details := String.intercalate " · " (report.details.toList.map fun (key, value) => s!"{key} {value}")
    let notes ← report.notes.mapIdxM fun index note => do
      jsx%{<p key={← JsValue.ofString s!"{index}"} style={noteStyle}>{Node.text (← JsValue.ofString note)}</p>}
    return ← jsx%{<aside data-verso-debug-panel="true"
        data-verso-scale={← JsValue.ofString (fixed?.map toString |>.getD "auto")}
        data-verso-range-nanos={← JsValue.ofString (toString range)}
        aria-label="Preview timing" style={panelStyle}>
      <div style={headerStyle}>
        <span style={titleStyle}>{Node.text (← js#"Timing")}</span>
        <span style={noteStyle}>{Node.text (← JsValue.ofString tickLabel)}</span>
        {pure select}
      </div>
      {pure body}
      <p style={noteStyle}>{Node.text (← JsValue.ofString details)}</p>
      {Js.Array.ofArray notes}
    </aside>}

/-- Native React wrapper accepting `{ reportJson : String }` for JavaScript preview hosts.
Construct once per runtime so `Panel`'s scale selection survives new measurements. -/
def PanelFromJson : RuntimeM (FunctionComponent Props) := do
  let panel ← Panel
  FunctionComponent.ofLean fun props => do
    let raw ← JsValue.toString (← Js.String.fromAny (← Js.Object.get props (← js#"reportJson")))
    let report : Report := (Lean.Json.parse raw >>= Lean.fromJson?).toOption.getD {}
    Node.functionComponent panel (← Props.WithData.make (← LeanRef.toJSL report)) (← Js.Array.empty)

end VersoCast.Debug
