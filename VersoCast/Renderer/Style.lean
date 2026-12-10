/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Vir.React
public import VersoCast.JsStrings
public import VersoCast.Renderer.Style.Sheet

/-! The stylesheet node's inputs and the container styles adapters pass to
`attributes`. Visual defaults live in `Style.sheet`: Cast's own elements carry
no inline style. -/
public section
namespace VersoCast.Renderer
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

namespace Style

/-- A container of blocks: a grid spaced by `--verso-block-gap`, as the
document spaces its own blocks. -/
def part : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← JsValue.ofString blockGap),
    "minWidth" := (← js#"0")
  }

/-- A set-off container for primary content, such as docstrings and example
files: a side rule like a blockquote, but without muting its text. -/
def aside : ReactM (Js Props) :=
  js%{
    "display" := (← js#"grid"),
    "gap" := (← js#"8px"),
    "minWidth" := (← js#"0"),
    "padding" := (← js#"2px 0 2px 12px"),
    "borderLeft" := (← JsValue.ofString ("3px solid " ++ borderColor))
  }

end Style

/-- Constant values owned by one component factory. Treat these objects as
read-only; node attributes remain fresh. -/
structure Styles where
  strings : JsStrings.Fixed
  /-- The shared stylesheet text, see `Style.sheet`. -/
  sheet : Js String
  sheetId : Js String
  /-- No style: for an element that keeps its own layout, such as `pre` or
  `table`, or that holds inline content. -/
  plain : Js Props
  /-- A container of blocks, see `Style.part`. -/
  part : Js Props
  /-- A set-off container, see `Style.aside`. -/
  aside : Js Props

def Styles.create : ReactM Styles := do
  return {
    strings := ← JsStrings.Fixed.create
    sheet := ← JsValue.ofString Style.sheet
    sheetId := ← JsValue.ofString Style.sheetId
    plain := ← Js.Object.empty
    part := ← Style.part
    aside := ← Style.aside
  }

end VersoCast.Renderer
