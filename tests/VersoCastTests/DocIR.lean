/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR
meta import VersoCast.DocIR
meta import VersoCastTests.DocIR.Fixtures

/-! Unit and golden-fixture tests for `VersoCastDocIR` (`verso-cast-ir` v1). -/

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

/-- One representative sample for every `SubVerso.Highlighting.Token.Kind` constructor
(splitting `.str` into `interpolation := false` and `true`). -/
private meta def allSubVersoTokenKinds : Array Token.Kind := #[
  .keyword (some `kw) (some "occ") (some "doc"),
  .delim (some `del) (some "occ") none,
  .const `Nat.add "Nat → Nat → Nat" (some "doc") true none,
  .anonCtor `Prod.mk "α → β → α × β" none none,
  .var ⟨`x⟩ "Nat" none,
  .wildcard "Nat" none,
  .str (some "hi") false,
  .str (some "hi") true,
  .option `pp.all `Lean.pp.all (some "doc"),
  .docComment,
  .sort (some "Type"),
  .levelVar `u,
  .levelOp "+",
  .levelConst 1,
  .moduleName `Init.Core,
  .withType "Nat",
  .num (some "Nat") none,
  .char 'a',
  .lineComment,
  .blockComment,
  .commentDelim,
  .operator (some `op) (some "occ") none,
  .bracket (some `br) (some "occ") none,
  .separator (some `sep) (some "occ") none,
  .unknown
]

-- 1-to-1 bijection across all 25 tags AND exact agreement with SubVerso's `Token.Kind.cssClass`.
#guard allTokenKindTags.size == 25
#guard allSubVersoTokenKinds.size == 25
#guard allTokenKindTags.all fun k => TokenKindTag.ofTag? k.toTag == some k
#guard allTokenKindTags.all fun k => TokenKindTag.ofCssClass? k.cssClass == some k
#guard allSubVersoTokenKinds.all fun k =>
  (TokenKindTag.ofSubVerso k).cssClass == k.cssClass &&
  TokenKindTag.ofCssClass? k.cssClass == some (TokenKindTag.ofSubVerso k)

-- RichFormat lowering strips raw SubVerso `cssClass` strings and rejects unrecognized classes.
#guard match RichFormat.ofSubVersoJson sampleRichFormatRaw with
  | .ok rf =>
    let encoded := (Lean.toJson rf).compress
    !(hasSubstr encoded "cssClass") &&
    rf.annotations == #[(0, { kind := .const, bind? := some "const-Nat" }),
                        (1, { kind := .delim, bind? := none })] &&
    ((Lean.fromJson? (α := RichFormat) (Lean.toJson rf)).toOption == some rf)
  | .error _ => false

#guard !(RichFormat.ofSubVersoJson "{\"fmt\": \"x\", \"annotations\": {\"0\": {\"cssClass\": \"bogus-class\"}}}").isOk

-- Direct lowering and SubVerso.Export remapping agree on text and O(V+E) validation.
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
    (match t1.validate with | .ok v => (v.checkCode id1).isOk | .error _ => false) &&
    (match t2.validate with | .ok v => (v.checkCode id2).isOk | .error _ => false)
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

-- Token semantics:
-- 1. `decl?` is populated ONLY for `.const`, `.anonCtor`, and `.option`'s declName (never keywords/levelVar/moduleName).
-- 2. `bind?` is populated ONLY for `.var` and syntax occurrence tokens (never const/sort).
-- 3. `isDef` is Bool; empty strings in `ExportTokenInfo` are omitted; repeated tokens deduplicate.
#guard
  let constTok := mkConstTok `Nat.add "Nat.add" "Nat → Nat → Nat" true (some "Addition")
  let emptySigTok : Token := { kind := .const `Empty.sig "" (some "") false none, content := "Empty.sig" }
  let kwTok := mkKwTok "theorem"
  let lvlTok : Token := { kind := .levelVar `u, content := "u" }
  let modTok : Token := { kind := .moduleName `Init.Core, content := "Init.Core" }
  let optTok : Token := { kind := .option `pp.all `Lean.pp.all (some "Show all"), content := "pp.all" }
  let sortTok : Token := { kind := .sort (some "Type universe"), content := "Type" }
  let varTok := mkVarTok `x "x" "Nat"
  let (tbl, _) := ExportTable.ofHighlighted (.seq #[
    .token constTok, .token constTok, .token emptySigTok, .token kwTok,
    .token lvlTok, .token modTok, .token optTok, .token sortTok, .token varTok
  ])
  let okConst := tbl.tokens[0]?.map (fun t => t.decl? == some "Nat.add" && t.isDef == true && t.bind?.isNone) == some true
  let okEmpty := tbl.tokens[1]?.map (fun t => t.decl? == some "Empty.sig" && t.isDef == false && t.info?.isNone) == some true
  let okKw := tbl.tokens[2]?.map (fun t => t.decl?.isNone && t.bind? == some "kw-occ-kw-1") == some true
  let okLvl := tbl.tokens[3]?.map (fun t => t.decl?.isNone && t.bind?.isNone) == some true
  let okMod := tbl.tokens[4]?.map (fun t => t.decl?.isNone && t.bind?.isNone) == some true
  let okOpt := tbl.tokens[5]?.map (fun t => t.decl? == some "Lean.pp.all" && t.opt? == some "pp.all" && t.bind?.isNone) == some true
  let okSort := tbl.tokens[6]?.map (fun t => t.decl?.isNone && t.bind?.isNone) == some true
  let okVar := tbl.tokens[7]?.map (fun t => t.decl?.isNone && t.bind? == some "var-x") == some true
  tbl.tokens.size == 8 && okConst && okEmpty && okKw && okLvl && okMod && okOpt && okSort && okVar

-- Forward-compatibility policy: unknown TokenKindTag degrades to `.unknown`; unknown JSON object fields ignored.
#guard (Lean.fromJson? (α := TokenKindTag) (.str "futureSubVersoKind")).toOption == some .unknown
#guard (Lean.fromJson? (α := ExportToken) (json% {"k": "futureKind", "c": "foo", "extraField": 123})).toOption ==
  some { k := .unknown, c := "foo" }

-- Parser recursion fuel cap rejects deeply nested untrusted FormatNode JSON.
private meta def deeplyNestedFormat : Nat → Json
  | 0 => .null
  | k + 1 => .arr #[Json.num 5, deeplyNestedFormat k]

#guard !(Lean.fromJson? (α := FormatNode) (deeplyNestedFormat 140)).isOk

-- Linear O(V+E) DAG check handles a depth-60 diamond DAG (2^60 expanded nodes) without blowup.
private meta def depth60Diamond : ExportTable := Id.run do
  let mut nodes : Array ExportCodeNode := #[.text "a"]
  for i in [0:60] do
    nodes := nodes.push (.seq #[i, i])
  return { code := nodes }

#guard match depth60Diamond.validate { maxDepth := 128, maxNodes := 50000 } with
  | .ok v =>
    (v.checkCode 10).isOk &&
    (match v.checkCode 60 with | .error msg => hasSubstr msg "maxNodes" | .ok _ => false)
  | .error _ => false

-- Cross-table cycle detection (code[0] -> span -> msg[0] -> term -> code[0]).
#guard match ({
    code := #[.span #[(Severity.info, 0)] 1, .text "ok"]
    messageContents := #[.term 0]
  } : ExportTable).validate with
  | .error msg => hasSubstr msg "cyclic"
  | .ok _ => false

-- Shared multi-root budget check (`checkRoots`).
#guard match ({ code := #[.text "a", .seq #[0, 0, 0, 0]] } : ExportTable).validate { maxNodes := 8 } with
  | .ok v =>
    (v.checkCode 1).isOk &&
    (match v.checkRoots #[1, 1] #[] with | .error msg => hasSubstr msg "maxNodes" | .ok _ => false)
  | .error _ => false

-- Generic Envelope round-trip, revision determinism, and header rejection.
#guard validEnvelope.revision == Envelope.computeRevision validEnvelope.kind validEnvelope.exports validEnvelope.payload
#guard (Envelope.parseAndValidate (Payload := Json) (Lean.toJson validEnvelope).compress).toOption.map (·.toEnvelope) ==
  some validEnvelope
#guard (Envelope.parseAndValidate (Payload := Json) (Lean.toJson validMultiRootEnvelope).compress).toOption.map (·.toEnvelope) ==
  some validMultiRootEnvelope
#guard !(Envelope.fromJson? (Payload := Json) (json% {"format": "other", "version": 1, "kind": "x", "revision": "r",
  "exports": {"tokens": [], "tokenInfos": [], "code": [], "messageContents": [], "goals": []}, "payload": null})).isOk
#guard !(Envelope.fromJson? (Payload := Json) (json% {"format": "verso-cast-ir", "version": 99, "kind": "x", "revision": "r",
  "exports": {"tokens": [], "tokenInfos": [], "code": [], "messageContents": [], "goals": []}, "payload": null})).isOk

-- Shared golden fixtures on disk (`tests/fixtures/doc-ir/`).
private meta def fixtureValidEnvelope : String := include_str "../fixtures/doc-ir/valid-envelope.json"
private meta def fixtureValidMultiRoot : String := include_str "../fixtures/doc-ir/valid-multi-root.json"
private meta def fixtureInvalidOob : String := include_str "../fixtures/doc-ir/invalid-oob.json"
private meta def fixtureInvalidDagBudget : String := include_str "../fixtures/doc-ir/invalid-dag-budget.json"
private meta def fixtureInvalidCycle : String := include_str "../fixtures/doc-ir/invalid-cycle.json"

private meta def validateDemoPayload (v : ValidatedExportTable) (payload : Json) : Except String Unit := do
  match payload.getObjValAs? Nat "rootCode" with
  | .ok id => discard <| v.checkCode id
  | .error _ => pure ()
  match payload.getObjValAs? (Array Nat) "roots" with
  | .ok ids => discard <| v.checkRoots ids #[]
  | .error _ => pure ()

#guard (Envelope.parseAndValidate (Payload := Json) fixtureValidEnvelope {} validateDemoPayload).toOption.map (·.toEnvelope) ==
  some validEnvelope
#guard (Envelope.parseAndValidate (Payload := Json) fixtureValidMultiRoot {} validateDemoPayload).toOption.map (·.toEnvelope) ==
  some validMultiRootEnvelope
#guard !(hasSubstr fixtureValidEnvelope "cssClass")
#guard !(hasSubstr fixtureValidMultiRoot "cssClass")
#guard match Envelope.parseAndValidate (Payload := Json) fixtureInvalidOob {} validateDemoPayload with
  | .error msg => hasSubstr msg "out-of-bounds"
  | .ok _ => false
#guard match Envelope.parseAndValidate (Payload := Json) fixtureInvalidDagBudget {} validateDemoPayload with
  | .error msg => hasSubstr msg "maxNodes"
  | .ok _ => false
#guard match Envelope.parseAndValidate (Payload := Json) fixtureInvalidCycle {} validateDemoPayload with
  | .error msg => hasSubstr msg "cyclic"
  | .ok _ => false

end VersoCastTests.DocIR
