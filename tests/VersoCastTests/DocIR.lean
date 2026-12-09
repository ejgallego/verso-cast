/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR
meta import VersoCast.DocIR
meta import VersoCastTests.DocIR.Fixtures

/-! Unit and golden-fixture tests for `VersoCast.DocIR` (`verso-cast-ir` v1). -/

public section
namespace VersoCastTests.DocIR
open Lean SubVerso.Highlighting VersoCast.DocIR

private meta def hasSubstr (haystack needle : String) : Bool :=
  (haystack.splitOn needle).length > 1

private meta def allTokenKindTags : Array TokenKindTag := #[
  .keyword, .delim, .const, .anonCtor, .var, .wildcard, .str, .strInterpolation,
  .option, .docComment, .sort, .levelVar, .levelOp, .levelConst, .moduleName,
  .withType, .num, .char, .lineComment, .blockComment, .commentDelim,
  .operator, .bracket, .separator, .unknown
]

-- 1-to-1 bijection across all 25 token kind tags and SubVerso CSS classes.
#guard allTokenKindTags.size == 25
#guard allTokenKindTags.all fun k => TokenKindTag.ofTag? k.toTag == some k
#guard allTokenKindTags.all fun k => TokenKindTag.ofCssClass? k.cssClass == some k

-- RichFormat lowering strips raw SubVerso `cssClass` strings cleanly.
private meta def sampleRichFormat? : Option RichFormat :=
  RichFormat.ofSubVersoJson? sampleRichFormatRaw

#guard sampleRichFormat?.isSome
#guard match sampleRichFormat? with
  | some rf =>
    let encoded := (Lean.toJson rf).compress
    !(hasSubstr encoded "cssClass") &&
    rf.annotations == #[(0, { kind := .const, bind? := some "const-Nat" }),
                        (1, { kind := .delim, bind? := none })] &&
    ((Lean.fromJson? (α := RichFormat) (Lean.toJson rf)).toOption == some rf)
  | none => false

-- Direct lowering and SubVerso.Export remapping agree on text and validity.
private meta def directExport : ExportTable × Nat :=
  ExportTable.ofHighlighted sampleHighlighted

private meta def remappedFromSubVerso : Except String (ExportTable × Nat) :=
  let exported := sampleHighlighted.exportCode
  let (res, builder) := (ExportTable.Builder.addSubVersoExport exported.toExport exported.top).run {}
  match res with
  | .ok rootId => .ok (builder.table, rootId)
  | .error e => .error e

#guard match directExport, remappedFromSubVerso with
  | (t1, id1), .ok (t2, id2) =>
    (t1.plainText id1).toOption == some "theorem Demo.add_zero rfl -- trailing unparsed" &&
    (t2.plainText id2).toOption == some "theorem Demo.add_zero rfl -- trailing unparsed" &&
    (t1.validateCode id1).isOk &&
    (t2.validateCode id2).isOk &&
    t1.validateReferences.isOk &&
    t2.validateReferences.isOk
  | _, _ => false

-- Distinct ["s", ...] vs ["u", ...], flat tactics [goalId, ...], zero cssClass on wire.
#guard
  let (tbl, _) := directExport
  let hasText := tbl.code.any fun | .text " " => true | _ => false
  let hasUnparsed := tbl.code.any fun | .unparsed " -- trailing unparsed" => true | _ => false
  let hasFlatTactics := tbl.code.any fun | .tactics #[0] 0 4 _ => true | _ => false
  let serialized := (Lean.toJson tbl).compress
  hasText && hasUnparsed && hasFlatTactics &&
  !(hasSubstr serialized "cssClass") &&
  ((Lean.fromJson? (α := ExportTable) (Lean.toJson tbl)).toOption == some tbl)

-- Deduplication: repeated tokens reuse both token and tokenInfo indices.
#guard
  let tok := mkConstTok `Nat.add "Nat.add" "Nat → Nat → Nat" false (some "Addition")
  let (tbl, _) := ExportTable.ofHighlighted (.seq #[.token tok, .text " + ", .token tok])
  tbl.tokens.size == 1 && tbl.tokenInfos.size == 1

-- Round-trip and validation checks on constructed envelopes.
#guard validDeclEnvelope.validate.isOk
#guard validChunkEnvelope.validate.isOk
#guard (Envelope.parseAndValidate (Lean.toJson validDeclEnvelope).compress).toOption == some validDeclEnvelope
#guard (Envelope.parseAndValidate (Lean.toJson validChunkEnvelope).compress).toOption == some validChunkEnvelope

-- Unsupported format / version / kind are rejected cleanly.
#guard !(Envelope.fromJson? (json% {"format": "other", "version": 1, "kind": "decl", "revision": "r",
  "exports": {"tokens": [], "tokenInfos": [], "code": [], "messageContents": [], "goals": []},
  "payload": {"decl": "x", "declKind": "def", "signatureWide": 0}})).isOk
#guard !(Envelope.fromJson? (json% {"format": "verso-cast-ir", "version": 99, "kind": "decl", "revision": "r",
  "exports": {"tokens": [], "tokenInfos": [], "code": [], "messageContents": [], "goals": []},
  "payload": {"decl": "x", "declKind": "def", "signatureWide": 0}})).isOk
#guard !(Envelope.fromJson? (json% {"format": "verso-cast-ir", "version": 1, "kind": "part", "revision": "r",
  "exports": {"tokens": [], "tokenInfos": [], "code": [], "messageContents": [], "goals": []},
  "payload": {"decl": "x", "declKind": "def", "signatureWide": 0}})).isOk

-- Shared golden fixtures on disk (validated by native Lean here and by the browser VIR JS reader).
private meta def fixtureValidDecl : String := include_str "../fixtures/doc-ir/valid-decl.json"
private meta def fixtureValidChunk : String := include_str "../fixtures/doc-ir/valid-chunk.json"
private meta def fixtureInvalidOob : String := include_str "../fixtures/doc-ir/invalid-oob.json"
private meta def fixtureInvalidDagBudget : String := include_str "../fixtures/doc-ir/invalid-dag-budget.json"
private meta def fixtureInvalidCycle : String := include_str "../fixtures/doc-ir/invalid-cycle.json"

#guard (Envelope.parseAndValidate fixtureValidDecl).toOption == some validDeclEnvelope
#guard (Envelope.parseAndValidate fixtureValidChunk).toOption == some validChunkEnvelope
#guard !(hasSubstr fixtureValidDecl "cssClass")
#guard !(hasSubstr fixtureValidChunk "cssClass")
#guard match Envelope.parseAndValidate fixtureInvalidOob with
  | .error msg => hasSubstr msg "out-of-bounds"
  | .ok _ => false
#guard match Envelope.parseAndValidate fixtureInvalidDagBudget with
  | .error msg => hasSubstr msg "maxNodes"
  | .ok _ => false
#guard match Envelope.parseAndValidate fixtureInvalidCycle with
  | .error msg => hasSubstr msg "maxDepth"
  | .ok _ => false

end VersoCastTests.DocIR
