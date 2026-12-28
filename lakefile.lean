import Lake
open Lake DSL

require verso from git "https://github.com/leanprover/verso" @
  "df1f1b371ac1dddb9f817ac91e54f4745ab6e0df"
require lean_vir from git "https://github.com/leanprover/lean-vir" @
  "7d3e04ca4797ccbe4f8e8b8f7163cdb0847593a3"

package «verso-cast» where
  leanOptions := #[⟨`experimental.module, true⟩]

/- Lake `roots` claim all descendants, even when `globs` build only the root.
Use `roots := #[]` with disjoint explicit `globs` (matching `lean-vir`) so
native `precompileModules := true` consumers importing pure server/data
modules never pull in the browser-VIR library or its `@[vir_js]` externs. -/

/-- Pure-native server and data modules (no browser-VIR or Infoview imports). -/
@[default_target]
lean_lib VersoCastServer where
  precompileLibrary := true
  roots := #[`VersoCastServer]
  globs := #[
    .one `VersoCastServer,
    .one `VersoCast.Markdown,
    .one `VersoCast.RenderPath,
    .one `VersoCast.Fingerprint,
    .one `VersoCast.SourceMap,
    .one `VersoCast.SourceMap.Concrete,
    .one `VersoCast.Debug.Types,
    .one `VersoCast.Renderer.Style.Sheet,
    .one `VersoCast.Manual.Preview.Changes,
    .one `VersoCast.Manual.Preview.Policy,
    .one `VersoCast.Manual.Preview.Timing,
    .one `VersoCast.Manual.Preview.Server,
    .one `VersoCast.Manual.Codec
  ]
  requiresModuleSystem := true

/-- Browser-VIR renderer and genre adapters (Infoview-free, no Node/esbuild needed). -/
@[default_target]
lean_lib VersoCast where
  roots := #[]
  globs := #[
    .one `VersoCast,
    .one `VersoCast.JsStrings,
    .one `VersoCast.Renderer.Style,
    .one `VersoCast.Renderer.HostComponents,
    .one `VersoCast.Renderer.Config,
    .one `VersoCast.Renderer.Identity,
    .one `VersoCast.Renderer.Changes,
    .one `VersoCast.Renderer.Table,
    .one `VersoCast.Renderer,
    .one `VersoCast.Highlighting.Keyboard,
    .one `VersoCast.Highlighting,
    .one `VersoCast.Highlighting.Markdown,
    .one `VersoCast.Blog,
    .one `VersoCast.Manual,
    .one `VersoCast.Debug
  ]
  requiresModuleSystem := true

/-- Optional Infoview preview client bridge (depends on `Vir.Infoview.Client.Types`). -/
lean_lib VersoCastPreview where
  roots := #[]
  globs := #[.one `VersoCast.Manual.Preview.Client, .one `VersoCast.Manual.Preview.Panel,
    .one `VersoCast.Manual.Preview.TimingView,
    .one `VersoCast.Manual.Preview.State,
    .one `VersoCast.Manual.Preview]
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
  roots := #[`VersoCastDemo, `VersoCastShowcase, `VersoCastPortal]
  requiresModuleSystem := true
