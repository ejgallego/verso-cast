/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR.ExportTable.Types
public import VersoCast.DocIR.ExportTable
public import VersoCast.DocIR.Envelope

/-! Pure Lean umbrella for `verso-cast-ir` v1 (`VersoCastDocIR` library).

Genre-agnostic core: dense array-indexed `ExportTable` (1-to-1 with
`SubVerso.Highlighting.Export`) and generic `Envelope` / `ValidatedEnvelope`.
Zero `Verso.*` and zero `Vir.*` imports, packaged in its own `lean_lib
VersoCastDocIR` so `precompileModules := true` downstream packages can import
and link it without pulling VIR C objects into the build. -/
