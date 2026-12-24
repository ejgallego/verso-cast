/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
public import VersoCast.Manual.Preview
meta import Vir.Attributes

public section
namespace VersoCastTests.PreviewClient
open Lean.Vir Lean.Vir.React VersoCast.Manual.Preview

/-- Exercise the same decoder and page as the manual. Observe the signal in
the decoded snapshot even when Suspense has disconnected layout effects. -/
@[vir_export] def Page (onDecoded : Js.Function1 Browser.AbortSignal Unit) :
    RuntimeM (FunctionComponent Props) := do
  let decode ← createDecoder
  let bridge ← create
  createPage (fun session signal reply accept => do
    let result ← decode session signal reply accept
    if let .ok (snapshot, _) := result then
      Js.Function.callVoid onDecoded snapshot.page.signal
    return result) bridge.view

end VersoCastTests.PreviewClient
