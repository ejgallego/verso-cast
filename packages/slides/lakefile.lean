import Lake
open Lake DSL

require «verso-cast» from "../.."
require «verso-slides» from git "https://github.com/leanprover/verso-slides" @
  "ad0402e4d76c6efc8a397a3782ac4f652739264e"

package «verso-cast-slides» where
  leanOptions := #[⟨`experimental.module, true⟩]

@[default_target]
lean_lib VersoCastSlides where
  requiresModuleSystem := true
