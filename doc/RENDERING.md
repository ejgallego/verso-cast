# Rendering guide

Cast takes a `Verso.Doc.Part genre` and produces a React subtree. The
[README](../README.md#use-cast-in-a-project) shows a minimal component factory;
the [showcase](../examples/VersoCastShowcase.lean) adds a widget and React state.
Your application prepares the document and supplies its surrounding interface,
assets, resolved references and numbering.

Create `Renderer.Styles.create` once in the component factory. The styles are
read-only native objects, reused by rendering callbacks; each node gets fresh
props. Native styles, attributes and component handles belong to the VIR
runtime that created them. For live rendering, unmount the React tree before
disposing that runtime. Do not share its handles with another runtime.

## Presentation and theming

Cast's own elements carry classes and `data-*` attributes, not inline styles. One
shared stylesheet, `Renderer.Style.sheet`, gives them their look. The document
renders it as a React `<style>` element with `href`/`precedence`: React 19
moves it into the page head and keeps one copy per page, and React SSR emits it
once ahead of the markup. Its id follows the sheet's content, so documents
from Cast builds with different sheets each keep their own.
`Renderer.Style.Sheet` has no imports, so a static HTML emitter can
ship the same text.

When the host already supplies the sheet, set `includeStylesheet := false`
in `Renderer.Options` to omit it from an embedded render.

Cast wraps element selectors in `:where(...)` for zero specificity. The
caption's `::before` follows that selector. A host class can override either
without `!important`. Colours, fonts and
spacing are `--verso-*` custom properties, which fall back to VS Code theme
variables and then to light and dark values through CSS `light-dark()`. Set,
for example, `--verso-token-keyword`, `--verso-surface`, `--verso-link` or
`--verso-block-gap` on any ancestor to restyle a document.
`Renderer.Style.versoToken` builds such a value for extension styles.

Cast never sets `color-scheme`. The host does, for example
`:root { color-scheme: light dark; }` for a page that follows the system,
and the `light-dark()` fallbacks follow it. A host fixed to a light theme stays
light under a dark system setting.

These are the hooks for host CSS:

| Hook | Marks |
| --- | --- |
| `.vir-verso-document` | the root, drawn as a card |
| `.vir-verso-bare` | the root without the card, see [Embedding](#embedding-blocks-and-inlines) |
| `.vir-verso-inline` | the root of `renderInlines` |
| `.vir-verso-part` | a section |
| `[data-verso-kind]` | a block's kind: `paragraph`, `code`, `table`, or an extension's own kind |
| `code.hl.lean` | highlighted Lean |
| `.hl.lean .token` | a token; SubVerso's `Token.Kind.cssClass` words name its kind |
| `[data-verso-message-severity]` | a compiler message: `error`, `warning` or `info` |
| `[data-verso-hover-popover]` | an open token hover, see [Token hovers](#token-hovers) |
| `.vir-verso-block-focused`, `.vir-verso-block-changed` | focus and change markers |

Tokens use the markup Verso's own HTML emits (`<span class="keyword token">`,
`<span class="literal string token">`), so a stylesheet written for Verso's
pages colours Cast's tokens too.

Blocks are spaced by their container's grid gap, not their own margins. An
extension's container that holds blocks should be such a grid: pass
`styles.part` to `attributes`. Its gap is `--verso-block-gap`, like the
document's. `styles.aside` sets off primary content, such as docstrings, with a
side rule. Pass `styles.plain`, no style, for an element that keeps its own
layout, such as a `pre` or a `table`, or that holds inline content. List items, description
values and table cells are spaced by the stylesheet instead. A
`data-verso-label` attribute on a container shows its value as a small caption,
which stays out of the document's text. `Highlighting` code blocks follow the
same rules: outside a Cast document they keep the browser's `pre` margins.

## Embedding blocks and inlines

`Renderer.render` draws a whole part as a document. Two entry points draw less,
for content embedded in another interface, such as a hover or a side panel:

- `Renderer.renderBlocks styles blocks options renderers` draws blocks in a
  `div`, without a section or a heading.
- `Renderer.renderInlines styles inlines options renderers` draws inlines in a
  `span.vir-verso-inline`. It is phrasing content, valid inside a paragraph.

`options.chrome` picks the root's look. The default, `.document`, is a card.
`.bare` keeps the block layout but drops the card's border, padding and
background, and inherits the host's text colour. Embedded content usually wants
`.bare`.

`Renderers.renderLink?` lets the application draw links, for example to route a
declaration link inside the application. It receives the key, the destination
and the lazy children; returning `none` keeps the plain `<a href>`.

Footnotes render in place and links keep their destinations. Cast generates
no anchor IDs for them. A live keyboard hover uses a temporary ID to link
its description to the focused token.

## Genre extensions

Pass a `Renderer.Renderers genre` record to `Renderer.render` to handle your
genre's inline roles, block directives and section metadata. Here is a simple
component that displays every inline extension as highlighted text:

```lean
import VersoCast
open VersoCast Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

def createMarkedView {genre : Verso.Doc.Genre} (document : Verso.Doc.Part genre) :
    RuntimeM (FunctionComponent Props) := do
  let styles ← Renderer.Styles.create
  let handlers : Renderer.Renderers genre := {
    renderInline? := fun key _ children => do
      return some (← jsx%{<mark key={← JsValue.ofString key}>
        {Js.Array.ofArray (← children ())}</mark>}) }
  FunctionComponent.ofLean fun _ =>
    Renderer.render styles document (renderers := handlers)
```

In an adapter, match the genre's extension values and return `none` for cases
you do not handle. Cast then displays an extension placeholder with its stored
children. `inlineName` and `blockName` supply names for those placeholders. An
inline extension whose children show content renders only those children,
dotted-underlined, so its name does not interrupt the sentence; the name stays
in `data-verso-extension` and, with `debug`, in a tooltip. Without visible
children, the name marker remains.
Invalid extension data can use the same fallback.

Callbacks receive lazy children, so a replacement can omit content without
rendering it first. The essential contract is:

| Action | Children/default callback | Return |
| --- | --- | --- |
| Decline | Do not call | `none` |
| Replace or decorate | Call once if needed | `some node` |
| Hide | Do not call | `some` keyed empty fragment |

Use the supplied sibling-local key on inline replacements. Block callbacks get
an attribute builder that adds the key, source address and focus/change markers.
Inline output must be valid phrasing content, such as `span` or `code`.

Extension callbacks are render helpers, not React hook scopes. For a stateful
extension, create a stable ordinary component in the factory and return a node
for it. React owns that component's hooks and state. The same callbacks work
for live rendering and SSR; content created only by effects is absent from SSR.

### Sections

`renderPart?` receives a part's metadata, the part without its own metadata,
and a lazy `renderDefault` callback. Descendant metadata is preserved.
Return `none` to use the ordinary section layout, or delegate to
`renderDefault none` when decorating it. `renderDefault (some header)` replaces
the heading without copying section traversal. The header receives rendered
title nodes, fresh attributes and a level clamped to h6; return the matching
hN element. Call the default at most once and return `some` after using it.

The showcase supplies all three hooks: a badge role, a callout directive and
heading anchors derived from section metadata.

### Structured block children

`Renderer.BlockChildren` offers several views of a directive's stored content:

- `render ()` keeps the ordinary block wrappers.
- `splitParagraph? ()` exposes a leading paragraph's attributes/inlines and a
  separate lazy body, useful for summaries and captions.
- `listItems? ()` exposes cells of a single unordered list as lazy attributes
  and block contents. `Renderer.Table.render` groups them into a table with
  explicit `thead`/`tbody`; malformed dimensions consume no cells.
- `renderWith decorate` applies a decorator to fresh props while constructing
  each visible child root, rather than inspecting finished React nodes.

Shape inspection renders nothing. Choose one view and consume each selected
child at most once. Source addresses and sibling keys preserve their original
positions when wrappers are omitted. With positional identities, preparing
these child views is linear in the selected sequence.

Concatenations forward decorators; transparent adapters can forward them by
using `renderWith`. Ordinary wrappers decorate only their own root. Nested
decorators run inner-first, outer-last. Preserve source and identity fields;
Cast writes reserved key/navigation fields afterward. `Renderer.appendClass`
appends a cached native suffix, including its leading space, without a
Lean/native string round trip for each child.

## Manual documents

Import `VersoCast.Manual`, create `Manual.createRenderers styles` in the factory,
and pass the result as `renderers`. It renders built-in Lean source, compiler
output, inline Lean, tactic snippets, signatures, docstrings, tables, file
examples, paragraph groups and syntax-error diagnostics. Output preserves
message severity, summary flags and trace-expansion settings. Tables retain
headers and alignment. Glossary terms display without unresolved links.
Valid `index` and `see` annotations do not display their indexing metadata;
any supplied children remain visible. No index or target anchors are generated,
and malformed annotation data keeps the visible fallback.

Tokens and messages use the shared stylesheet. Tokens show Verso's hovers.
`Manual.createRenderers styles (some highlighter)` uses your highlighter, to
change them, act on clicks, or share it with your own code; `some .plain`
draws static code; see [Token hovers](#token-hovers).
`Manual.renderers` is a smaller record that supplies extension names only,
useful when building your own adapter. The core `VersoCast` import does not
import Manual.

For an explicit server-to-VIR document boundary, the separate
`VersoCast.Manual.Codec` import provides `Manual.Codec.encodeDocument` and a
checked, import-wide `NameMap String` adapter. Send the encoded String, parse it in
JavaScript, then pass it to a typed entry with public `callWith` selecting
`argumentRepresentation: "json-safe-v1"`. This experimental format requires
the matched VIR compiler/runtime; it is not Verso's `ToJson` schema. See the
[codec acceptance notes](DEVELOPMENT.md#generated-document-codec-acceptance)
for coverage of both `callWith` and the Lean-side decoder used by the preview.

Reference-manual-specific examples, proof states, grammar, attribute roles,
syntax-kind labels and TODO notes belong to the
[validation consumer](../tests/reference-manual/CastManualPreview/Extensions.lean).
They are not part of the generic Manual adapter. See the
[reference-manual setup](DEVELOPMENT.md#lean-reference-manual-validation) to try it.

### Optional checked-page preview

Create a stable `bridge ← VersoCast.Manual.Preview.create` once per VIR
runtime. The Lean component owns the request, decoder, page history and timing.

#### Infoview widget

The editor supplies React 19 and the optional `@leanprover/infoview` 0.16.x
peer. The headless preview works without the editor package.

Use the same entry point as the [reference widget](../tests/reference-manual/widget.mjs).
Create the component once at module scope so cursor movement preserves its state.

```js
import { createInfoviewWidget } from "verso-cast/infoview";
import VirShell from "__VIR_SHELL__";

export default createInfoviewWidget(VirShell);
```

The [reference build](../tools/setup-reference-manual.mjs) keeps `react`,
`@leanprover/infoview` and `__VIR_SHELL__` external. Its
[Lean widget module](../tests/reference-manual/CastManualPreview.lean)
resolves the shell placeholder to the registered VIR widget by hash. The manual
uses `CastManualPreview.previewWidget` with the generated `widgetProps` because
its custom wrapper supplies the live page host. Importing `Vir.Infoview`
makes the matching Wasm available from the Lean server. Cast
passes the original widget props and a stable `pageHost` component to that
shell. In your Lean entry point, render `pageHost` with `page := bridge.page`.
Pass `locate := bridge.locate` to enable double-click navigation to source.
The host gets the file and cursor directly from the editor's `pos` prop.

Cast observes edits, close, file progress and server events above the shell.
It anchors each generation's RPC session at the start of the file. Cursor
movement updates the panel without requesting another page. The default
panel includes Debug, cursor following, change highlighting and retry after
fatal progress. Page errors are advisory. Each executable block still needs
its own server admission check.

The [Lean panel](../VersoCast/Manual/Preview/Panel.lean) keeps settings across
refreshes and retries. A new document or runtime gets fresh settings. The
native frame measures the sticky header, scrolls the focused block into view
and forwards double-clicks to the editor. Rebuild the Lean widget and the
JavaScript host together when adopting this panel. For each application module
whose code the widget captures, pair the ordinary import with a plain
`meta import`, for example `meta import VersoCast.Manual.Preview`. Lake
then tracks the implementations behind the imported API. On Lean 4.37.1,
`meta import all` can miss a change to a privately imported helper.
See the [reference widget](../tests/reference-manual/CastManualPreview.lean).

For custom controls use `createInfoviewWidget(VirShell, Panel)`. The panel
receives `state`, `position`, `processing`, `reveal(range)` and a `retry`
callback when processing has failed. Other props from the Lean page host,
including `locate`, are available under `bridge`. To keep the default controls
with custom wording, render `PreviewPanel` from `verso-cast/preview` with
these props and optional `retryLabel` and `pageErrorTitle` strings.

#### Other hosts

Applications that already own editor subscriptions can use
`verso-cast/preview` independently of Infoview. Pass `bridge.page` as
`page` and supply a panel or reuse `PreviewPanel`.

```js
import { useEffect, useState } from "react";
import { createPreviewDocument, Preview, PreviewContent, PreviewTiming } from "verso-cast/preview";

function Panel({ state, debug, cursor, highlightChanges }) {
  // Keep the last cursor for the displayed page during a refresh.
  const [held, setHeld] = useState(null);
  const current = state.matchesSelection && cursor != null;
  if (current && (held?.line !== cursor.line || held?.character !== cursor.character))
    setHeld({ line: cursor.line, character: cursor.character });
  return <>
    <PreviewTiming state={state} visible={debug} />
    <PreviewContent state={state} debug={debug} cursor={current ? cursor : held}
      highlightChanges={highlightChanges} />
  </>;
}

function Connected({ owner, page, session, ...options }) {
  const [document, publish] = useState({ selection: null, epoch: 0 });
  useEffect(() => owner.connect(session, publish), [owner, session]);
  return <Preview key={document.epoch} owner={owner} selection={document.selection}
    page={page} panel={Panel} {...options} />;
}
```

Create one `owner = createPreviewDocument(uri)` per open document **above**
the replaceable widget so it hears edits even when no runtime is mounted.
Include the editor in the subscription dependencies. A new editor can
provide different event sources for the same URI.
Forward edits to `owner.change(version)`, progress to `owner.progress(version, busy)`
or `owner.fail(version)`, and server events to `owner.stop(reason)` and
`owner.restart()`. Use `owner.refresh()` for an explicit retry after fatal
progress. Call `owner.close()` on close. A new open of the same URI gets a
fresh epoch and can start with a lower version. See the
[Infoview adapter](../js/infoview.mjs).

Connect the generation's session in a passive effect. Its cleanup detaches
the session and aborts the selection. The host keeps a frozen snapshot of
editor facts across that gap. The document epoch changes on close. The
request revision advances even when React batches busy and idle together.
A full host remount starts with an unknown version.

The [Lean page](../VersoCast/Manual/Preview/Policy.lean) checks versions before
decoding and again when applying a queued result. The [editor owner](../js/preview-document.mjs)
checks the same rule on display acknowledgement. Both use the current floor.

| Evidence for the open file | Acceptable reply version |
|---|---|
| No version yet | Any nonnegative safe integer, including zero |
| Worker progress or an accepted page | At least the minimum known version |
| Local edit | Exactly the edited version, subject to the same minimum |

After an error the page can ask the host for one retry on matching idle
progress. When reconnecting with a pending edit it can also replace an
in-flight request this way. The retry
itself cannot schedule another. If the editor misses an edit, busy or fatal
progress at a newer version replaces the old exact version with a lower
bound and drops the earlier edit's timing. Idle alone cannot do this.
A server restart preserves the edit and
its timestamp if available. Explicit shutdown drops both and keeps the
version.

The Lean page acknowledges its validated version in a layout effect. A reply
received under Suspense waits for reveal before acknowledgement. The owner
checks that the selection still belongs to this request and epoch and that
the version still matches. Only then does it advance the minimum version
and consume the pending edit. A response overtaken by a new selection before
commit cannot replace the displayed page or become the basis for highlighting
changes. A new request after React Activity reconnects reads the pending edit
again, so an already measured edit becomes a refresh.

Mount `PreviewTiming` once in the header, even when hidden. Its layout effect
records one measurement per displayed update, from the edit notification
(or request) through commit. The browser supplies clock readings. Lean builds
a typed `Debug.Report` with up to 30 samples and renders `Debug.Panel` directly.
If the browser clock is unavailable, out of order or beyond JavaScript's
safe integer range in nanoseconds, the page still loads and the report uses
only server phases. Hiding debug preserves history. Replacing the runtime
resets it. Omitting the component skips the report.

`state.status.kind` is `idle`, `loading`, `ready` or `error`. `state.lastGood`
carries the accepted `value`, `version`, advisory `hasErrors` and originating
`selection`. Use its session and signal with the displayed snapshot. Require
both `state.matchesSelection` and a live `state.lastGood.selection.signal`
for live actions. After an edit, the last request can still be `ready`
while `matchesSelection` is already false. If React renders with a retired
selection, the default panel shows “Waiting for a page…” even if that
request was loading or failed. A live request still shows its loading
message or error. A hidden Suspense subtree can
receive a reply while its layout effects are disconnected.

`bridge.locate(data, path)` returns `{found, range}`: the LSP range of the
top-level block or heading at a render path in a decoded snapshot, for
revealing it with the editor's `revealLocation`. Nested paths resolve to their
nearest mapped ancestor. Check the displayed selection before navigating.
An edit aborts its signal before React updates the panel.

`cursor` is an LSP `{line, character}` in the displayed page's version, or
`null`; the view outlines the block or heading there through the page's source
map, without a request. While `matchesSelection` is false the editor's cursor
addresses a newer version: keep passing the last one until the page catches up.
`highlightChanges` marks the blocks that changed from `state.previousGood`, the
last earlier version of the same file. Lean compares each pair once. A
same-version refresh preserves that comparison.

Each immutable selection carries `{session, uri, signal, expectedVersion?}`.
With an owner, `selection.document` returns the current frozen snapshot of
scalar facts. Keep the session, signal and Lean values local to the widget
generation. A retired selection never follows a newer document.
Use a cursor-independent RPC session whose environment contains the server
module. The owner aborts the selection synchronously on replacement. Stop
execution owners at the same boundary. When the exact version is unknown,
the live `minVersion` still applies before decoding and publishing.

The Lean page uses VIR's `UI.React.useCommittedEffect` for each request.
VIR gives each setup a fresh signal linked to the selection. Native guards
prevent both Promise handlers and their recovery callback from entering a
retired runtime. Cast checks `isCurrent` before decoding, after decoding and
inside queued updates. A hidden Suspense tree keeps its request. Replacing
or removing the page invalidates the request before the next layout effects
run, even while passive cleanup is still pending.

Custom RPC adapters should return ordinary Promises, as Infoview does.
If the RPC call throws before returning a Promise, Cast handles the thrown
value as a rejection of that request. A replayed effect can therefore retire
the failure before it reaches the panel or triggers a retry. The request
signal stays live until cleanup, as it does for an asynchronous rejection.
Other setup errors propagate to React. For example, an adapter that
returns `undefined` instead of a Promise reaches the nearest React error
boundary. Return a rejected Promise to report a request failure in the
preview panel.

Do not wrap reply delivery in `React.startTransition`. When React replays a
low-priority update after a later edit has retired the selection, the preview
can briefly return to an earlier page while the next request loads. This
can also change the baseline for highlighting. The selection signal still
gates live actions.

A new `page` component type remounts the entire page state,
so a replacement runtime cannot receive the old runtime's snapshot. Unmount
before disposing the runtime. Non-blank RPC `invalidParams` messages reach
the panel. Other request failures use a generic message. If processing a
reply or rejection throws, the panel reports an error and keeps the last
successful page disabled until a fresh request succeeds.

`Config.createRenderers` runs once with cached styles and returns a function
from the displayed `PageInfo` and `matchesSelection : Bool` to extension handlers. Create stable extension
components in the outer factory; select their current snapshot authority in
the returned callbacks. `PageInfo.snapshotRef` is the exact native RPC reference;
send it only through its captured `PageInfo.session`, not a newer cursor session.
Never stringify, clone or reconstruct that reference, and never use a version
as a React key. `PageInfo.signal` is the exact native `AbortSignal` from the
original selection. The composed signal belongs only to the request.
`matchesSelection` becomes false while last-good content is retained; pass it
to interactive children to disable stale controls without changing their keys.
It is a local display flag, not a server freshness lease.

There is no precommit publication callback or stored freshness field.
Bind execution to each rendered child's captured `PageInfo`, with native effect
ownership tied to `PageInfo.signal`, rather than retargeting old
controls to a global latest reference. Last-good content
and disclosure state remain visible during loading or failure, but that does
not grant it current execution authority. Cursor-only renders with unchanged
inputs do not request the document again.

#### Migrating a JavaScript preview host

Rebuild the Lean widget and JavaScript host together. In the Infoview,
wrap the registered shell with `createInfoviewWidget` and remove the
local subscriptions, session anchor and timing store. Pass custom
renderers and execution controls through the widget props. Other hosts that used
`usePage` should pass `bridge.page` to `Preview` and read the committed
state in their panel. Remove the `bridge.request` and `bridge.decode` props.
Replace `renderPage` with `PreviewContent` and pass the panel's `state`
to `PreviewTiming` to display measurements. If the host runs workers,
stop them when the selection signal aborts.

In Lean, use `VersoCast.Manual.Preview.create` to build the bridge.
For a custom view, pass the decoder from `createDecoder` and your view to
`createPage`. It owns the request through VIR's `UI.React.useCommittedEffect`
and checks freshness again when React processes the result. This replaces
the old `Setup` and `prepareRequest` API. The RPC helper is private.

#### Server API

The optional server module is `VersoCast.Manual.Preview.Server`.

- `withPage` captures one final snapshot's metadata, environment, options
  and evaluated `Part Manual`. It waits for checking and diagnostic reporting;
  `hasErrors` is a fact, not a decision about whether an entry may execute.
- The `document` RPC returns `{uri, version, snapshotRef, document, sourceMap,
  hasErrors, timing}`. The ordinary RPC envelope keeps the opaque
  `snapshotRef : WithRpcRef Page`. The generated VIR codecs carry `document`
  and `sourceMap` as structured values. The client checks the URI and version
  before decoding either field. The preview no longer serializes the document
  a second time for Debug. Older clients that require `documentBytes` must
  upgrade with the server. New clients ignore that field in older replies.
- Rebuild the server and widget together and restart the Lean server. Hosts
  forwarding the RPC result untouched need no adapter. Test transports that
  previously supplied `documentJson` and `sourceMapJson` should use
  `VersoCast.Manual.Codec.documentValue` and `sourceMapValue`. Parsing the
  old Verso strings would give the wrong schema. Typed `Nat` fields, including
  source coordinates, travel as decimal strings. The public cursor and
  `locate` APIs still use numeric LSP positions. Extension data of type
  `Lean.Json` uses JavaScript number precision. Encode exact large identifiers
  in extension data as strings.
- For a browser fixture, write `(VersoCast.Manual.Codec.documentValue part).compress`
  to disk in Lean. Read that file as UTF-8 text and pass
  `document: JSON.parse(text)` and `sourceMap: { entries: [] }` in the reply.
  [The browser helpers](../tests/browser/preview-fixture.mjs) show nonempty
  source ranges and small synthetic documents.
- Consumer RPCs call `requireMatchingVersion ref.val` before and after costly
  work. It checks URI/version and explicit/edit cancellation against that
  request's context. Lean's session-scoped reference decoder owns reference
  validity. `requireErrorFree` additionally offers whole-page execution admission;
  a recovered document remains available to preview independently.

On the pinned Lean worker, edits advance document versions; closing/reopening
the file or reloading imports replaces the worker and retires its RPC sessions.
No scheduler pointers, processing trees or client-supplied generation stamps
are retained. Custom same-version reprocessing *within* one RPC session is not
covered; supporting it would require an explicit upstream lifecycle token.

There is no global snapshot registry, document traversal or arbitrary entry
execution endpoint. Consumers own runnable-entry admission and independent
signature checks. A successful request is relative to its request context, not
a lease preventing subsequent edits; cancellation and post-await client guards
remain necessary. Drop old client references on replacement/unmount and retain
Lean's normal RPC reference lifecycle.

This API is experimental. See the [validation coverage](DEVELOPMENT.md#lean-reference-manual-validation)
for native server and controlled browser checks versus remaining editor gates.

For custom code presentation, `VersoCast.Highlighting` renders stored SubVerso
tokens with Verso's markup. Call `Highlighting.render value key` and wrap the
result in `code.hl.lean`, which the stylesheet colours. The optional root key
defaults to `"root"`; supply distinct sibling-local keys when composing
multiple highlighting leaves. A token's `data-binding` names what it refers to
(`const-Nat.add`, `var-…`, `kw-occ-…`), as in Verso's pages, so a host can
mark every occurrence of a binding. `Highlighting.renderMessage` draws a compiler
message, and `Highlighting.markSeverity` marks your own element as one.

`Highlighting.renderExport tokens code root` draws SubVerso's deduplicated
`Export` tables, given as arrays indexed by key, without rebuilding the
`Highlighted` tree. It returns `none` for a missing key or a cyclic table.

### Markdown docstrings

Import `VersoCast.Markdown` to parse a docstring with Lean's Markdown parser.
The result uses ordinary Verso blocks and works with any genre. For example,
when no extensions are needed, use `Verso.Doc.Genre.none`.

```lean
def docBlocks (source : String) : Except String (Array (Verso.Doc.Block Verso.Doc.Genre.none)) :=
  VersoCast.Markdown.parseBlocks source
```

The adapter needs no browser runtime. It resolves reference links, enables
dollar-delimited math and keeps code as text. It treats headings as bold
paragraphs and nested headings as italic paragraphs. On raw HTML, images
or thematic breaks it returns an error so the caller can display the original source.

The parser keeps link destinations without validating their schemes.
For untrusted Markdown, check destinations against the host's URL policy
in `Renderers.renderLink?`. Return `some` with an inert label for a rejected
link. Returning `none` lets the renderer create an anchor with the original URL.

For floating tooltips, import `VersoCast.Highlighting.Markdown`. Create
the hook once with your renderer styles and a stable portal destination.

```lean
let highlighter ← Highlighting.Highlighter.create {
  hover := ← Highlighting.createMarkdownHover styles
} (portalTarget? := some layer)
```

The hook uses `Renderer.renderBlocks` with bare chrome and reuses the host's
Cast stylesheet. A standalone host should load `Renderer.Style.sheet` once,
as in the [portal example](../examples/browser/portal.mjs). It needs a portal
because paragraphs and lists cannot live inside an inline tooltip. Link
labels keep their formatting without adding interactive controls. Explicit
line breaks start a new line and inline code preserves spaces. Math
shows its source by default. Pass `(mathComponent? := some math)` to
`createMarkdownHover` to use the same component as the surrounding document.

The hook parses only the current docstring. It reuses up to eight results
per hook, keyed by the exact source. Parsing runs on the browser thread
before the hover delay, so sources over `maxBytes` (1024 UTF-8 bytes by
default) appear in full as plain text. Unsupported or empty conversions
also preserve the source. Ordinary highlighters need no Markdown import.

### Token hovers

A `Highlighting.Highlighter` draws highlighted code whose tokens show hovers.
Create it once in the component factory with `Highlighter.create hooks`, then
call `highlighter.code value key?` or
`highlighter.codeExport tokens code root key?`. Both return a `code.hl.lean`
element; wrap it in a `pre` for a block. `Highlighter.plain` draws the same
code without hovers. The Manual and Blog adapters create one with the default
hooks; pass yours as `some highlighter`, which also lets your own code share
it, or `some .plain` for static code. To try hovers in VS Code, open the
[hover tour](DEVELOPMENT.md#lean-reference-manual-validation) in the reference
manual copy.

```lean
let highlighter ← Highlighting.Highlighter.create {
  hover := fun token => Highlighting.hoverContent renderMarkdown token.kind
  activate? := fun token => match token.kind with
    | .const name .. => some (openDeclaration name)
    | _ => none }
```

- **What a hover shows.** `TokenHooks.hover` maps a token to its content.
  - The default, `Highlighting.hoverContent`, matches Verso's pages and
    markup: a constant's signature, then `span.sep` and its `.docstring`; a
    variable's or literal's type; a keyword's or option's docstring; and
    universe notes.
  - It also shows the docstrings of operators, delimiters, brackets and
    separators, and the types of holes.
  - Docstrings show as written by default. Supply phrasing content through
    `hoverContent`'s `docs` or use [Markdown docstrings](#markdown-docstrings)
    for formatted blocks in a portal.
- **Where it renders.**
  - A hover renders in its own component, so it may use React hooks.
  - To contain failures in custom content, pass the host's
    [`createBoundary(React).Boundary`](#host-components) to
    `Highlighter.create hooks (boundary? := some boundary)`. Only an open
    hover mounts the boundary. If the custom component fails to render,
    Cast reports the error through the boundary's `onError` and displays
    the built-in hover for that token, if it has one. Moving to a different
    token or reopening the hover tries the custom renderer again.
    Event handlers and asynchronous work still handle their own errors.
  - By default the hover renders inside the code element, which may sit in a
    paragraph. Use phrasing content there. Its text and a scoped `style` are
    part of the code element's `textContent` while open. Copy the original
    source or remove both from a clone before reading its text.
  - To try a floating hover, pass a stable `Browser.Element` as
    `Highlighter.create hooks (portalTarget? := some layer)`. Cast uses
    VIR's `React.createPortal` to render a `div` into that layer. The hover
    may contain blocks and leaves the code's source text intact. Provide
    the layer in the same document, outside clipping and transformed
    ancestors. Keep it in the same theme and inside any modal dialog.
    The host owns the layer. It must outlive the highlighter.
  - Run `npm run demo:portal` and open `_out/portal/index.html` to compare
    the two modes offline with real Lean docstrings. Inspect a token on the
    right to see its Markdown source on the left. Toggle clipping and watch
    the source readouts while a tooltip is open.
  - `hover` runs when the pointer reaches the token, before the delay, so it
    should be cheap; start slow work in an effect.
- **Token content.** `TokenHooks.renderContent?` can replace a token's inner
  content with decorative phrasing markup (such as muted namespace prefixes
  with `<wbr>`), or return `none` to keep `token.content` as plain text. Cast
  still owns the outer `<span class="... token" data-verso-token="true">`,
  `data-binding`, occurrence index and action attributes, and resolves pointer
  events from nested spans back to that token. The callback runs once per
  occurrence during rendering. Keep React hooks in a component and leave
  interactive controls outside the token content.
- **Clicks and activation.** `TokenHooks.activate?` returns an action for a
  token, for example to open its declaration, or `none`. Use
  `TokenHooks.activateAt?` instead when the action needs the activated token's
  outer DOM element, for example to anchor a child popup. It receives that
  element on both pointer clicks and keyboard Enter/Space and takes precedence
  over `activate?` when both return `some`. Tokens with an action are marked
  `data-verso-token-action` and show a pointer. A double click, which selects
  the token's text, acts once.
- **Keyboard access.** Tab visits each live code sample once, initially at
  its first token. Left and Right move by token. Home and End go to the
  first and last tokens. Tab and Shift+Tab leave the sample, and returning
  to it restores the last token while it remains mounted. Browser shortcuts
  with modifiers keep their usual behaviour.
  - Keyboard focus outlines the token and shows its hover immediately.
    `aria-describedby` links the focused token to the rendered tooltip.
    Escape dismisses both keyboard and pointer hovers without activating
    the token. Escape inside a keyboard hover's control returns focus
    to the token. A control can handle Escape itself with `preventDefault`.
  - Moving the pointer over the same token or across whitespace keeps
    the keyboard hover. Switching input on the same token preserves host
    state, including a failure fallback. A focused control inside the
    popup keeps focus as the pointer moves. Selecting popup text can blur
    the token, in which case leaving the sample dismisses the popup.
  - Enter or Space runs the focused token's action once per press, preferring
    `activateAt?` over `activate?`. For a token without an action, either
    key reopens its description.
  - VIR's `UI.React.useRovingFocus` manages the Tab stop and arrow navigation.
    Cast assigns button roles to eligible actionable tokens after mount.
    Static output, `Highlighter.plain` and code inside a link, button or
    editable region add neither.
  - VIR's `UI.React.useDismiss` handles outside presses, focus changes and
    Escape. Cast also clears a keyboard hover when focus leaves the document
    and preserves selections inside the popup. Keys used to compose text
    stay with the input method.
  - The most recently opened VIR layer gets Escape first. A portal hover
    consumes it even when the pointer opened it and focus stayed elsewhere.
    An enclosing panel with its own Escape handler should respect
    `defaultPrevented`. If its handler runs before VIR's document listener,
    defer dismissal while the panel contains a `[data-verso-hover-popover]`
    or a portal's source token marked with `[data-verso-hover-anchor]`.
    This lets the first Escape close the tooltip and the next close the
    panel. A token with no tooltip leaves Escape to the host.
- **Pointer behaviour.**
  - A hover opens once the pointer rests on its token for
    `--verso-hover-delay` (300ms), and its token is highlighted then.
  - Moving onto other code, or out of the code element, closes it.
  - The pointer can move into the hover, for example to select text or press a
    link. Mouse-over, click and double-click events inside a hover stop there, so handlers
    above the code element, including document listeners, do not see them.
  - When the code changes under an open hover, the hover closes unless the
    same token, kind and target included, is still at its place.
- **Placement.**
  - In portal mode, VIR's `UI.React.useFloating` tracks the token on scroll
    and resize and allows pointer travel across the gap. A pointer preview
    closes on exit even if its token retains focus. Activating a token by
    keyboard or pointer closes its portal preview. Set `--verso-hover-delay`
    on a shared ancestor of the layer and the code to keep the popup and
    highlight in sync. The layer determines the popup's DOM tab order.
    Keep portal tooltips descriptive and provide keyboard access to any
    actions on the token itself.
  - In the default mode, where CSS anchor positioning is supported, the hover is fixed to
    the viewport, hangs below its token and flips to stay on screen. An
    ancestor with a `transform` or `filter` becomes its containing block
    instead, and it flips within that.
  - Without CSS anchors the default hover sits below the code, so reaching it
    can cross other tokens.
  - A transformed scrolling `pre` can clip a fixed hover. Without CSS
    anchors, positioning the scrolling `pre` alone can cause clipping.
    A portal outside that container avoids the clip.
  - Each code element scopes its anchor and highlight (`anchor-scope`,
    `@scope`), so pages may hold any number of code elements and React roots.
- **Markup.**
  - Code elements with hovers carry `data-verso-hovers`, and tokens
    `data-verso-token-index`, their index among the code element's token
    occurrences. Pointer targets resolve to the enclosing token belonging
    directly to that `code` element, so decorative spans returned by
    `renderContent?` stay part of their token while nested code samples inside
    hovers stay isolated.
  - Verso's own `data-verso-hover` is not used, so Verso themes keyed on it
    do not apply to Cast's tokens.
  - The open hover is `[data-verso-hover-popover]`.
- **Cost.**
  - A token's hover is built only when the pointer or keyboard reaches it.
  - Moving between tokens re-renders only the code element's own nodes, not
    its tokens.
  - Server rendering emits no open hover.
  - An unmounted highlighter holds nothing alive. `test:snippet` checks this,
    and the rest of its hover behaviour, on React 19 and `preact/compat`.
- **Theming.** Set `--verso-hover-bg`, `--verso-hover-text`,
  `--verso-hover-border` and `--verso-token-hover` on any ancestor. In VS Code
  they fall back to the editor's hover-widget colours.
- **Not yet covered.**
  - A touch can open a hover that stays until another touch. Offer another
    way to reach what an action opens on touch-only devices.
  - Verso's rich signature formats (`signatureFormat`): signatures show as
    plain text.
  - Goals and messages attached to tactic spans.

## Blog pages and posts

Import `VersoCast.Blog` and create `Blog.createRenderers genre styles` in the
factory. It supports Page and Post through their `BlogGenre` instances, handling
highlighted Lean, compiler messages, lexed text, HTML spans/divs and docstring
containers. Blog and Manual share token and compiler-message presentation.
Summarized messages use native disclosures; ordinary messages stay expanded.
Disclosure state survives redraws while the block's React identity is retained.
Docstring sections turn their leading title paragraph into a heading and retain
the following body blocks. Levels 0–5 map to `h1`–`h6`; a missing title paragraph
or an out-of-range level keeps the visible fallback and its children.

The client supplies publication metadata, heading IDs, authors/dates and themes.
References, registered site components and arbitrary HTML blobs/wrappers/details
retain named fallbacks. Highlighted Lean shows Verso's hovers, and
`Blog.createRenderers genre styles highlighter` takes a
[highlighter](#token-hovers) as Manual does. The
[Post fixture](../tests/VersoCastTests/Blog.lean) shows the metadata hook and
distinct DOM ID prefixes for multiple document instances.

## Optional Slides package

Slides support lives in `packages/slides`. Add it at the Cast revision you pin:

```lean
require «verso-cast-slides» from git "https://github.com/ejgallego/verso-cast" @
  "<cast-commit>" / "packages/slides"
```

For a local checkout:

```lean
require «verso-cast-slides» from "/path/to/verso-cast/packages/slides"
```

The package uses its same-checkout Cast core and pins Verso Slides; no separate
core dependency is needed. Keep the matching Lean toolchain.

```lean
import VersoCastSlides
open VersoCast Lean.Vir.React

def createSlidesView (document : Verso.Doc.Part VersoSlides.Slides) :
    ReactM (FunctionComponent Props) := do
  let styles ← Renderer.Styles.create
  let handlers ← VersoCast.Slides.createRenderers styles
  FunctionComponent.ofLean fun _ =>
    Renderer.render styles document (renderers := handlers)
```

The adapter shows the whole deck with notes and fragments visible. Notes are a
dashed, captioned container rather than a quotation. It supports
class roles/directives, nested decorations, code and compiler output, images,
and basic column-header tables. Vertical/background metadata is annotated; a
background colour is shown as a swatch beside the slide, so theme text stays
readable;
navigation and Reveal.js grouping are left to the client. Arbitrary HTML/CSS,
diagrams, animations and richer tables remain named fallbacks. Row headers,
striped tables and separator/custom-padding flags are declined; supported
tables use Cast's preview styles rather than Reveal.js border styling.

Attribute extensions accept strings for `class`, `id`, `title`, `role`, `lang`,
`dir`, `aria-label`, `aria-hidden`, `aria-labelledby`, `aria-describedby`, and
lowercase `data-*` names outside Cast's `data-verso-*` namespace. A rejected
field declines the whole extension, preserving its children. Generic wrappers
have neutral styles so authored layout classes can take effect.

`createRenderers styles resolveImage` optionally accepts a pure
`VersoSlides.ImgSrc → Option String` URL mapping. The default `Slides.imageUrl?`
preserves remote URLs and declines project-relative paths. Empty/unresolved
URLs keep the fallback; clients publish assets and supply their mapping.
Image alt text, class and width/height are retained.

Stored Lean/slide code uses the shared token classes. Fragments, click targets,
tactic ranges, diagnostic severity and panel/stretch requests are annotated,
but hover/panel/reveal behavior is not implemented. Hidden hover/goal content
is omitted. Command output is escaped, and non-Lean code preserves its source
without syntax highlighting. Code decoders operate on checked compiler exports
per render; malformed data keeps the fallback. Cyclic reference graphs and
resource limits are not validated, so this is not a hostile-input decoder.
The returned renderer record can be extended with your math and metadata hooks.

## Optional math leaf

Without a math component, Cast shows formula source. The optional JS helper
creates a stable KaTeX component shared by live rendering and SSR:

```js
import katex from "katex";
import "katex/dist/katex.css";
import { createMathComponent } from "verso-cast/katex";

const MathFormula = createMathComponent(katex); // once, outside render
```

The helper is exported by this repository's npm package, currently not published
to the registry. A client must make that package available to its JS bundler
separately from its Lake dependency. The Lean-only build needs neither npm nor
KaTeX.

Pass the native React function as `Renderer.Renderers.mathComponent?`. It
receives `source`, `data-verso-math-mode` and caller attributes. Clients supply
KaTeX, CSS/fonts and any genre-specific source preparation.

A project's TeX macros go in the component, which reads its prelude before
every formula:

```js
const ProjectFormula = createMathComponent(katex, {
  prelude: String.raw`\newcommand{\NN}{\mathbb{N}}`,
});
```

Each formula reads the prelude afresh, so a formula's own `\gdef` never reaches
another. Create one component per prelude.

The leaf uses `renderToString` with HTML and accessible MathML during rendering.
Memoization depends only on source and display mode; correctness does not rely
on retaining the memo. TeX is untrusted (`trust: false`), parse failures remain
visible, and every computation gets a fresh macro table. Only KaTeX-produced
HTML enters the inner-HTML boundary. See the [math demo](DEVELOPMENT.md#demos).

## Host components

A host can mount its own React components in place of extensions: a Verso Run
placement, a Blueprint graph. Cast mounts each one inside the host's error
boundary, so a component that throws replaces only itself.

In JavaScript, create the boundary once per React runtime, with the host's
React 19 instance or `preact/compat`.

```js
import { createBoundary } from "verso-cast/boundary";
const { Boundary, useBoundarySignal } = createBoundary(React, { onError });
const registry = { "run-placement": RunPlacement, "blueprint-graph": Graph };
```

### Components in the same VIR runtime

Use `HostMount.ofLean` when the extension and its component run in the same
Lean program. Create the factory once so React keeps the component type and
its hook state across renders. The factory returns a function from an ordinary
Lean value to a mount. The input can include functions and needs no JSON codec.

For example, a genre with a `.note` block carrying a `Note` value can wrap
its rendered paragraphs and compute a title in Lean.

```lean
structure Note where
  revision : Nat
  title : Nat → String

-- In the renderer factory, with the host's Boundary:
let host ← Renderer.HostComponents.create boundary (fun _ => none)
let note ← Renderer.HostMount.ofLean "note" (fun (n : Note) => toString n.revision)
  (children := true) fun n attrs children => do
    let title ← (n.title n.revision).toJs
    jsx%{<aside @props={attrs}><strong>{pure title}</strong>{pure children}</aside>}
let renderers : Renderer.Renderers g := {
  host? := some host
  hostBlock? := fun
    | .note n => some (note n)
    | _ => none }
```

The render callback runs inside the boundary as a React component and may
use hooks. It receives the current Lean value, the root attributes and the
native React children. Spread the attributes to preserve navigation, change
markers and cursor focus. Use `hostInline?` for phrasing content.

The input travels through a runtime-local VIR reference. The boundary gets
the React element as its child and skips registry lookup. Visible text,
React keys and boundary metadata still cross into JS.
Use the same runtime for the factory and its mounts. Create fresh factories
for server rendering, hydration or a replacement runtime.

The second argument chooses when to clear an error and cancel old work.
Use a stable revision or a constant for components that reset only when
their identity or name changes. A fixed key still delivers new input.
Supply `staticFallback? := some fun value attrs => ...` for the server and
initial hydration render. The live child mounts after hydration.

### External components

Use `HostComponents.fromRegistry` to mix Lean components with registered
JavaScript components. Supply native props in a `.registry` target. The
renderer prepares them only when the named component exists. Keep this
step pure and safe on the server. It runs while building the document,
before the error boundary. Use hooks inside the component or its owner.

For a block with an ID and source text, choose the source as the reset key
if changing it should cancel the running computation.

```lean
let host ← Renderer.HostComponents.fromRegistry boundary registry names
let renderers : Renderer.Renderers g := {
  host? := some host
  hostBlock? := fun
    | .placement id source => some {
        name := "run-placement"
        resetKey := source
        target := .registry (do
          js%{ "id" := (← id.toJs), "source" := (← source.toJs) })
        children := true }
    | _ => none }
```

#### Migrating from JSON props

Rebuild the Lean program and bundle the JavaScript boundary from the same
Cast revision. Older programs send `json` and will show the error fallback
on a new boundary. Static-site data is unchanged. For live previews, see the
[separate document RPC migration](#server-api).

* Replace the Lean `props` array with `target := .registry …`. Use
  `.registry Js.Object.empty` for a component with no props. Replace
  `resetKey? := some key` with `resetKey := key`. If you previously relied on
  automatic resets when props changed, choose a revision that tracks the
  work to cancel. Use `""` for a fixed key. `HostMount.ofLean` is unchanged.
* Direct JavaScript users pass `componentProps` as an object alongside
  `component`, for example `<Boundary component={Graph} componentProps={{ nodes }} resetKey={revision} />`.
* Reuse nested objects, arrays and callbacks when their inputs are unchanged.
  A fresh array on every cursor move can trigger graph layout again. Prepare
  it in the owning component with `Hooks.useMemo` keyed by the graph data
  revision, or reuse the array from the current snapshot. Keep native values
  in their own runtime. Prepare fresh values for SSR and hydration.

#### Mount behavior

- **Lookup.** `Renderer.hostElementType? registry name` returns an own property
  of the registry that is a component: a function, or one of React's component
  objects (`memo`, `forwardRef`, `lazy`). Anything else, including inherited
  properties such as `toString`, is `none`. A name the host lacks leaves the
  extension to `renderBlock?` / `renderInline?` and then to the visible
  fallback. Existing callers of `hostComponent?` and `HostComponents.create`
  can keep their original signatures.
- **Props.** The component receives native values, including callbacks.
  Cast reserves `key`, `ref`, `children`, `__proto__` and `attributes`.
  Spread the supplied `attributes` onto the component's root to preserve
  navigation, focus and change markers. These attributes retain their
  identity while their contents stay the same. Inline mounts receive empty
  attributes and must render phrasing content.
- **Children.** With `children := true`, the extension's rendered children
  reach the component as `children`, for a component that wraps Verso content.
- **Errors.** A component that throws while rendering or in a lifecycle method
  shows the fallback in its place: by default an `[role="alert"]`
  (`[data-verso-kind="host-error"]` in Cast's stylesheet), a `span` inline,
  with the block's attributes and a Retry button. `createBoundary(React,
  { fallback })` replaces it; `fallback` receives `{ error, name, inline,
  retry, attributes }` and must stay phrasing content when `inline`.
  `onError(error, { name, resetKey, componentStack })` reports it; an
  exception in `onError` is logged, not raised. Errors in event handlers and
  in asynchronous work bypass the boundary. Unregister event handlers and
  cancel pending work before disposing the VIR runtime. Invoking a Lean
  callback after disposal throws even if the host still holds a reference.
- **Resets.** Changing the identity, name, target kind or explicit
  `resetKey` clears a failure and replaces the signal. Fresh props at a
  fixed key still reach a healthy component. A reset alone preserves its
  React state. A failed component waits for a reset or Retry.
- **Signal.** `useBoundarySignal()` returns an `AbortSignal` that aborts,
  synchronously at commit, when the boundary unmounts, when its component
  fails, and when it resets. A reset gives a new signal: list it in the effect
  that starts the work, which then re-runs. Under StrictMode an effect may
  first see an aborted signal, replaced at once: check `signal.aborted` before
  starting. `null` outside a boundary.
- **Server rendering.** On the server the boundary renders the mount's
  `staticFallback?`, built only then, with the block's attributes, or nothing,
  so client-only components never run there. While hydrating, a mount repeats
  the server's render, and the component renders right after; any other
  render, including a mount added to a root that has hydrated, renders the
  component directly.
  - **React** tells each mount whether it is hydrating, also for content
    under `Suspense` that hydrates after the rest of the root.
  - **`preact/compat`** cannot, so a Preact host that hydrates wraps each
    root's element in the factory's `HydrationRoot`:

    ```js
    const { Boundary, HydrationRoot } = createBoundary(React);
    hydrate(<HydrationRoot><Document /></HydrationRoot>, container);
    ```

    Each `HydrationRoot` ends hydration at its own first commit, so islands
    hydrated one after another, from one factory, do not interfere. It is
    harmless under React.
- **Suspension.** A pending lazy component leaves just its mount empty until
  it resolves. A rejected loader reaches that mount's error boundary.
- **Render time.** `HostComponents.mount` mounts by hand, for instance from a
  `renderBlock?` callback or a hover hook.

Loading a component's code (dynamic `import`, asset URLs, CSP) and the services
a component needs stay with the host: register the loaded component, and close
over services when creating it, or provide them through the host's own React
context around the rendered document. Per-page values, such as a Verso Run
page and whether it matches the editor, belong in that context.

An edit invalidates the displayed selection before React renders the new
page. A placement with the same reset key keeps its boundary, and a change
to its description can restart the effect on the same page. Stop work on
the first of these three events. Here `page` is `state.lastGood`, and the
host supplies `startTask`, which stops work when its signal aborts.

```js
const RunPageContext = React.createContext(null);
root.render(<RunPageContext.Provider value={{ page, matchesSelection }}>{document}</RunPageContext.Provider>);
function RunPlacement({ description, attributes }) {
  const { page, matchesSelection } = React.useContext(RunPageContext);
  const parent = useBoundarySignal();
  React.useEffect(() => {
    if (!matchesSelection || !page || !parent) return;
    const task = new AbortController();
    const signal = AbortSignal.any([parent, page.selection.signal, task.signal]);
    if (signal.aborted) return;
    startTask(page, description, signal);
    return () => task.abort();
  }, [page, matchesSelection, description, parent]);
  return <section {...attributes} />;
}
```

Check the combined signal again immediately before publishing an asynchronous
result. For a live user action, check both `matchesSelection` and the displayed
page's selection signal. An event handler can still see the previous render's
flag after the editor has aborted the selection.

## Identities and retained state

Basic rendering uses positional React keys and needs no JSON, equality or hash
instances. Body edits at the same position preserve state, but insertion or
reordering can reuse positional state or remount subtrees. Use
`Renderers.blockIdentity?` for semantic identities of stateful authored blocks.
Labels are opaque strings, including separators and Unicode; sibling duplicates
are disambiguated. React keys are sibling-local and distinct from navigation
addresses.

Content identities are opt-in. For matching retained document contents, keep
`Fingerprint.State genre` in React state and advance it using
`Renderer.prepareIdentities previous document renderers`. This requires equality
and hashing for the genre's extensions. Pass
`{ fingerprint? := some (fun value => some (identities.key value)) }` in render
options, with the state prepared for that document and the same `blockIdentity?`
policy. Reprepare when either changes, not for cursor/control-only updates.
Preparation is pure and resolves hash collisions with exact equality.

For stateless serialized-content keys, use:

```lean
{ fingerprint? := some (fun value => some (VersoCast.Fingerprint.canonicalKey value)) }
```

This serializes content and remounts a container when that content changes, so
it is usually unsuitable for interactive previews. `Renderers.fingerprint`
supplies a shared stateless policy for rendering and change comparison;
`Options.fingerprint?` overrides it for a render, including with prepared state.

List and description-list item keys are positional. An identified block inside
an item cannot override the ancestor's identity; stable state through item
reordering needs a client-owned keyed list component. Changing an ancestor's
content key remounts its subtree. Ordered lists retain their signed `start`,
including zero and negative values.

## Focus and change highlighting

`Options.focus` marks a source-navigation address. It does not move keyboard
focus or scroll. The shared stylesheet outlines focused nodes
(`.vir-verso-block-focused`) and draws a gutter bar beside changed blocks
(`.vir-verso-block-changed`); override either class to restyle them. Blocks, headings and list items select their matching nodes;
fragments mark visible child roots. A description-item address marks both term
and value, while `-term` and `-description` addresses select them separately.
Hidden, empty or missing addresses do not select a substitute.

`changedBlockIds*` compares raw heading/block contents using the stateless
`Renderers.fingerprint` policy, not a state prepared only for the current
document. It excludes part metadata and presentation/visibility changes, visits
stored children even when hidden, and returns only current-document paths.
Lists and blockquotes are coarse units; concatenations have no entry of their
own. Extension blocks and their stored children both contribute entries.
Neither comparison nor retained content hashing guarantees linear cost over
the whole document.

`changedBlockIdsAndCount` returns a comparison-snapshot count, not a visible DOM
count. The root's `data-verso-changed-block-count` counts distinct supplied changed
paths.
`renderBlockIds` returns initial comparison paths without equality/hash/JSON
instances. For finer highlighting, supply paths directly in `Options.changedIds`.
Focus and change markers are independent.

`VersoCast.SourceMap` gives each top-level block and heading's `Lean.Lsp.Range`
by render path, so a client finds the focus at a cursor locally (`find?`).
`VersoCast.SourceMap.Concrete.ofEnvironment` builds one on the server from the
source syntax Verso retains for a module's finished document; any genre can use it.
The Manual preview uses its source map for focus and compares consecutive
versions for change highlighting. An edit above a code sample can shift token
offsets and regenerate the command IDs in Markdown examples. The comparison
ignores syntax token offsets. Within each `leanFromMarkdown` payload it also
accepts a consistent one-to-one renaming of the command part of
`_cmd.<command>._uniq.<index>` in variable tokens. The local index, spelling
and type still have to match. The renderer keeps the original IDs for binding
highlights. Custom extensions retain exact data equality, including fields named
`occurrence`. The bridge resolves nested render paths to their closest mapped
source ancestor, even through fragments.

Within a mounted preview, cursor motion on the same path reuses the rendered
tree. Moving to another path rebuilds the target block or heading and its
ancestor sections. The old target returns to its unfocused element. A block
that expands into a fragment still marks its visible children.

React holds one unfocused tree indexed by render path for the current view.
Loading a different snapshot, changing the comparison page, toggling debug,
or changing `matchesSelection` invalidates that index. This lets a host
component disable stale actions even when the displayed page stays visible.
The index belongs to the mounted view and never crosses a runtime replacement.

## Native attributes and ownership

`Options.debug` defaults to `false`. Source addresses, node kinds, focus/change
markers and visible fallbacks remain available; debug adds identity labels,
generated path tooltips, inline fallback names and root inspection summaries. It does not change keys
or run an extra tree traversal. Client-owned tooltips remain under client control.

`VersoCast.Debug.Panel` displays a preview's timing, compactly enough to pin
above the document: a headline, the last completed update as one bar of
consecutive phases, and a collapsed row whose summary is a strip of recent
totals with their median and range; expanding it lists each phase's value and
the scale. A preview supplies a `Debug.Report` whose `Measurement` names what was
measured and the span it covers, lists named `Phase` durations, may carry the
span's total measured on its own, and explains the span in `about`, shown on
hover; a measurement without phases is shown as unavailable rather than zero.
The report's `details` values sit beside the total (their keys on hover), its
`notes` are warnings that stay visible, and `history` holds recent totals for
the strip. The automatic scale fits the bar to the smallest 1–2–5 range that
holds it, in ten ticks; a fixed scale (1–1000 ms per tick) keeps widths
comparable across updates, and long bars scroll. The panel measures nothing itself.

Root/math attributes are immutable arrays of `Renderer.Attribute` pairs.
`Attribute.of nativeKey nativeValue` widens only the value's phantom type, without
conversion or a host call. Cache keys/values with the factory's styles/components.
Rendering applies defaults, caller attributes and then reserved fields to fresh
props. Caller style/class/id override defaults; debug summaries and math
key/mode/source fields are reserved. Values are borrowed, not deep-copied or
mutated. Cast imposes no fixed document DOM ID.

Applying p supplied attributes takes O(p) native writes. Extension dispatch
adds O(1) work per visited extension, excluding the callback, its children and
opt-in identity policy. These describe the algorithm, not measured latency.

## Execution backends

Rendering, including Node SSR, executes through VIR. At the pinned revision,
the renderer's JavaScript host externs cannot run as native Lean C functions.
The pure `VersoCast.Fingerprint` helpers support native execution.
