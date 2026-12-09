import Lake
open Lake DSL

require verso from git "https://github.com/leanprover/verso" @
  "c0fce8ca212d6a33d010c3be09bec07dfa3b9ed4"
require lean_vir from git "https://github.com/leanprover/lean-vir" @
  "1a7ce9a1110dcb79f175d9405fc102534d855c8f"

package «verso-cast» where
  leanOptions := #[⟨`experimental.module, true⟩]

@[default_target]
lean_lib VersoCast where
  requiresModuleSystem := true

-- Pure, genre-agnostic ExportTable + Envelope library (zero Verso/Vir imports).
-- Kept separate from `VersoCast` so `precompileModules := true` downstream
-- packages can link `VersoCast.DocIR` without compiling VIR C externs.
lean_lib VersoCastDocIR where
  srcDir := "doc-ir"
  roots := #[`VersoCast.DocIR]
  requiresModuleSystem := true

@[test_driver]
lean_lib VersoCastTests where
  srcDir := "tests"
  requiresModuleSystem := true

-- Test/demo assets come from VIR's locked resource, not a locally built Wasm.
lean_exe «cast-assets» where
  srcDir := "tests"
  root := `PrepareAssets

-- Pure Verso backend for the illustrative offline comparison (no VIR host externs).
lean_exe «cast-standard-html» where
  srcDir := "tests"
  root := `OfflineComparison

lean_exe «cast-blog-html» where
  srcDir := "tests"
  root := `BlogComparison

-- Native server-side writer fixture; no browser bindings enter its import graph.
lean_exe «cast-codec-input» where
  srcDir := "tests"
  root := `JsonSafeInput

-- Optional live example; the renderer library does not import Infoview.
lean_lib VersoCastExamples where
  srcDir := "examples"
  roots := #[`VersoCastDemo, `VersoCastShowcase]
  requiresModuleSystem := true
