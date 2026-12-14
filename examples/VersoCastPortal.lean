/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
public import VersoCast.Highlighting.Markdown
import all Init.Prelude
meta import Lean.DocString
meta import Vir.Attributes

/-! Compare the same highlighted expression in a clipping host with and
without a separate destination for its tooltip. -/
public section
namespace VersoCastPortal
open Lean.Vir Lean.Vir.React SubVerso.Highlighting VersoCast
open scoped Lean.Vir.Js

-- Embed real documentation from the pinned toolchain at build time.
private meta def docs (name : Lean.Name) : Lean.Elab.Term.TermElabM Lean.Expr := do
  let some text ← Lean.findDocString? (← Lean.getEnv) name
    | throwError "Missing docstring for {name}"
  return Lean.mkStrLit text

private def divDocs : String := by_elab docs ``Nat.div
private def mulDocs : String := by_elab docs ``Nat.mul

@[vir_export]
def sources : ReactM Props := do
  js%{ "Nat.div" := (← JsValue.ofString divDocs), "Nat.mul" := (← JsValue.ofString mulDocs) }

private def expression : Highlighted :=
  .seq #[
    .text "#eval ",
    .token { kind := .const `Nat.div "Nat.div : Nat → Nat → Nat"
               (some divDocs) true none, content := "Nat.div" },
    .text " (",
    .token { kind := .const `Nat.mul "Nat.mul : Nat → Nat → Nat"
               (some mulDocs) true none, content := "Nat.mul" },
    .text " 12 7) 2"
  ]

@[vir_export]
def sample (target : Js.Nullable Browser.Element) : ReactM Node := do
  let portalTarget? := Js.Nullable.toOption target
  let highlighter ← match portalTarget? with
    | none => Highlighting.Highlighter.create
    | some layer => do
      let styles ← Renderer.Styles.create
      Highlighting.Highlighter.create {
        hover := ← Highlighting.createMarkdownHover styles
      } (portalTarget? := some layer)
  highlighter.code expression

@[vir_export]
def css : ReactM Js.String := JsValue.ofString Renderer.Style.sheet

end VersoCastPortal
