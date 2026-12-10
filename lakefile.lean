import Lake
open Lake DSL

require verso from git "https://github.com/leanprover/verso" @
  "38c6773641843621c38125e220702c6230a3faae"
require lean_vir from git "https://github.com/leanprover/lean-vir" @
  "48ac7937c67276bb4df53a3800ab7cfb1ec170a9"

package «verso-cast» where
  leanOptions := #[⟨`experimental.module, true⟩]

@[default_target]
lean_lib VersoCast where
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
