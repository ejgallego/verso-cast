/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR
public import SubVerso.Highlighting

/-! Genre-agnostic golden fixture builders for `verso-cast-ir` v1 (`VersoCastDocIR`). -/

public section
namespace VersoCastTests.DocIR
open Lean SubVerso.Highlighting VersoCast.DocIR

def sampleRichFormatRaw : String :=
  let fmt : Std.Format :=
    .group (.nest 2 (.append (.tag 0 (.text "Nat")) (.append .line (.tag 1 (.text "→ Nat"))))) .allOrNone
  let anns : Array (Nat × TokenAnnotation) := #[
    (0, { cssClass := "const", binding := some "const-Nat" }),
    (1, { cssClass := "built-in delim", binding := none })
  ]
  SubVerso.Highlighting.formatDataToJson fmt anns

def mkConstTok (name : Name) (text sig : String) (isDef : Bool := false)
    (docs : Option String := none) (sigFmt : Option String := none) : Token :=
  { kind := .const name sig docs isDef sigFmt, content := text }

def mkVarTok (id : Name) (text ty : String) : Token :=
  { kind := .var ⟨id⟩ ty none, content := text }

def mkKwTok (text : String) : Token :=
  { kind := .keyword (some `Lean.Parser.Command.theorem) (some "kw-1") none, content := text }

def sampleGoal : Highlighted.Goal Highlighted := {
  name := some "case.main"
  goalPrefix := "⊢ "
  hypotheses := #[{
    names := #[mkVarTok `x "x" "Nat", mkVarTok `y "y" "Nat"]
    typeAndVal := .token (mkConstTok `Nat "Nat" "Type" false (some "Natural numbers"))
    ppType := some sampleRichFormatRaw
  }]
  conclusion := .seq #[
    .token (mkVarTok `x "x" "Nat"),
    .text " = ",
    .token (mkVarTok `y "y" "Nat")
  ]
  ppConclusion := some sampleRichFormatRaw
}

def sampleMessage : Highlighted.MessageContents Highlighted :=
  .trace `Meta.Tactic (.text "simp closed goal") #[
    .append #[.text "using ", .term (.token (mkConstTok `Nat.add "Nat.add" "Nat → Nat → Nat")),
      .goal sampleGoal]
  ] true

def sampleHighlighted : Highlighted :=
  .seq #[
    .token (mkKwTok "theorem"),
    .text " ",
    .token (mkConstTok `Demo.add_zero "Demo.add_zero" "∀ (n : Nat), n + 0 = n" true
      (some "Adding zero on the right.") (some sampleRichFormatRaw)),
    .text " ",
    .span #[(Highlighted.Span.Kind.info, sampleMessage)]
      (.tactics #[sampleGoal] 0 4 (.token (mkKwTok "rfl"))),
    .point .warning (.text "unused variable"),
    .unparsed " -- trailing unparsed"
  ]

/-- Canonical single-envelope golden fixture exercising every `ExportTable` construct
with an opaque client payload. -/
def validEnvelope : Envelope Json :=
  let ((rootCode, msgId), builder) := (do
    let rootCode ← ExportTable.Builder.addHighlighted sampleHighlighted
    let msgId ← ExportTable.Builder.addMessageContents sampleMessage
    return (rootCode, msgId)
  ).run {}
  let payload := Json.mkObj [
    ("rootCode", Lean.toJson rootCode),
    ("messageId", Lean.toJson msgId)
  ]
  Envelope.mkWithRevision "demo-code" builder.table payload

/-- Canonical multi-root envelope exercising deduplication across shared tokens and `tokenInfos`. -/
def validMultiRootEnvelope : Envelope Json :=
  let ((codeA, codeB), builder) := (do
    let natTok := mkConstTok `Nat "Nat" "Type" false (some "Natural numbers")
    let codeA ← ExportTable.Builder.addHighlighted (.seq #[
      .token (mkKwTok "def"), .text " ", .token (mkConstTok `Demo.zero "Demo.zero" "Nat" true),
      .text " : ", .token natTok
    ])
    let codeB ← ExportTable.Builder.addHighlighted (.seq #[
      .token (mkKwTok "def"), .text " ", .token (mkConstTok `Demo.one "Demo.one" "Nat" true),
      .text " : ", .token natTok
    ])
    return (codeA, codeB)
  ).run {}
  let payload := Json.mkObj [
    ("roots", Json.arr #[Lean.toJson codeA, Lean.toJson codeB])
  ]
  Envelope.mkWithRevision "demo-multi" builder.table payload

end VersoCastTests.DocIR
