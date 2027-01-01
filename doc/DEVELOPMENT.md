# Development

For library usage and supported rendering behavior, see the
[rendering guide](RENDERING.md).

## Setup and tests

Run from the repository root with Node 24 and the checked-in Lean toolchain.
Build the Lean targets before `npm ci`, since the local VIR npm dependency
lives in Lake's pinned checkout. Build widget examples after installing npm
dependencies.

```sh
lake build VersoCast VersoCastTests cast-assets cast-standard-html cast-blog-html
lake test
npm ci
npm run setup:host-runtimes
npx playwright install chromium
lake build VersoCastExamples
npm test
npm run test:js-package
npm run test:reference-setup
```

On Linux, `npx playwright install --with-deps chromium` also installs the system
libraries needed by the browser tests. `setup:host-runtimes` installs
`preact/compat` in `tests/host-runtimes` for static site tests. Host-facing
components run on both React 19 and Preact.

### Strings at the JavaScript boundary

Use `← text.toJs` for Lean strings and `← js#"literal"` for literals with
`open scoped Lean.Vir.Js`. Both perform a conversion. Bind the result once
when several properties need it. Keep shared keys in the renderer factory.
Inside `js%{ "color" := js#"red" }`, VIR binds the literal for you.
For a value already in JavaScript, such as React's ID, use
`js#!"verso-hover-{reactId}"` to avoid a round trip through Lean text.

### Testing an unreleased VIR revision

The Wasm resource pack used by `cast-assets` and the full SDK used by
`test:json-safe` are separate artifacts. A release for the same Lean toolchain
is not a substitute for one built from the pinned VIR revision.

Download `lean-vir-runtime` from the VIR CI run for the exact revision and set
`VIR_RUNTIME_PACK` to the absolute path of its `.virres` file before running
the builds and browser tests. For the SDK, set `VIR_SDK_COMMIT` to that revision
to fetch its `lean-vir-sdk` CI artifact (requires authenticated GitHub access).
Alternatively, download the SDK archive from the same run and set
`VIR_SDK_ARCHIVE` to its absolute path. The test checks the SDK against the
VIR commit in the Lake manifest.
Unset these overrides when returning to a published VIR revision.

### Consumers and optional Slides

Run the local-path consumer after the root build:

```sh
(cd tests/downstream && lake build Consumer Consumer.GenreAdapters && lake exe consumer)
```

For fresh Git consumers of committed `HEAD`, rather than working-tree edits:

```sh
npm run test:git-consumer
```

This gate can run before root `npm ci`. It checks core, Manual/Page/Post factories,
Slides-subdirectory consumption and the optional Preview API in temporary Git
checkouts. Core and Slides need only Node, Git and Lean. The Preview consumer
explicitly runs its own locked `npm ci`: VIR's optional Infoview bundle needs
esbuild. It cannot accidentally use tooling from the source checkout.
The Preview test changes a privately imported renderer implementation in the
temporary checkout. It checks that an incremental build changes the retained
widget fingerprint, reverting restores it and a no-op rebuild preserves it.
Dependency pins are checked and temporary directories removed on success or failure.
The JS package test separately extracts an npm tarball and imports its KaTeX
helper from an external consumer, reusing installed test dependencies.
Neither test publishes a package.

Build the optional Slides package and its consumer sequentially:

```sh
(cd packages/slides && lake build)
(cd tests/slides && lake build CastSlides CastSlides.PublicApi)
npm run test:slides
npm run test:comparison-demo
```

Use the shown working directories: Slides image directives resolve local paths
relative to the compiler process's working directory, not Lake's `-d` argument.

The root, local consumers and reference-manual copy share dependency build
directories: do not build them concurrently. [CI](../.github/workflows/ci.yml)
runs the suites sequentially on Ubuntu with build caches disabled.

### Choosing a test

Each named test below runs with `npm run <name>`.

| Command | Coverage |
| --- | --- |
| `lake test` | Identities, hash collisions, retirement and change comparison |
| Consumer build/executable | Public core and Manual/Page/Post factory APIs (compile-only); native identity helpers |
| `test:git-consumer`, `test:js-package` | Lean Git packages and packaged JS helper |
| `test:renderer`, `test:offline` | Rendered nodes, extension contracts and live/SSR fidelity |
| `test:comparison-demo` | Core/Blog/Slides comparison servers with no Playwright browser installation |
| `test:identity`, `test:navigation` | Retained state, focus addresses and change markers |
| `test:widget`, `test:showcase` | Component state, callbacks, retained DOM and disposal |
| `test:math`, `test:manual`, `test:blog`, `test:slides` | Math and genre adapters |
| `test:snippet` | Embedding, token markup, exports, keyboard and pointer hovers, accessible descriptions and release after unmount on React 19 and `preact/compat` |
| `test:host` | Host components and their boundary on React 19 and `preact/compat` (from `tests/host-runtimes`): SSR fallbacks, hydration, crash containment, retry, resets and signals |
| `test:debug` | Debug timing panel: last update, trend, auto range, fixed scales, markup and Chromium widths |
| `test:reference-setup` | Reference-manual patching, edit-protection preflight, idempotent recovery, benchmark statistics and Lean server failure handling |
| `test:preview-server` | Embedded Infoview Wasm, Lean LSP/RPC references, version guards, same-version worker restart and error admission |
| `test:preview-client` | Compiled Lean preview in React 19 StrictMode and production, default and custom panels, URI changes, stale replies, RPC failures, batched editor progress, Suspense, runtime replacement and disposal |
| `test:reference-manual` | Six real Manual pages and a hover tour, generated-codec rendering parity, consumer extensions and widget lifecycle |
| `test:json-safe` | Generated native writer, matched public SDK, typed Manual observations on both Wasm profiles |

Browser tests use real React and Chromium. They check components, not VS Code
itself, and are correctness tests rather than performance benchmarks.

### Preview reply benchmark

Run `npm run bench:preview -- --runs 7` to compare a document embedded as a
Verso JSON string with a structured VIR reply in production React and Chromium.
Each iteration changes the page title, parses the outer envelope, decodes a full
Manual page in Wasm, builds the same Lean view and flushes React to the DOM.
Two warmup pairs precede measurement. Order alternates. The raw samples in
`_out/bench/preview/samples.json` separate outer parsing, decoding and rendering.
The total covers reply parsing through commit. Server work, editor transport,
source maps, interactive preview controls and paint are outside the measurement.
Both browser benchmarks average the two middle values for even sample counts.
An uncaught browser error fails the run before it writes a new report.

### Incremental preview costs

`lake test` checks the Lean cost of comparing two versions with a single prose
edit and regenerated command IDs in inline and block examples. Only the prose
should be marked as changed. The test quadruples sibling count, tokens per
code sample and wrapper depth separately. Each comparison must stay within
7× the smaller case's heartbeats. This allows for resizing and catches large
increases in allocation. The depth case wraps one fixed-size example. A chain
that adds more payload at every level can still take quadratic work because
parents compare their children.

Heartbeats count allocations and can miss a quadratic scan that allocates
nothing. A second check times the same comparison with 512 and 4,096 sibling
blocks, then with 512 and 4,096 tokens in one block. It takes the fastest of
three trials per size in one Lean process, excluding page construction. The
limit is 24× for 8× input, leaving room for machine load while catching a
linear search per block or token. This guards against large regressions in
these two cases. It does not measure editor latency.

Run `npm run bench:incremental` to measure eight pairs per page in Chromium
with change highlighting off, the editor default. Run
`npm run bench:incremental -- --highlight-changes` to include comparison with
the previous snapshot. Pass `--runs N` after the npm separator to change the
sample count. Even counts balance which renderer goes first.

Choose the edit and map together.

| Command | Edit | Cursor move | Source map |
|---|---|---|---|
| `npm run bench:incremental` | Page title | First section | Two synthetic entries |
| `npm run bench:incremental -- --body-edit` | First root paragraph | Last mapped heading | Full checked page from Lean RPC |

Both accept `--highlight-changes`. The body run opens each pinned file in
Lean, requests its checked document and map together, and shuts down Lean
before timing. It appends a different text marker to the paragraph in each
decoded input. Paths and the two sampled start positions stay fixed. These
are synthetic edits to real documents. The benchmark does not measure
re-elaboration or simulate shifts in later source ranges.

Two mounted React roots share each decoded snapshot. The preview caches
nodes for cursor tracking and finds changes when highlighting is on. The
full renderer receives the expected changed path and rebuilds on every
update. Both roots render the edit and then move the cursor. From the
second version onward, the edit phase also returns the focus marker from
the previous heading to the edited title or paragraph. After **each phase**
we check the text, focus and change markers, then compare the DOM
subtrees outside the timed commits. This checks structure, attributes and
text. Event handlers, browser focus and paint require separate checks.

In CI, `npm run test:reference-manual` checks both edit types on the Introduction
with highlighting off and on. It uses short fixture maps and collects no timings.

Compare the preview and full renderer **for the same version**. In
`_out/bench/incremental/samples.json`, `editOnly` reports savings on the edit,
and `paired` reports savings across the edit and one cursor move. Both report
the median of full minus preview milliseconds and the count of strictly
positive differences. Positive savings favor reuse. Subtracting separate
medians can give a different answer. Raw samples remain in `results`.
Directory names append `-body` and then `-highlighted` when selected. The
body runs record per-page range counts in `mapSizes`.

Timing covers rendering through React commit and excludes decoding, editor
transport and paint. Root order alternates by version. The mount and two
warmup versions are discarded. These local timings have no CI threshold.

### Renderer benchmark

`npm run bench:render` times the reference-manual widget's compiled code on the
sample pages, in separately timed calls: decoding the page JSON in Lean;
two alternatives through VIR's object codec: `rpcjson` (an already-parsed
reply as VIR's former recursive `RpcJson` shape, then `FromJson`) and `typed`
(JavaScript parsing of the generated writer's output, converted by the generated
codec through `callWith`); building the React
element tree in Lean from the held page; and React server rendering. A
scaling series repeats the largest page 1, 2, 4 and 8 times; a flat cost per kB
means linear growth. It prepares the reference manual as the validation below
does. Options: `--runs`, `--warmup`, `--output` (default
`_out/bench/render.json`, with raw samples and the Cast, manual and runtime
identities) and `--profile file.cpuprofile` for a sampled V8 profile, which opens
in Chrome DevTools. Results are workstation evidence: compare runs from one
machine and identity, not across machines.

## Demos

After setup, these commands print a local URL. Stop the server with Ctrl-C:

```sh
npm run demo
npm run compare:serve
npm run compare:blog:serve
npm run compare:slides:serve
npm run test:math -- --serve
```

The plain demo and comparison servers need no Playwright browser installation.
The math command still runs its browser checks before serving, so it needs
Chromium. Prepare the Slides consumer above before viewing its comparison.

The comparisons show one document through live Cast, React SSR and Verso's
standard HTML renderer. Live/SSR structures must agree; comparisons with Verso
check fixture content, not identical themes or whole generated sites.
`npm run compare` generates the core comparison without serving or validating it.
Run `npm run test:offline`, `test:blog` or `test:slides` for browser validation;
those tests use the same generated views as the servers.
The math demo has editable source and display mode; its SSR pane shows the
initial formula. Outputs and screenshots are under `_out/`.

For VS Code, open the showcase:

```sh
code examples/VersoCastShowcase.lean
```

Place the cursor inside `showcase_ready`. The smaller
[Manual demo](../examples/VersoCastDemo.lean) uses `castDemo_and_comm` as its
cursor anchor. These widgets display math source; the browser math demo typesets
it. Both import `Vir.Infoview` and use the widget generated by `vir_proof_widget`.
The Lean server returns the embedded Wasm through `Lean.Vir.Infoview.readRuntime`.
Restart the Lean server after changing VIR revisions.

## Generated document codec acceptance

The generated codec test uses `@lean_vir:virSdk` to fetch
`lean-vir-sdk-<commit>.tar.gz` from the Lean toolchain release. The commit
comes from `lake-manifest.json`. The unqualified SDK on `v4.37.1` targets
the earlier VIR 24 runtime. For an unreleased pin, use the
[SDK overrides](#testing-an-unreleased-vir-revision).

```sh
npm run test:json-safe
```

The test verifies all SDK payload hashes and runs a compiled native writer →
JSON-RPC String envelope → JavaScript parse → public `callWith` on both Wasm
profiles. Independent Lean observations cover every Manual metadata field,
exact typed integers, ordinary JSON-number rounding inside extension data,
recursive parts and checked NameMap construction. Rejection,
recovery and disposal are checked as well. This does not exercise an editor
connection, rendering, retained React state or performance.

Native JSX uses the explicit `jsx%{…}` delimiter. The reference-manual browser
gate also materializes the same verified document with a generated Lean-side
`Js.decode?` decoder. The live preview uses the same generated conversion
after checking the reply header. The editor keeps its native RPC reference.

The preview imports `VersoCast.Manual.Codec` for its structured document and
source map writers. The module also supplies
`VersoCast.Manual.Codec.encodeDocument : Part Manual → String` and registers the
checked `NameMap String` construction rule across the importing compiler
environment, not per call. Don't combine it with a different adapter for the
same type: VIR rejects conflicting rules. The adapter uses public insertion/iteration
operations, preserves Name components, rejects invalid keys and keeps the last
value for duplicate keys. Import it in the writer and typed-entry modules;
select `argumentRepresentation: "json-safe-v1"` in the receiving public
`callWith`. Its format is tied to the matched VIR compiler/runtime, not Verso's
`ToJson` schema or a stable document interchange format. It is not imported by
the core renderer or the ordinary Manual adapter.

## Lean reference manual validation

The setup helper creates a pinned copy under `.local/reference-manual`, adds
the test widget to document pages and shares Cast's checked dependency revisions.
The [helper](../tools/setup-reference-manual.mjs) pins the Manual’s Lean 4.37.0
sources and patches the fresh copy to Lean 4.37.1. The Manual’s v4.37.1 tag
already uses Lean 4.38.0-rc1 and a different Verso revision.
It preserves page edits and preflights configuration and helper edits before
applying a managed refresh. First setup needs network access.

After an upgrade changes the Manual revision or dependency pins, move the old
`.local/reference-manual` directory to a new name to preserve your edits, then
rerun setup from the Cast root. The helper won't replace the old copy for you.

Use the Lean VS Code extension 0.0.246 or newer for the React 19 editor preview.

```sh
node tools/setup-reference-manual.mjs --build
code --new-window .local/reference-manual --goto .local/reference-manual/Manual/Intro.lean:35
```

Select a position in a page under `Manual/`. The widget displays that module's
checked document and refreshes on edits. Setup builds seven sample pages; other
pages may build imports when opened.

Setup also installs Cast's own example page, `Manual/CastHoverTour.lean`, from
[the fixtures](../tests/reference-manual/CastHoverTour.lean). Open it to try
token hovers on definitions, structures, proofs, literals and a wide line. Like
the helpers, the page is managed: setup keeps your edits and refuses to
overwrite it. To prepare every page, run `lake build Manual`
inside the copy. Legacy pages may emit missing-`module` warnings.

Refreshes retain the last successful preview. Loading and error feedback keeps
one line of its own below the controls, without moving the document; hover
truncated feedback to read the full message.

Double-click a block or heading in the preview to select its source in the
editor, as in VS Code's Markdown preview; nested content selects its enclosing
top-level block, and links keep their own clicks. Follow cursor (on by default)
outlines the block or heading at the cursor and scrolls it clear of the header. The page's source map answers locally, so moving
the cursor sends no request; while an edit is in flight the outline stays where
it was. Debug offers Highlight changes, which marks the blocks the last update
changed, compared with the previous version of the same file; the comparison
visits the whole document once per update.

For the automated replay:

```sh
npm run test:reference-manual
npm run test:preview-server
```

This prepares the copy, builds the widget, six pages and a hover tour, and checks live/SSR
agreement, controls, retained disclosures, refresh, stale replies, malformed
input recovery and disposal. It uses the retained package emitted by the widget
RPC, with a controlled transport rather than a real editor/LSP connection.
React `act` drains test updates; stale-reply checks require a held request to be
aborted on a page switch and delivered before checking the current page.
Edits in this replay change serialized input, not the saved Manual source.

The replay times cursor moves within and between blocks of the loaded Intro
page. Samples include React development-mode updates and effects. The test
checks that only a change in focus rebuilds the article, with no timing threshold.

The public headless hook is exercised with host-owned abort signals and replacement
sessions. It preserves the exact native RPC reference and captured session;
tests observe committed React state, not a precommit publication callback.
The server test opens `VersoCastDemo.lean` in a real Lean LSP process and
checks the content ID and Wasm checksum returned by `readRuntime` against
`cast-assets`. It then exercises unsaved edits in the preview fixture,
including reference round-trips, a stable header RPC anchor, version guards,
error-page preview versus execution admission, and a real same-version close/open
worker replacement retiring the old session. The demo's native editor wrapper
maps edits, progress and server lifecycle events to selection invalidation.
Actual VS Code lifecycle and runnable-control shutdown remain consumer acceptance
gates; do not infer them from a controlled browser transport.

The same pages also pass through the generated native writer, a controlled
JSON-RPC String envelope, JavaScript parsing and public typed `callWith`.
Their React SSR output must equal that from the existing decoder; Chromium
checks live output and retained disclosure DOM after typed reconstruction.
The direct-call check and the retained widget use the same structured
document fixture. Export verifies that the RPC writer and the typed text
writer agree. The retained widget decodes the parsed values directly in Lean.

The consumer adapter renders examples, proof states, grammar, attributes,
syntax-kind labels and TODO notes. It is a raw-document preview: references,
citations and generated license/index data can remain visible fallbacks.
Math is source-only and hover information is not interactive. Browser tests
stage the sample images; VS Code asset-URL mapping is not implemented.
Debug enables inspection metadata and the timing panel, pinned with the controls
so the document stays usable beneath it. It shows the last completed update as
one bar, from the edit notification to React's commit of the new page: Lean
(until Lean reports the file processed and the page is requested), the
endpoint's own waits (Snapshot, Check), evaluation and encoding, transfer,
decoding and render. The total is measured on its own and the phases partition
it; an inconsistent sample shows the server phases only, with a warning.
Keystroke-to-notification and paint are not measured; hover the headline for
what the span covers. The collapsed row below the bar shows the last 30 totals;
expand it for each phase's value and the scale. The endpoint's waits are not elaboration time: this
host requests after Lean finishes, so they stay near zero. The auto scale fits
the bar to a 1–2–5 range; fixed scales keep successive edits comparable. Use
`npm run bench:render` for renderer costs in isolation.

`npm run test:vscode` is the opt-in real-editor check: it prepares the copy,
opens an isolated VS Code profile with the installed Lean extension on an Xvfb
display (`--display current` to watch it), types edits into a sample page
without saving, and checks that the preview follows each edit and burst, that the
edited block is the one outlined at the cursor and the only one highlighted, that
double-clicking a heading selects its source, and
that the timing phases partition a total bounded by the observed delay. It needs VS
Code, the Lean extension and Xvfb, and writes `_out/vscode-e2e/report.json`.
The test selects the newest Lean extension under `~/.vscode/extensions`.
To test a separate installation, pass `npm run test:vscode -- --extensions-dir DIR`
where `DIR` contains the unpacked `leanprover.lean4-<version>` folder.

Fixtures and the Lake patch live in [tests/reference-manual](../tests/reference-manual).
The [widget imports](RENDERING.md#infoview-widget) track renderer changes,
including private helpers. Screenshots and
the extension/fallback inventory are written to `_out/reference-manual/`.

## Source layout

The public entry point is `VersoCast.lean`. The main implementation is arranged by
responsibility:

- `VersoCast/Renderer.lean` traverses documents; `Renderer/` contains its
  extension contracts, styles, change comparison, internal identity allocation
  and table helper.
- `Fingerprint.lean` supplies opt-in retained identities; `RenderPath.lean`
  defines navigation addresses; `JsStrings.lean` caches native property strings.
- `Manual.lean`, `Blog.lean` and `Highlighting.lean` implement genre adapters and
  shared token rendering. The optional Slides adapter lives in `packages/slides/`.
- `Manual/Preview.lean` and `Manual/Preview/Server.lean` are the opt-in checked-page
  Lean bridge and server API. The core renderer and ordinary Manual adapter do
  not import them. `Manual/Codec.lean` is independent of preview acquisition.
- `Manual/Preview/Client.lean` prepares guarded RPCs and decodes snapshots.
- `Manual/Preview/Panel.lean` owns the default controls, notices and cursor
  tracking. `js/preview-panel.mjs` connects the panel to the editor and DOM.
  `Policy.lean` checks versions and retries, `State.lean` owns page state,
  and `Timing.lean` builds typed reports.
  `js/preview-document.mjs` tracks the open file across runtime changes.
  `js/preview.mjs` connects the [Lean page](RENDERING.md#optional-checked-page-preview)
  to React commits and the browser clock.
- `js/infoview.mjs` connects the editor and the registered VIR shell.
  `js/preview-panel.mjs` provides the default controls and page content.
  The [reference widget](../tests/reference-manual/widget.mjs) uses the same
  public entry point as downstream widgets.
- `js/katex.mjs` is the optional native math component.
  `js/boundary.mjs` is the error boundary that host components mount in.
- `examples/` contains small clients; `tools/` stages and serves demos.
  `tools/comparison.mjs` prepares the shared comparison views; tests add
  assertions and browser interaction separately.

Keep genre-specific editor behavior in consumers. New renderer behavior should
have Lean or runtime tests as appropriate; stateful changes need retained React
DOM checks. Internal sibling identity types are deliberately not root-exported,
and the public consumer tests that boundary.

## Runtime assets

`lake exe cast-assets` obtains the runtime bundled by pinned VIR, checks its Lean
compiler identity and writes `.vir/runtime.wasm` and metadata for Node and
browser tests. The editor examples and the reference manual preview use the
embedded runtime directly. SSR tests verify the Wasm checksum.

The static browser demos query VIR's `:virResourcePack` facet and publish one
content-addressed program pack with the matching runtime inventory.
VIR's `createProgram` loader verifies these resources using normal HTTP caching.
The demo server keeps the `vir-site.json` selector uncached. Do not mix source and runtime revisions.

Dependencies, runtime assets and generated output are ignored by Git. Exact
dependency revisions belong in Lake/npm lockfiles, and validation reports belong
under `_out/`, not in checked-in status documents.
