/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
import Lean.Data.Json
import Vir.Resources.Pack
import Vir.Resources.Runtime
import Vir.Resources.Site

private def prepareRuntime : IO Unit := do
  let bundle := Vir.Resources.Runtime.bundle
  let some wasmPath := bundle.entryPath? "wasm"
    | throw <| IO.userError "VIR runtime resource has no wasm role"
  let some wasm := bundle.file? wasmPath
    | throw <| IO.userError "VIR runtime resource has no wasm payload"
  unless bundle.descriptor.compatibility.leanRevision == Lean.githash do
    throw <| IO.userError "VIR runtime resource does not match this Lean compiler"
  IO.FS.createDirAll ".vir"
  IO.FS.writeBinFile ".vir/runtime.wasm" wasm.bytes
  let metadata := Lean.Json.mkObj [
    ("contentId", Lean.toJson bundle.contentId),
    ("leanRevision", Lean.toJson bundle.descriptor.compatibility.leanRevision),
    ("virVersion", Lean.toJson bundle.descriptor.compatibility.virVersion),
    ("sha256", Lean.toJson <|
      (bundle.descriptor.files.find? (·.path == wasmPath)).map (·.sha256))]
  IO.FS.writeFile ".vir/runtime.json" metadata.compress
  IO.println s!"Prepared exact VIR runtime {bundle.contentId}"

private def prepareSite (pack output : System.FilePath) : IO Unit := do
  let .ok program := Vir.Resources.Pack.decode (← IO.FS.readBinFile pack)
    | throw <| IO.userError s!"Invalid VIR program pack: {pack}"
  let resources : Vir.Resources.ResourceSet := {
    runtime := Vir.Resources.Runtime.bundle, programs := #[program] }
  let site ← match resources.forSite "" with
    | .ok site => pure site
    | .error error => throw <| IO.userError s!"Cannot publish VIR site: {reprStr error}"
  for file in site.files do
    let dest := output / file.path
    if let some parent := dest.parent then IO.FS.createDirAll parent
    IO.FS.writeBinFile dest file.bytes
  let some programPack := site.programPacks[0]?
    | throw <| IO.userError "VIR site has no program pack"
  let config := Lean.Json.mkObj [
    ("runtimeModule", Lean.toJson site.runtimeModule),
    ("runtimeManifest", Lean.toJson site.runtimeManifest),
    ("programPack", Lean.toJson programPack)]
  IO.FS.writeFile (output / "vir-site.json") config.compress

def main : List String → IO Unit
  | [] => prepareRuntime
  | ["site", pack, output] => prepareSite pack output
  | _ => throw <| IO.userError "Usage: cast-assets [site PROGRAM.virres OUTPUT]"
