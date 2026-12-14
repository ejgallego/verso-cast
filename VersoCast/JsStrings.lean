/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Vir.Js

public section

namespace VersoCast.JsStrings

open Lean.Vir
open scoped Lean.Vir.Js

/-- JavaScript property names shared by every renderer invocation. -/
structure Keys where
  key : Js.String
  className : Js.String
  style : Js.String
  title : Js.String
  source : Js.String
  start : Js.String
  href : Js.String
  precedence : Js.String
  dataLanguage : Js.String
  dataVersoMathMode : Js.String
  dataVersoBlock : Js.String
  dataVersoListItem : Js.String
  dataVersoPart : Js.String
  dataVersoRenderId : Js.String
  dataVersoIdentityOrigin : Js.String
  dataVersoKind : Js.String
  dataVersoChange : Js.String
  dataVersoFocus : Js.String
  dataVersoExtension : Js.String
  dataVersoChangedBlockCount : Js.String
  dataVersoFocusBlock : Js.String

/-- Fixed JavaScript values shared by every renderer invocation. -/
structure Values where
  empty : Js.String
  inline : Js.String
  display : Js.String
  changed : Js.String
  cursor : Js.String
  structural : Js.String
  explicit : Js.String
  fingerprint : Js.String
  positional : Js.String
  mathInlineClass : Js.String
  mathDisplayClass : Js.String
  unsupportedExtensionClass : Js.String
  structuralExtension : Js.String
  partClass : Js.String
  blockClass : Js.String
  blockChangedClass : Js.String
  blockFocusedClass : Js.String
  blockChangedFocusedClass : Js.String
  listItemClass : Js.String
  listItemFocusedClass : Js.String
  documentClass : Js.String
  bareClass : Js.String
  inlineClass : Js.String
  /-- Element type of the shared stylesheet. -/
  styleTag : Js.String

structure Fixed where
  keys : Keys
  values : Values

private def createKeys : RuntimeM Keys := do
  return {
    key := ← js#"key"
    className := ← js#"className"
    style := ← js#"style"
    title := ← js#"title"
    source := ← js#"source"
    start := ← js#"start"
    href := ← js#"href"
    precedence := ← js#"precedence"
    dataLanguage := ← js#"data-language"
    dataVersoMathMode := ← js#"data-verso-math-mode"
    dataVersoBlock := ← js#"data-verso-block"
    dataVersoListItem := ← js#"data-verso-list-item"
    dataVersoPart := ← js#"data-verso-part"
    dataVersoRenderId := ← js#"data-verso-render-id"
    dataVersoIdentityOrigin := ← js#"data-verso-identity-origin"
    dataVersoKind := ← js#"data-verso-kind"
    dataVersoChange := ← js#"data-verso-change"
    dataVersoFocus := ← js#"data-verso-focus"
    dataVersoExtension := ← js#"data-verso-extension"
    dataVersoChangedBlockCount := ← js#"data-verso-changed-block-count"
    dataVersoFocusBlock := ← js#"data-verso-focus-block"
  }

private def createValues : RuntimeM Values := do
  return {
    empty := ← js#""
    inline := ← js#"inline"
    display := ← js#"display"
    changed := ← js#"changed"
    cursor := ← js#"cursor"
    structural := ← js#"structural"
    explicit := ← js#"explicit"
    fingerprint := ← js#"fingerprint"
    positional := ← js#"positional"
    mathInlineClass := ← js#"vir-verso-math inline"
    mathDisplayClass := ← js#"vir-verso-math display"
    unsupportedExtensionClass := ← js#"vir-verso-extension-unsupported"
    structuralExtension := ← js#"structural:extension"
    partClass := ← js#"vir-verso-part"
    blockClass := ← js#"vir-verso-block"
    blockChangedClass := ← js#"vir-verso-block vir-verso-block-changed"
    blockFocusedClass := ← js#"vir-verso-block vir-verso-block-focused"
    blockChangedFocusedClass := ← js#"vir-verso-block vir-verso-block-changed vir-verso-block-focused"
    listItemClass := ← js#"vir-verso-list-item"
    listItemFocusedClass := ← js#"vir-verso-list-item vir-verso-block-focused"
    documentClass := ← js#"vir-verso-document"
    bareClass := ← js#"vir-verso-bare"
    inlineClass := ← js#"vir-verso-inline"
    styleTag := ← js#"style"
  }

/-- Construct once after opening a runtime; all renderer calls borrow these handles. -/
def Fixed.create : RuntimeM Fixed := do
  return { keys := ← createKeys, values := ← createValues }

end VersoCast.JsStrings
