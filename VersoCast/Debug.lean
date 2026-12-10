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

A preview's optional diagnostics, compact enough to stay pinned above the
document: the last completed update as a headline and one bar of consecutive
phases. A collapsed row shows the trend of recent totals; expanding it shows
each phase's value and the scale. The panel only displays measurements; each
preview decides what to measure and supplies it.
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
    "display" := (← js#"grid"), "gap" := (← js#"4px"),
    "padding" := (← js#"4px 8px"),
    "border" := (← JsValue.ofString (Renderer.Style.border Renderer.Style.borderColor)),
    "borderRadius" := (← js#"5px"), "fontSize" := (← js#"0.85em"),
    "fontVariantNumeric" := (← js#"tabular-nums") }
  let headerStyle ← js%{ "display" := (← js#"flex"), "alignItems" := (← js#"center"),
    "justifyContent" := (← js#"space-between"), "gap" := (← js#"12px") }
  let summaryStyle ← js%{ "cursor" := (← js#"pointer"), "color" := (← JsValue.ofString muted),
    "whiteSpace" := (← js#"nowrap"), "overflow" := (← js#"hidden"), "textOverflow" := (← js#"ellipsis") }
  -- Expanded details scroll on their own, so the pinned panel stays short.
  let expandedStyle ← js%{ "display" := (← js#"grid"), "gap" := (← js#"6px"), "paddingTop" := (← js#"4px"),
    "maxHeight" := (← js#"30vh"), "overflowY" := (← js#"auto") }
  let stripStyle ← js%{ "display" := (← js#"inline-flex"), "alignItems" := (← js#"flex-end"),
    "gap" := (← js#"1px"), "height" := (← js#"12px"), "verticalAlign" := (← js#"middle"),
    "marginInline" := (← js#"4px 8px") }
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
    js#let (choice, setChoice) ← Hooks.useState (α := Js.String) autoValue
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
    let change ← Js.Function.ofLeanVoid fun (event : SyntheticEvent) => Browser.DomM.toRuntime do
      match Js.Nullable.toOption (← Browser.Event.formValueNullable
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
    let headline ← match measurement with
      | none => jsx%{<p style={noteStyle}>{Node.text (← js#"No completed update yet.")}</p>}
      | some measurement => do
        let facts := report.details.map (·.2)
        let total := if measurement.phases.isEmpty then "–" else formatMs total
        jsx%{<div style={headlineStyle} data-verso-debug-headline="true">
          <span title={← JsValue.ofString measurement.about}>{Node.text (← JsValue.ofString
            (if measurement.span.isEmpty then measurement.label else s!"{measurement.label} · {measurement.span}"))}</span>
          <span style={totalStyle} title={← JsValue.ofString (String.intercalate "\n"
              (report.details.toList.map fun (key, value) => s!"{key} {value}"))}>
            {Node.text (← JsValue.ofString (String.intercalate " · " (total :: facts.toList)))}</span></div>}
    let bar ← match measurement with
      | none => pure none
      | some measurement => some <$> if measurement.phases.isEmpty then
            jsx%{<span key={← js#"bar"} style={unavailableStyle}>{Node.text (← js#"timing unavailable")}</span>}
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
            jsx%{<div key={← js#"bar"} style={scrollStyle}><div style={trackStyle}>
              <div role="img" aria-label={← JsValue.ofString (summary measurement)} style={inner}
                data-verso-total-nanos={← JsValue.ofString (toString total)}>{Js.Array.ofArray segments}</div>
            </div></div>}
    let notes ← report.notes.mapIdxM fun index note => do
      jsx%{<p key={← JsValue.ofString s!"{index}"} style={noteStyle}>{Node.text (← JsValue.ofString note)}</p>}
    -- The trend of recent totals, as the collapsed row's summary.
    let summaryContent ← match trendStats report.history with
      | some (median, lowest, highest) =>
        if report.history.size < 2 then jsx%{<span>{Node.text (← js#"Details")}</span>} else do
          let ticks ← report.history.mapIdxM fun index sample => do
            let style ← js%{ "width" := (← js#"3px"), "minHeight" := (← js#"1px"),
              "height" := (← JsValue.ofString (percentCss highest sample.total)),
              "backgroundColor" := (← JsValue.ofString (colorAt 0)) }
            jsx%{<span key={← JsValue.ofString s!"{index}"} style={style}
              title={← JsValue.ofString s!"{sample.label} · {formatMs sample.total}"}
              data-verso-sample-nanos={← JsValue.ofString (toString sample.total)}/>}
          let stats := s!"med {formatMs median} · {formatMs lowest}–{formatMs highest}"
          jsx%{<span><span role="img" data-verso-trend="true" style={stripStyle}
              aria-label={← JsValue.ofString s!"Last {report.history.size} updates: {stats}"}>
              {Js.Array.ofArray ticks}</span>
            {Node.text (← JsValue.ofString stats)}</span>}
      | none => jsx%{<span>{Node.text (← js#"Details")}</span>}
    -- Values in the legend, so the numbers read without hovering.
    let legend ← (measurement.map (·.phases) |>.getD #[]).mapIdxM fun index phase => do
      let swatch ← js%{ "display" := (← js#"inline-block"), "width" := (← js#"9px"),
        "height" := (← js#"9px"), "borderRadius" := (← js#"2px"),
        "backgroundColor" := (← JsValue.ofString (colorAt index)) }
      jsx%{<span key={← JsValue.ofString phase.key} style={legendItemStyle}>
        <span aria-hidden="true" style={swatch}/>
        {Node.text (← JsValue.ofString s!"{phase.label} {formatMs phase.nanos}")}</span>}
    return ← jsx%{<aside data-verso-debug-panel="true"
        data-verso-scale={← JsValue.ofString (fixed?.map toString |>.getD "auto")}
        data-verso-range-nanos={← JsValue.ofString (toString range)}
        aria-label="Preview timing" style={panelStyle}>
      {pure headline}
      {Js.Array.ofArray bar.toArray}
      {Js.Array.ofArray notes}
      <details data-verso-debug-details="true">
        <summary style={summaryStyle}>{pure summaryContent}</summary>
        <div style={expandedStyle}>
          <div style={legendStyle}>{Js.Array.ofArray legend}</div>
          <div style={headerStyle}>
            <span style={noteStyle}>{Node.text (← JsValue.ofString tickLabel)}</span>
            {pure select}
          </div>
        </div>
      </details>
    </aside>}

/-- Native React wrapper accepting `{ reportJson : String }` for JavaScript preview hosts.
Construct once per runtime so `Panel`'s scale selection survives new measurements. -/
def PanelFromJson : RuntimeM (FunctionComponent Props) := do
  let panel ← Panel
  let reportJsonKey ← js#"reportJson"
  FunctionComponent.ofLean fun props => do
    let raw ← Js.cast? (target := Js.String) (← Js.Object.get props reportJsonKey)
    let report : Report ← match raw with
      | some json => pure ((Lean.Json.parse (← JsValue.toString json) >>= Lean.fromJson?).toOption.getD {})
      | none => pure {}
    Node.functionComponent panel (← Props.WithData.make (← LeanRef.toJSL report)) (← Js.Array.empty)

end VersoCast.Debug
