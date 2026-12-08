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

A preview's optional diagnostics: recent updates as stacked phase bars on one
shared scale, so successive edits can be compared at a glance. The panel only
displays measurements; each preview decides what to measure and supplies it.
-/

public section

namespace VersoCast.Debug

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private def summary (sample : Sample) : String :=
  s!"{sample.label}: {formatMs sample.total}; " ++ String.intercalate ", "
    (sample.phases.toList.map fun phase => s!"{phase.label} {formatMs phase.nanos}")

/-- The panel component. Its only state is the selected scale, which survives
new samples and the panel being hidden by its parent's key-stable layout. -/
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
  let rowsStyle ← js%{ "display" := (← js#"grid"),
    "gridTemplateColumns" := (← js#"auto minmax(0, 1fr) auto"),
    "alignItems" := (← js#"center"), "gap" := (← js#"4px 8px") }
  let labelStyle ← js%{ "color" := (← JsValue.ofString muted), "whiteSpace" := (← js#"nowrap") }
  let latestLabelStyle ← js%{ "whiteSpace" := (← js#"nowrap"), "fontWeight" := (← js#"600") }
  let totalStyle ← js%{ "textAlign" := (← js#"right"), "whiteSpace" := (← js#"nowrap") }
  -- Tick marks every `tickPixels`, so widths read against a visible ruler.
  let trackStyle ← js%{ "overflowX" := (← js#"auto"), "minWidth" := (← js#"0"),
    "paddingBlock" := (← js#"3px"),
    "backgroundImage" := (← JsValue.ofString s!"repeating-linear-gradient(to right, {Renderer.Style.borderColor} 0 1px, transparent 1px {tickPixels}px)") }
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
    let tickMs := (scales.find? fun tick => toString tick == choiceText).getD (autoScale report.samples)
    let change ← Js.Function.ofLeanVoid fun (event : Js SyntheticEvent) => Browser.DomM.toRuntime do
      match ← Js.Nullable.toOption (← Browser.Event.formValueNullable
          (← ReactM.run (SyntheticEvent.nativeEvent event))) with
      | none => pure ()
      | some next => Js.Function.callVoid setChoice (SetStateAction.ofValue next)
    let autoLabel := s!"Auto ({tickMs} ms / tick)"
    let options ← (#[("auto", autoLabel)] ++ scales.map fun tick => (toString tick, s!"{tick} ms / tick")).mapM
      fun (value, text) => do
        let value ← JsValue.ofString value
        jsx%{<option key={value} value={value}>{Node.text (← JsValue.ofString text)}</option>}
    let select ← jsx%{<label>{Node.text (← js#"Scale ")}
      <select value={choice} onChange={change} data-verso-debug-scale="true">{Js.Array.ofArray options}</select></label>}
    -- One row per update, newest first, all on the same scale.
    let rows ← report.samples.mapIdxM fun index sample => do
      let key ← JsValue.ofString s!"{index}"
      let label ← jsx%{<span key={← JsValue.ofString s!"label-{index}"}
        style={if index == 0 then latestLabelStyle else labelStyle}>{Node.text (← JsValue.ofString sample.label)}</span>}
      let bar ← if sample.phases.isEmpty then
          jsx%{<span key={key} style={unavailableStyle}>{Node.text (← js#"timing unavailable")}</span>}
        else do
          let segments ← sample.phases.mapIdxM fun phaseIndex phase => do
            let style ← js%{ "display" := (← js#"inline-block"), "height" := (← js#"12px"),
              "verticalAlign" := (← js#"middle"),
              "width" := (← JsValue.ofString (widthCss tickMs phase.nanos)),
              "backgroundColor" := (← JsValue.ofString (colorAt phaseIndex)) }
            jsx%{<span key={← JsValue.ofString phase.key} style={style}
              title={← JsValue.ofString s!"{phase.label}: {formatMs phase.nanos}"}
              data-verso-phase={← JsValue.ofString phase.key}
              data-verso-nanos={← JsValue.ofString (toString phase.nanos)}/>}
          let inner ← js%{ "display" := (← js#"flex"),
            "width" := (← JsValue.ofString (widthCss tickMs sample.total)) }
          jsx%{<div key={key} style={trackStyle}>
            <div role="img" aria-label={← JsValue.ofString (summary sample)} style={inner}
              data-verso-total-nanos={← JsValue.ofString (toString sample.total)}>{Js.Array.ofArray segments}</div>
          </div>}
      let total ← jsx%{<span key={← JsValue.ofString s!"total-{index}"} style={totalStyle}>
        {Node.text (← JsValue.ofString (if sample.phases.isEmpty then "–" else formatMs sample.total))}</span>}
      return #[label, bar, total]
    let rows ← if rows.isEmpty then
        jsx%{<p style={noteStyle}>{Node.text (← js#"No updates measured yet.")}</p>}
      else jsx%{<div style={rowsStyle}>{Js.Array.ofArray rows.flatten}</div>}
    -- The legend names each phase of the latest update with its value, so the
    -- numbers are readable without hovering.
    let latest := report.samples[0]?.getD default
    let legend ← latest.phases.mapIdxM fun index phase => do
      let swatch ← js%{ "display" := (← js#"inline-block"), "width" := (← js#"9px"),
        "height" := (← js#"9px"), "borderRadius" := (← js#"2px"),
        "backgroundColor" := (← JsValue.ofString (colorAt index)) }
      jsx%{<span key={← JsValue.ofString phase.key} style={legendItemStyle}>
        <span aria-hidden="true" style={swatch}/>
        {Node.text (← JsValue.ofString s!"{phase.label} {formatMs phase.nanos}")}</span>}
    let details := String.intercalate " · " (report.details.toList.map fun (key, value) => s!"{key} {value}")
    let notes ← report.notes.mapIdxM fun index note => do
      jsx%{<p key={← JsValue.ofString s!"{index}"} style={noteStyle}>{Node.text (← JsValue.ofString note)}</p>}
    return ← jsx%{<aside data-verso-debug-panel="true" data-verso-tick-ms={← JsValue.ofString (toString tickMs)}
        aria-label="Preview timing" style={panelStyle}>
      <div style={headerStyle}>
        <span style={titleStyle}>{Node.text (← js#"Timing")}</span>
        {pure select}
      </div>
      {pure rows}
      <div style={legendStyle}>{Js.Array.ofArray legend}</div>
      <p style={noteStyle}>{Node.text (← JsValue.ofString details)}</p>
      {Js.Array.ofArray notes}
    </aside>}

/-- Native React wrapper accepting `{ reportJson : String }` for JavaScript preview hosts.
Construct once per runtime so `Panel`'s scale selection survives new updates. -/
def PanelFromJson : RuntimeM (FunctionComponent Props) := do
  let panel ← Panel
  FunctionComponent.ofLean fun props => do
    let raw ← JsValue.toString (← Js.String.fromAny (← Js.Object.get props (← js#"reportJson")))
    let report : Report := (Lean.Json.parse raw >>= Lean.fromJson?).toOption.getD {}
    Node.functionComponent panel (← Props.WithData.make (← LeanRef.toJSL report)) (← Js.Array.empty)

end VersoCast.Debug
