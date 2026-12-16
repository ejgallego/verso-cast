import Lake
open Lake DSL

require «verso-cast» from "../.."
require «verso-slides» from git "https://github.com/leanprover/verso-slides" @
  "803b9b2999de78811c6d8ee39ea749b4029f75f1"

package «verso-cast-slides» where
  leanOptions := #[⟨`experimental.module, true⟩]

@[default_target]
lean_lib VersoCastSlides where
  requiresModuleSystem := true
