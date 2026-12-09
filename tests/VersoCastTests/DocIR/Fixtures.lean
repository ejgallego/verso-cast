/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import VersoCast.DocIR
public import SubVerso.Highlighting

/-! Canonical golden fixture builders for `verso-cast-ir` v1 (`VersoCast.DocIR`). -/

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
  { kind := .keyword none (some "kw-1") none, content := text }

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

/-- Canonical `valid-decl` golden envelope exercising every v1 `DeclSnippet`,
`DocInline`, `DocBlock`, and `ExportTable` construct. -/
def validDeclEnvelope : Envelope Json :=
  let (res, builder) := (do
    let sigWide ← ExportTable.Builder.addHighlighted sampleHighlighted
    let sigNarrow ← ExportTable.Builder.addHighlighted (.seq #[
      .token (mkKwTok "theorem"), .text "\n  ",
      .token (mkConstTok `Demo.add_zero "Demo.add_zero" "∀ (n : Nat), n + 0 = n" true
        (some "Adding zero on the right.") (some sampleRichFormatRaw))
    ])
    let inlineCode ← ExportTable.Builder.addHighlighted (.token (mkConstTok `Nat "Nat" "Type"))
    let blockCode ← ExportTable.Builder.addHighlighted (.seq #[
      .token (mkKwTok "#check"), .text " ", .token (mkConstTok `Nat.add "Nat.add" "Nat → Nat → Nat")
    ])
    let msgId ← ExportTable.Builder.addMessageContents sampleMessage
    let parentSig ← ExportTable.Builder.addHighlighted (.token (mkConstTok `Add "Add" "Type → Type"))
    let memberSig ← ExportTable.Builder.addHighlighted (.seq #[
      .token (mkConstTok `Demo.add "add" "Nat → Nat → Nat" true),
      .text " : ", .token (mkConstTok `Nat "Nat" "Type")
    ])
    return (sigWide, sigNarrow, inlineCode, blockCode, msgId, parentSig, memberSig)
  ).run {}
  let (sigWide, sigNarrow, inlineCode, blockCode, msgId, parentSig, memberSig) := res
  let docBlocks : Array (DocBlock Json) := #[
    .para #[
      .text "Plain ",
      .emph #[.text "italic"],
      .text " ",
      .bold #[.text "bold"],
      .text " ",
      .code "x + 0",
      .text " ",
      .math .inline "x = 0",
      .text " ",
      .other (.mathWithPrelude .display "\\N \\to \\N" "default") #[],
      .linebreak "\n",
      .link #[.text "Lean"] "https://lean-lang.org/",
      .text " ",
      .other (.typedLink (.external "https://example.org/docs")) #[.text "ext"],
      .text " ",
      .other (.typedLink (.siteRelative "/chapters/nat.html")) #[.text "site"],
      .text " ",
      .other (.typedLink (.anchor "sec-intro")) #[.text "anchor"],
      .text " ",
      .other (.typedLink (.localTarget "note-1")) #[.text "local"],
      .text " ",
      .footnote "fn1" #[.text "Footnote body"],
      .image "diagram" "/img/nat.svg",
      .other (.highlighted inlineCode) #[],
      .other (.deftech "natural number") #[.text "natural number"],
      .other (.tech "natural number") #[.text "nat"],
      .other (.crossRef "Demo.add_zero" "decl") #[.text "add_zero"],
      .other (.custom "vbp.experimental" 1 (json% {"badge": "beta"})) #[.text "fallback child"]
    ],
    .code "plain code block",
    .ul #[⟨#[.para #[.text "item 1"]]⟩],
    .ol 2 #[⟨#[.para #[.text "item 2"]]⟩],
    .dl #[⟨#[.text "Term"], #[.para #[.text "Definition"]]⟩],
    .blockquote #[.para #[.text "Quoted text."]],
    .other (.highlighted blockCode) #[],
    .other (.compilerOutput .info msgId true #["Meta.Tactic"]) #[],
    .other (.table 2 true (some #[.left, .right])) #[
      .para #[.text "Col A"], .para #[.text "Col B"],
      .para #[.text "1"], .para #[.text "2"]
    ],
    .other (.admonition "note" (some "Note title")) #[.para #[.text "Admonition body."]],
    .other (.docstringSection 2 "Examples") #[.other (.signature memberSig) #[]],
    .other (.custom "vbp.future" 1 (json% {"opaque": true})) #[.para #[.text "preserved block child"]]
  ]
  {
    revision := "golden-v1-decl"
    exports := builder.table
    body := .decl {
      decl := "Demo.add_zero"
      declKind := .«axiom»
      originalKind? := some .«theorem»
      bodyHidden := true
      visibility := .«protected»
      modifiers := #[.«noncomputable»]
      signatureWide := sigWide
      signatureNarrow? := some sigNarrow
      docstring? := some docBlocks
      sections := #[{
        kind := .fields
        label := "Fields"
        parents := #[parentSig]
        members := #[{
          owner := "Demo.AddMonoid"
          name := "add"
          visibility := .«public»
          signature := memberSig
          inheritedFrom := #["Add"]
          docstring? := some #[.para #[.text "Binary addition."]]
        }]
      }]
    }
  }

/-- Canonical `valid-chunk` golden envelope (2 decls sharing one ExportTable). -/
def validChunkEnvelope : Envelope Json :=
  let (res, builder) := (do
    let natTok := mkConstTok `Nat "Nat" "Type" false (some "Natural numbers")
    let sigA ← ExportTable.Builder.addHighlighted (.seq #[
      .token (mkKwTok "def"), .text " ", .token (mkConstTok `Demo.zero "Demo.zero" "Nat" true),
      .text " : ", .token natTok
    ])
    let sigB ← ExportTable.Builder.addHighlighted (.seq #[
      .token (mkKwTok "def"), .text " ", .token (mkConstTok `Demo.one "Demo.one" "Nat" true),
      .text " : ", .token natTok
    ])
    return (sigA, sigB)
  ).run {}
  let (sigA, sigB) := res
  {
    revision := "golden-v1-chunk"
    exports := builder.table
    body := .declChunk #[
      ("Demo.one", { decl := "Demo.one", declKind := .«def», signatureWide := sigB }),
      ("Demo.zero", { decl := "Demo.zero", declKind := .«def», signatureWide := sigA })
    ]
  }

end VersoCastTests.DocIR
