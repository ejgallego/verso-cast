# Verso Cast IR (`verso-cast-ir` v1)

Normative wire schema and packaging specification for `VersoCast.DocIR` (library `VersoCastDocIR`).

## 1. Scope & Ownership Boundary

`VersoCastDocIR` is a pure, genre-agnostic Lean library packaged separately from `VersoCast` (`srcDir := "doc-ir"`, zero `Verso.*` and zero `Vir.*` imports) so native `precompileModules := true` consumers can import and link it cleanly without compiling VIR C externs.

- **Owned by `verso-cast` (`VersoCastDocIR`)**:
  1. **`ExportTable`** (`VersoCast.DocIR.ExportTable.Types`, `VersoCast.DocIR.ExportTable`): dense `Nat`-indexed array serialization of `SubVerso.Highlighting.Export`, semantic `RichFormat` trees (zero raw CSS strings), the `ExportReader` interface, and the total O(V+E) 3-color memoized DAG/cycle validator (`ValidatedExportTable`).
  2. **Generic `Envelope`** (`VersoCast.DocIR.Envelope`): portable header (`format`, `version`, `kind`, `revision`), `exports`, opaque client `payload`, `Envelope.computeRevision`, and `ValidatedEnvelope`.
- **Owned by downstream clients** (e.g. `verso-blueprint`, reference manual, CLI tools):
  - Domain-specific payload schemas (such as declaration snippets, sections, members, manifest locators, or custom docstring genres) referenced through `Envelope Payload`.

`VersoCast.DocIR.ExportTable.Types` imports **nothing outside `Init`**, allowing browser VIR entry points to share its types and `ExportReader` interface without pulling `Lean.Data.Json` or `Std.Internal.Parsec` into Wasm bundles.

---

## 2. Generic Envelope (`verso-cast-ir` v1)

```json
{
  "format": "verso-cast-ir",
  "version": 1,
  "kind": "<client-defined kind>",
  "revision": "<hex content hash>",
  "exports": {
    "tokens": [],
    "tokenInfos": [],
    "code": [],
    "messageContents": [],
    "goals": []
  },
  "payload": {}
}
```

- `format`: MUST equal `"verso-cast-ir"`.
- `version`: MUST equal `1`.
- `kind`: opaque string naming the client payload contract (e.g. `"decl"`, `"decl-chunk"`).
- `revision`: content revision string; `Envelope.computeRevision` computes a deterministic 64-bit FNV-1a hex hash over `(format, version, kind, exports, payload)`.
- `exports`: chunk/envelope-local deduplicated `ExportTable`.
- `payload`: arbitrary client JSON referencing indices in `exports.code` and `exports.messageContents`.

---

## 3. Array-Indexed `ExportTable`

Replaces `SubVerso.Highlighting.Export`'s single global counter and decimal-keyed JSON maps with five dense `Nat`-indexed arrays:

### 3.1 `tokens : Array ExportToken` (Eager Render Entries)
```json
{
  "k": "const",
  "c": "Nat.add",
  "decl": "Nat.add",
  "bind": "var-x",
  "isDef": true,
  "opt": "pp.all",
  "info": 0
}
```
Optional fields (`decl`, `bind`, `opt`, `info`) are omitted when `none`; `isDef` is omitted when `false`.

- **`k`** (`TokenKindTag`): 1-to-1 with `SubVerso.Highlighting.Token.Kind` (25 tags):
  `keyword`, `delim`, `const`, `anonCtor`, `var`, `wildcard`, `str`, `strInterpolation`, `option`, `docComment`, `sort`, `levelVar`, `levelOp`, `levelConst`, `moduleName`, `withType`, `num`, `char`, `lineComment`, `blockComment`, `commentDelim`, `operator`, `bracket`, `separator`, `unknown`.
  - `TokenKindTag.cssClass` is guarded against `SubVerso.Highlighting.Token.Kind.cssClass` for every constructor so static HTML and React share the exact SubVerso class names (`<span class="{cssClass} token">`).
- **`decl`** (optional `String`): populated **only** for actual Lean declarations (`.const`, `.anonCtor`, and `.option`'s `declName`). Never populated for keywords, delimiters, level variables, or module names.
- **`bind`** (optional `String`): populated **only** for local binder variables (`var-<id>`) and syntax occurrence tokens (`kw-occ-<id>`). Redundant `const-`/`option-` strings and hash-dependent `sort-<hash>` bindings are omitted.
- **`isDef`** (`Bool`, default `false`): true when the token introduces a definition site.
- **`opt`** (optional `String`): option name for `.option` tokens.
- **`info`** (optional `Nat`): lazy index into `exports.tokenInfos`.

### 3.2 `tokenInfos : Array ExportTokenInfo` (Lazy Hover Payloads)
```json
{
  "signature": "Nat → Nat → Nat",
  "type": "Nat",
  "doc": "Addition of natural numbers.",
  "signatureFormat": { "fmt": ..., "annotations": [[0, { "k": "const", "bind": "const-Nat" }]] },
  "typeFormat": { "fmt": ... },
  "value": "42"
}
```
All fields are optional; empty strings are omitted; empty `ExportTokenInfo` records are not interned (`info` is omitted).

- **`RichFormat`** lowers upstream `SubVerso.Highlighting.formatDataToJson` into compact `FormatNode` trees (`null` = nil, `1` = line, `[2, force]` = align, `"..."` = text, `[3, indent, body]` = nest, `[4, l, r]` = append, `[5, body]` = group allOrNone, `[6, body]` = group fill, `[7, tagId, body]` = tag) plus sorted `[tagId, { "k": <TokenKindTag>, "bind"?: <String> }]` pairs. Raw CSS class strings never appear on the wire.

### 3.3 `code : Array ExportCodeNode` (Compact Tagged Arrays)
1-to-1 with `SubVerso.Highlighting.Highlighted`:
- `["t", tokenId]` — `.token`
- `["s", text]` — `.text`
- `["u", text]` — `.unparsed` (distinct from `.text`)
- `["seq", [codeId, ...]]` — `.seq`
- `["span", [[severity, msgId], ...], codeId]` — `.span`
- `["tactics", [goalId, ...], startPos, endPos, codeId]` — `.tactics` (flat `Array Nat` of goal IDs)
- `["point", severity, msgId]` — `.point`

Where `severity` is `"error"`, `"warning"`, or `"info"`.

### 3.4 `messageContents : Array ExportMsgNode`
- `["text", text]`
- `["goal", goalId]`
- `["term", codeId]`
- `["trace", className, msgId, [childMsgId, ...], collapsed]`
- `["append", [msgId, ...]]`

### 3.5 `goals : Array ExportGoal`
```json
{
  "name": "case.main",
  "goalPrefix": "⊢ ",
  "hypotheses": [
    { "names": [0, 1], "typeAndVal": 2, "ppType": { "fmt": ... } }
  ],
  "conclusion": 3,
  "ppConclusion": { "fmt": ... }
}
```
`hypotheses[*].names` index `exports.tokens`; `typeAndVal` and `conclusion` index `exports.code`.

---

## 4. Validation & Safety Invariants

- **Total O(V+E) DAG & cycle validation (`ExportTable.validate`)**:
  - Checks all cross-table indices are in-bounds (`tokens`, `tokenInfos`, `code`, `messageContents`, `goals`).
  - Performs a single total fuel-bounded 3-color DFS detecting any cycle across `code ↔ messageContents ↔ goals` and computing memoized `(depth, expandedNodes)` per node with saturating arithmetic (`cap := limits.maxNodes + 1`).
  - Produces a `ValidatedExportTable` supporting O(1) per-root checks (`checkCode`, `checkMessage`) and shared multi-root budget checks (`checkRoots`) against default limits `maxDepth := 128`, `maxNodes := 50_000`.
- **Build-time vs browser load-time**:
  - `ExportTable.validate` inspects every entry in the table (including hover-only messages and goals) and is designed for build-time / offline / test validation.
  - Browser VIR renderers read entries lazily via `ExportReader` (`code?` + `token?` eagerly; `tokenInfo?`, `msg?`, `goal?` on demand) and enforce depth/node limits during rendering.
- **Parser recursion cap**: `FormatNode.fromJson?` uses total fuel recursion capped at `maxJsonParseDepth := 128`.

---

## 5. Versioning & Forward-Compatibility Policy

- **Unknown `TokenKindTag` strings** decode as `.unknown` rather than failing.
- **Unknown JSON object fields** on `Envelope`, `ExportToken`, `ExportTokenInfo`, `ExportHypothesis`, `ExportGoal`, and `FormatAnnotation` are ignored on decode.
- **Breaking structural changes** (new `ExportCodeNode`/`ExportMsgNode` tags, changed arities, incompatible table layouts) MUST bump `Envelope.version`.
- Readers MUST reject envelopes whose `format ≠ "verso-cast-ir"` or whose `version ≠ 1`.
