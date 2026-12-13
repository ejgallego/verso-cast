/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import CastManualPreview
import VersoManual

import Manual.Meta

open Verso.Genre Manual
open Verso.Genre.Manual.InlineLean

set_option pp.rawOnError true
-- The last block is wide on purpose.
set_option verso.code.warnLineLength 0

show_panel_widgets [local CastManualPreview.widget with CastManualPreview.preparedWidgetProps]

#doc (Manual) "A Tour of Token Hovers" =>
%%%
tag := "cast-hover-tour"
%%%

Rest the pointer on a token or press Tab to enter a code sample.
Use Left and Right to move between tokens, Home and End to jump to either end,
and Escape to close the hover. You can also move into a hover to select text.
Constants show their signature and docstring, variables and literals their type,
and keywords, operators and options their documentation.

```lean -show
namespace CastTour
```

# Definitions and docstrings
%%%
tag := "cast-hover-tour-defs"
%%%

Docstrings are Markdown, shown as written for now.

```lean
/-- Doubles a natural number, as `2 * n`. -/
def double (n : Nat) : Nat := 2 * n

/-- Applies `f` to `x` twice: `twice f x = f (f x)`. -/
def twice {α : Type} (f : α → α) (x : α) : α := f (f x)
```

Inline code has hovers too: {lean}`twice double 3` and {name}`double`.

# Structures and instances
%%%
tag := "cast-hover-tour-structures"
%%%

```lean
/-- A point in the plane, with integer coordinates. -/
structure Point where
  /-- The horizontal coordinate. -/
  x : Int
  /-- The vertical coordinate. -/
  y : Int
deriving Repr

/-- Adds two points coordinate by coordinate. -/
def Point.add (p q : Point) : Point :=
  ⟨p.x + q.x, p.y + q.y⟩

instance : Add Point := ⟨Point.add⟩
```

# Proofs
%%%
tag := "cast-hover-tour-proofs"
%%%

```lean
theorem double_eq_add (n : Nat) : double n = n + n := by
  unfold double
  omega

theorem twice_double (n : Nat) :
    twice double n = 4 * n := by
  simp only [twice, double]
  omega
```

# Literals, holes, options and universes
%%%
tag := "cast-hover-tour-misc"
%%%

```lean
def greeting : String := "hello, hovers"
def initial : Char := 'h'
def ignore : Nat → Nat := fun _ => 0

universe u
def pick {α : Sort u} (a : α) (_ : α) : α := a

set_option pp.proofs true in
theorem two_ne_zero : (2 : Nat) ≠ 0 := by decide
```

# A wide line
%%%
tag := "cast-hover-tour-wide"
%%%

This block scrolls sideways in a narrow preview; hovers still open in full
outside it.

```lean
def sumOfDoubles (xs : List Nat) : Nat := (xs.map double).foldl (fun acc x => acc + x) 0 + (xs.map (twice double)).length
```

```lean -show
end CastTour
```
