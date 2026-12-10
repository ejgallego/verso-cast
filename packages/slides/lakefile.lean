import Lake
open Lake DSL

require «verso-cast» from "../.."
require «verso-slides» from git "https://github.com/leanprover/verso-slides" @
  "538005139dab642df15956b9352e6b83d56fee15"

package «verso-cast-slides» where
  leanOptions := #[⟨`experimental.module, true⟩]

@[default_target]
lean_lib VersoCastSlides where
  requiresModuleSystem := true
