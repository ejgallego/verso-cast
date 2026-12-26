/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module
meta import VersoCast.Manual.Preview.Changes
meta import VersoCast.Renderer.Changes
meta import VersoManual.Basic

/-! A relative allocation check for comparing two independently built pages.
Keep construction, rendering and wall-clock noise outside the measured region. -/
namespace VersoCastTests.PreviewScaling
open Verso Verso.Doc VersoCast

private meta def variableToken (cmd : Nat) : Lean.Json :=
  let name := s!"_cmd.{cmd}._uniq.42"
  json% {"token": {"tok": {"kind": {"var": {"name": $name}}, "content": "x"}}}

private meta def page (width tokens depth cmdBase : Nat) (text : String) : Part Genre.Manual := Id.run do
  let title : Inline Genre.Manual :=
    .other { name := `Verso.Genre.Manual.leanFromMarkdown, data := variableToken cmdBase } #[.code "x"]
  let mut blocks := #[Block.para #[.text text]]
  for _ in [:width] do
    let data := (Array.range tokens).map fun i => variableToken (cmdBase + i)
    let mut block : Block Genre.Manual :=
      .other { name := `Verso.Genre.Manual.leanFromMarkdown, data := .arr data } #[]
    for _ in [:depth] do
      block := .other { name := `Wrapper, data := .null } #[block]
    blocks := blocks.push block
  return .mk #[title] "x" none blocks #[]

private meta def sameInline (a b : Genre.Manual.Inline) : Bool :=
  a.name == b.name && Manual.Preview.sameExtensionData a.name a.data b.data

private meta def sameBlock (a b : Genre.Manual.Block) : Bool :=
  a.name == b.name && Manual.Preview.sameExtensionData a.name a.data b.data

private meta def cost (width tokens depth : Nat) : IO Nat := do
  -- Re-elaboration changes the generated command IDs in both inline and block examples.
  let before := page width tokens depth 10000 "before"
  let after := page width tokens depth 20000 "after"
  let start ← IO.getNumHeartbeats
  let paths := @Renderer.changedBlockIds Genre.Manual ⟨sameInline⟩ ⟨sameBlock⟩ before after {}
  let stop ← IO.getNumHeartbeats
  unless paths == #["part-root-block-0"] do throw (IO.userError "Unexpected change paths")
  return stop - start

-- Quadruple one dimension at a time. Allow headroom for hashing and resizing,
-- but catch roughly 16× growth. A single leaf under wrappers tests repeated
-- visits, without assuming that arbitrary nested trees are already linear.
#eval show IO Unit from do
  discard <| cost 4 4 2  -- warm up the interpreter
  let check (label : String) (measure : Nat → IO Nat) : IO Unit := do
    let small ← measure 1
    let large ← measure 4
    unless small > 0 && large > 0 && large ≤ 7 * small do
      throw (IO.userError s!"Preview comparison ({label}) grew from {small} to {large} heartbeats for 4× input")
  check "blocks" fun k => cost (64 * k) 1 0
  check "tokens" fun k => cost 1 (64 * k) 0
  check "wrappers" fun k => cost 1 64 (4 * k)

end VersoCastTests.PreviewScaling
