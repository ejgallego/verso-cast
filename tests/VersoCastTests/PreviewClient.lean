/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
public import VersoCast.Manual.Preview
meta import Vir.Attributes

public section
namespace VersoCastTests.PreviewClient
open Lean.Vir Lean.Vir.React VersoCast.Manual.Preview
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Exercise the same decoder and page as the manual. Observe the signal in
the decoded snapshot even when Suspense has disconnected layout effects. -/
@[vir_export] def Page (onDecoded : Js.Function1 Browser.AbortSignal Unit) :
    RuntimeM (FunctionComponent Props) := do
  let decode ← createDecoder
  -- Like Run, an extension depends on the eligibility of the displayed
  -- snapshot. Keep the same native input mounted across focus and retry.
  let bridge ← create {
    createRenderers := fun styles => do
      let base ← VersoCast.Manual.createRenderers styles
      return fun _ current => { base with
        renderBlock? := fun key attributes block children => do
          if block.name != `Test.input then return ← base.renderBlock? key attributes block children
          let props ← attributes "test-input" styles.plain
          Js.Object.set props (← js#"disabled") (← JsValue.ofBool (!current))
          return some (← jsx%{<input @props={props}/>}) } }
  createPage (fun session signal reply accept => do
    let result ← decode session signal reply accept
    if let .ok (snapshot, _) := result then
      Js.Function.callVoid onDecoded snapshot.page.signal
    return result) bridge.view

end VersoCastTests.PreviewClient
