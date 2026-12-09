/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR.ExportTable.Types
public import VersoCast.DocIR.ExportTable
public import VersoCast.DocIR.Types
public import VersoCast.DocIR.Json

/-! Pure Lean umbrella for `verso-cast-ir` v1 (`VersoCast.DocIR`).

Zero `Vir.*` imports: safe for build-time static HTML/TeX generators,
exporters, CLI tools, and native tests. Browser VIR renderers import
`VersoCast.DocIR.Types` and `VersoCast.DocIR.ExportTable.Types` directly
so `Lean.Data.Json` stays out of Wasm bundles. -/
