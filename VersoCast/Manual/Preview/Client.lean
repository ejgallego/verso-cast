/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.Manual
public import VersoCast.Manual.Codec
meta import Vir.Compiler.Interface.JsonSafeDecoder
public import VersoCast.SourceMap
public import Vir.Browser
public import Vir.Infoview.Client

public section
namespace VersoCast.Manual.Preview
open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

/-- Immutable provenance of a rendered page, not permission to execute it.
Keep snapshotRef on the ordinary RPC path and use only its captured session.
The signal belongs to the originating selection, not the preview request. -/
structure PageInfo where
  session : Infoview.RpcSession
  signal : Browser.AbortSignal
  uri : String
  version : Nat
  snapshotRef : Js.Any
  hasErrors : Bool

/-- React retains a LeanRef to the snapshot of this runtime. -/
structure Snapshot where
  document : Verso.Doc.Part Verso.Genre.Manual
  sourceMap : SourceMap
  page : PageInfo

/-- An omitted or null JavaScript value, tested through VIR's checked wrappers. -/
def missing (value : Js.Any) : RuntimeM Bool := do
  if Js.Nullable.isNull (Js.Nullable.ofJs value) then return true
  Js.UndefinedOr.isUndefined (Js.UndefinedOr.ofJs value)

def natField? (raw : Js.Any) : RuntimeM (Option Nat) := do
  let some number ← Js.cast? (target := Js Float) raw | return none
  let value ← JsValue.toFloat number
  if !(← Js.Number.isInteger value) || value < 0 || value > 9007199254740991 then
    return none
  return some value.toUInt64.toNat

-- Share the native writer's checked NameMap adapter. Keep these concrete
-- decoders local to the preview protocol.
run_elab do
  Vir.Interface.JsonSafeDecoder.generate `VersoCast.Manual.Preview.decodeDocument
    (Lean.mkApp (Lean.mkConst ``Verso.Doc.Part) (Lean.mkConst ``Verso.Genre.Manual))
  Vir.Interface.JsonSafeDecoder.generate `VersoCast.Manual.Preview.decodeSourceMap
    (Lean.mkConst ``VersoCast.SourceMap)

/-- Pass the already checked version to the request policy before reading
the structured payload. A foreign getter must only be read once. -/
abbrev Decoder := Infoview.RpcSession → Browser.AbortSignal → Js.Object →
  (Js.String → Nat → RuntimeM Bool) → RuntimeM (Except String (Snapshot × Nat))

def createDecoder : RuntimeM Decoder := do
  let documentKey ← js#"document"
  let sourceMapKey ← js#"sourceMap"
  let bytesKey ← js#"documentBytes"
  let uriKey ← js#"uri"
  let versionKey ← js#"version"
  let hasErrorsKey ← js#"hasErrors"
  let snapshotRefKey ← js#"snapshotRef"
  return fun session signal reply accept => do
    let get (key : Js.String) := Js.Object.get reply key
    let stringField? (key : Js.String) := do Js.cast? (target := Js.String) (← get key)
    if ← missing (Js.erase reply) then return .error "Expected a preview reply"
    let some uri ← stringField? uriKey |
      return .error "Expected uri to be a string"
    let rawVersion ← get versionKey
    let some version ← natField? rawVersion |
      return .error "Expected version to be a non-negative safe integer"
    unless ← accept uri version do
      return .error "Preview reply does not match the requested page/version"
    let some hasErrors ← Js.cast? (target := Js Bool) (← get hasErrorsKey) |
      return .error "Expected hasErrors to be a boolean"
    let ref ← get snapshotRefKey
    if (← missing ref) || !(← Js.String.equal (← Js.typeof ref) (← js#"object")) then
      return .error "Expected snapshotRef to be an object"
    let some bytes ← natField? (← get bytesKey) |
      return .error "Expected documentBytes to be a non-negative safe integer"
    match ← decodeDocument (← get documentKey) with
    | .error error => return .error s!"Invalid document: {error}"
    | .ok document =>
      match ← decodeSourceMap (← get sourceMapKey) with
      | .error error => return .error s!"Invalid sourceMap: {error}"
      | .ok sourceMap =>
        let page : PageInfo := {
          session, signal, version, uri := ← JsValue.toString uri
          snapshotRef := ref, hasErrors := ← JsValue.toBool hasErrors }
        return .ok (⟨document, sourceMap, page⟩, bytes)

def documentMethod : RuntimeM Js.String := js#"VersoCast.Manual.Preview.Server.document"

abbrev Setup := EffectCallback

/-- A fresh signal per passive setup, including StrictMode replays. Native
cleanup and all pre-entry guards remain usable after runtime retirement. -/
def prepareRequest (method : Js.String) (session : Infoview.RpcSession)
    (owner : Browser.AbortSignal) (params : Js.Any)
    (resolve : Js.Object → RuntimeM Unit) (reject : Js.Any → RuntimeM Unit)
    (onException : RuntimeM Unit) : RuntimeM Setup :=
  EffectCallback.ofLean fun attempt => do
    let signal ← Browser.AbortSignal.any (← js#[owner, attempt])
    if ← Browser.AbortSignal.aborted signal then return
    let options ← Infoview.ClientRequestOptions.empty
    Infoview.ClientRequestOptions.setAbortSignal options signal
    let pending : Js.Promise Js.Object ← Infoview.RpcSession.callWithOptions session method params options
    let succeed ← Js.Function.ofLeanVoid resolve
    let fail ← Js.Function.ofLeanVoid reject
    let handled ← Js.Promise.thenVoidWithRejection pending
      (← Browser.AbortSignal.unlessAborted signal succeed)
      (← Browser.AbortSignal.unlessAborted signal fail)
    -- A throw in either handler rejects the chained Promise. Never inspect
    -- that exception here: even reading a foreign property can throw again.
    let recover ← Js.Function.ofLeanVoid fun (_ : Js.Any) => onException
    let guarded ← Browser.AbortSignal.unlessAborted signal recover
    -- The native void guard returns undefined, including after abort.
    discard <| Js.Promise.catchValue handled (JsHandleView.unsafeCast guarded)

end VersoCast.Manual.Preview
