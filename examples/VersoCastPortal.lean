/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
public import VersoCast.Highlighting
meta import Vir.Attributes

/-! Compare the same highlighted expression in a clipping host with and
without a separate destination for its tooltip. -/
public section
namespace VersoCastPortal
open Lean.Vir Lean.Vir.React SubVerso.Highlighting VersoCast
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private def expression : Highlighted :=
  .seq #[
    .text "#eval ",
    .token { kind := .const `Nat.add "Nat → Nat → Nat"
               (some "Adds two natural numbers.") true none, content := "Nat.add" },
    .text " (",
    .token { kind := .const `Nat.mul "Nat → Nat → Nat"
               (some "Multiplies two natural numbers.") true none, content := "Nat.mul" },
    .text " 4 5) 22"
  ]

@[vir_export]
def sample (target : Js.Nullable Browser.Element) : ReactM Node := do
  let highlighter ← Highlighting.Highlighter.create {
    hover := fun token => do
      let .const _ signature (some docs) .. := token.kind | return none
      let usage := if token.content == "Nat.add" then "Nat.add 20 22 = 42" else "Nat.mul 4 5 = 20"
      return some (← jsx%{<span className="definition">
        <code><strong>{ProofWidgets.Html.text token.content}</strong>{ProofWidgets.Html.text s!" : {signature}"}</code>
        <span>{ProofWidgets.Html.text docs}</span>
        <code className="example">{ProofWidgets.Html.text usage}</code>
      </span>})
  } (portalTarget? := Js.Nullable.toOption target)
  highlighter.code expression

@[vir_export]
def css : ReactM Js.String := JsValue.ofString Renderer.Style.sheet

end VersoCastPortal
