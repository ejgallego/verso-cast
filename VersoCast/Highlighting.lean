/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license.
Author: Emilio J. Gallego Arias -/
module
public import Vir.React
public import Vir.ProofWidgets.Jsx
public import SubVerso.Highlighting
public import SubVerso.Highlighting.Export
public import VersoCast.Renderer.Style.Sheet
import VersoCast.Highlighting.Keyboard

/-! Highlighted Lean as React nodes, with Verso's own markup: each token is a
`<span class="{Token.Kind.cssClass} token" data-verso-token="true">`, with
`data-binding` naming the variable, constant or keyword occurrence it refers
to, and the caller wraps the tree in `code.hl.lean`. Colours come from
`Style.sheet`, so React, static pages and Verso themes style the same classes. -/

public section
namespace VersoCast.Highlighting
open Lean.Vir Lean.Vir.React SubVerso.Highlighting
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- The extra fields used only by interactive code. -/
private structure TokenActions where
  index : Js.Object.Key
  action : Js.Object.Key
  actionable : Token → Bool
  renderContent? : Token → ReactM (Option Node)

/-- A live highlighter shares native names across renders. Standalone
rendering shares them across one tree. Each token still gets fresh props. -/
private structure TokenRenderer where
  span : ElementType
  key : Js.Object.Key
  className : Js.Object.Key
  /-- Small sibling positions recur in every nested sequence. -/
  positions : Option (Js.Number.IndexTable 16)
  classes : RuntimeRef (Std.HashMap String Js.String)
  token : Js.Object.Key
  binding : Js.Object.Key
  yes : Js.String
  actions? : Option TokenActions

private def TokenRenderer.create (actions? : Option TokenActions := none) : ReactM TokenRenderer := do
  return {
    span := ← ElementType.tag (← js#"span")
    classes := ← RuntimeRef.new {}
    -- Amortize these handles only across live renders. A standalone tree
    -- converts just the positions it uses.
    positions := ← if actions?.isSome then
      some <$> Js.Number.IndexTable.create 16
    else pure none
    key := ← Js.Object.Key.fromString "key"
    className := ← Js.Object.Key.fromString "className"
    token := ← Js.Object.Key.fromString "data-verso-token"
    binding := ← Js.Object.Key.fromString "data-binding", yes := ← js#"true", actions? }

/-- Cache by the actual SubVerso class. A single token kind can have multiple
classes, for example plain and interpolated strings. -/
private def TokenRenderer.tokenClass (r : TokenRenderer) (kind : Token.Kind) : ReactM Js.String := do
  let css := kind.cssClass
  if let some value := (← r.classes.get)[css]? then return value
  let value ← (css ++ " token").toJs
  r.classes.modify (·.insert css value)
  return value

/-- The caller names the root. Descendant keys are sibling positions, which
can differ from token occurrence indices when there are spaces or nested sequences. -/
private inductive RenderKey where
  | root (name : String)
  | child (index : Nat)

/-- Preserve exact decimal spelling if the index exceeds JS's safe integer range. -/
private def TokenRenderer.indexValue (r : TokenRenderer) (index : Nat) : RuntimeM Js.Any := do
  if let some value := r.positions.bind (·.get? index) then return Js.erase value
  if let some number ← JsValue.ofNatNumber? index then return Js.erase number
  return Js.erase (← (toString index).toJs)

private def TokenRenderer.keyValue (r : TokenRenderer) : RenderKey → RuntimeM Js.Any
  | .root name => do return Js.erase (← name.toJs)
  | .child index => r.indexValue index

private def TokenRenderer.props (r : TokenRenderer) (key : Js.Any) : ReactM Props := do
  let props ← Js.Object.empty
  r.key.set props key
  return props

/-- A live token joins the occurrence table, even when it shares its
export key with another occurrence. -/
private def renderLeaf (r : TokenRenderer) (key : RenderKey) (token : Token) :
    StateT (Array Token) ReactM Node := do
  let nativeKey ← r.keyValue key
  let props ← r.props nativeKey
  r.className.set props (← r.tokenClass token.kind)
  r.token.set props r.yes
  let binding := token.kind.binding
  unless binding.isEmpty do r.binding.set props (← binding.toJs)
  let custom? ← match r.actions? with
    | none => pure none
    | some actions => do
      let index := (← get).size
      modify (·.push token)
      let occurrence ← match key with
        | .child position => if position == index then pure nativeKey else r.indexValue index
        | .root _ => r.indexValue index
      actions.index.set props occurrence
      if actions.actionable token then actions.action.set props r.yes
      actions.renderContent? token
  let content ← match custom? with
    | some node => pure node
    | none => Node.text (← token.content.toJs)
  Node.createElement r.span props (← js#[content])

/-- Render the typed highlighting tree, preserving source whitespace and
escaping. -/
private partial def renderAt (r : TokenRenderer) (key : RenderKey) :
    Highlighted → StateT (Array Token) ReactM Node
  | .token token => renderLeaf r key token
  | .text text | .unparsed text => do Node.text (← text.toJs)
  | .seq values => do
    let values ← values.mapIdxM fun index => renderAt r (.child index)
    Node.fragment (← r.props (← r.keyValue key)) (← Js.Array.ofArray values)
  | .span _ content | .tactics _ _ _ content => renderAt r key content
  | .point .. => do Node.text (← js#"")

/-- The caller may provide a sibling-local root key when composing highlighting
leaves into another typed renderer. Descendant token keys stay local. Each call
converts its shared names and classes again. A `Highlighter` from
`Highlighter.create` keeps them across renders. -/
def render (value : Highlighted) (key : String := "root") : ReactM Node := do
  (·.1) <$> (renderAt (← TokenRenderer.create) (.root key) value).run #[]

/-- Draw an export from `root`, collecting marked token occurrences as
`renderAt` does: a token key shared by several occurrences gets one index each. -/
private def renderExportAt (r : TokenRenderer) (tokens : Array Token)
    (code : Array Export.Highlighted) (root : Nat) (key : String) :
    StateT (Array Token) ReactM (Option Node) :=
  -- A path in an acyclic table visits each code node at most once.
  go (code.size + 1) (.root key) root
where
  go : Nat → RenderKey → Nat → StateT (Array Token) ReactM (Option Node)
  | 0, _, _ => pure none
  | fuel + 1, key, index => do
    let some node := code[index]? | return none
    match node with
    | .token tokenKey =>
      let some token := tokens[tokenKey]? | return none
      return some (← renderLeaf r key token)
    | .text text | .unparsed text => return some (← Node.text (← text.toJs))
    | .seq children =>
      let mut nodes := #[]
      for child in children do
        let some node ← go fuel (.child nodes.size) child | return none
        nodes := nodes.push node
      return some (← Node.fragment (← r.props (← r.keyValue key)) (← Js.Array.ofArray nodes))
    | .span _ content | .tactics _ _ _ content => go fuel key content
    | .point .. => return some (← Node.text (← js#""))

/-- Render SubVerso's deduplicated export (`SubVerso.Highlighting.Export`, with
its tables as arrays indexed by key) from the code node `root`, without first
rebuilding the `Highlighted` tree: shared subtrees are drawn where they occur,
and messages and goals are not decoded. `none` if a key is missing or the code
nodes form a cycle. -/
def renderExport (tokens : Array Token) (code : Array Export.Highlighted) (root : Nat)
    (key : String := "root") : ReactM (Option Node) := do
  (·.1) <$> (renderExportAt (← TokenRenderer.create) tokens code root key).run #[]

/-! ## Hovers -/

/-- A docstring as written: its Markdown source, line breaks kept. -/
def plainDocs (markdown : String) : ReactM Node := do
  Node.text (← markdown.toJs)

private def codeText (key text : String) : ReactM Node :=
  jsx%{<code key={← key.toJs}>{ProofWidgets.Html.text text}</code>}

/-- A literal and its type, as Verso shows a string's or character's hover. -/
private def literalType (literalClass literal type : String) : ReactM Node := do
  jsx%{<code key="type"><span className={← literalClass.toJs}>
    {ProofWidgets.Html.text literal}</span>{ProofWidgets.Html.text s!" : {type}"}</code>}

/-- Verso's hover for a token kind: a constant's signature and docstring, a
variable's or literal's type, a keyword's or option's documentation, and
universe notes, in Verso's markup (`code`, then `span.sep` and
`.docstring`). Beyond Verso's HTML, the other syntax atoms (operators,
delimiters, brackets, separators) show their docstrings and holes their types.
`none` for no hover. `docstringNode` supplies the entire keyed
`.docstring` element, allowing portal hovers to contain blocks. -/
def hoverContentWith (docstringNode : String → ReactM Node) :
    Token.Kind → ReactM (Option Node)
  | .const _ signature doc _ _ | .anonCtor _ signature doc _ => withDocs signature doc
  | .option name _ doc => withDocs name.toString doc
  | .keyword _ _ (some doc) | .delim _ _ (some doc) | .operator _ _ (some doc)
  | .bracket _ _ (some doc) | .separator _ _ (some doc) | .sort (some doc) => docstring doc
  | .var _ type _ | .wildcard type _ | .withType type | .num (some type) _ => some <$> codeText "type" type
  | .str (some value) _ => some <$> literalType "literal string" value.quote "String"
  | .char c => some <$> literalType "literal char" s!"{repr c}" "Char"
  | .levelConst i => docstring s!"The universe level {i}"
  | .levelVar x => docstring s!"The universe parameter {x}"
  | .levelOp "max" => docstring "The maximum of two universes."
  | .levelOp "imax" =>
    docstring "The impredicative maximum of two universes:\n\n * `imax u 0 = 0`\n * `imax u (v+1) = max u (v+1)`"
  | _ => pure none
where
  docstring (doc : String) : ReactM (Option Node) := some <$> docstringNode doc
  withDocs (code : String) (doc : Option String) : ReactM (Option Node) := do
    let code ← codeText "signature" code
    let some doc := doc | return some code
    let separator ← jsx%{<span key="sep" className="sep"></span>}
    return some (← Node.fragment (← Js.Object.empty)
      (← js#[code, separator, ← docstringNode doc]))

/-- Verso's token hover. `docs` supplies phrasing content for the docstring
span. By default it shows the original Markdown as text. -/
def hoverContent (docs : String → ReactM Node := plainDocs) :
    Token.Kind → ReactM (Option Node) :=
  hoverContentWith fun doc => jsx%{<span key="docs" className="docstring">{docs doc}</span>}

/-- What a `Highlighter` does with tokens. -/
structure TokenHooks where
  /-- A token's hover, or `none` for no hover. It renders in its own
  component, so it may use React hooks. Use phrasing content for inline
  hovers. A portal can also contain blocks. Default: Verso's own,
  `hoverContent`; use `hoverContent (docs := ...)` to render docstrings'
  Markdown. -/
  hover : Token → ReactM (Option Node) := fun token => hoverContent plainDocs token.kind
  /-- Optional phrasing content for a token, or `none` to render
  `token.content` as plain text. Cast keeps the outer
  `<span class="... token" data-verso-token="true">`, `data-binding`,
  occurrence index and action attributes, and resolves pointer events from
  nested spans back to that token. Return decorative phrasing markup (such as
  muted namespace prefixes and `<wbr>`), not interactive controls. -/
  renderContent? : Token → ReactM (Option Node) := fun _ => pure none
  /-- An action for a click or keyboard activation (Enter/Space) on a token,
  such as opening its declaration, or `none` to leave the token passive.
  Tokens with an action are marked `data-verso-token-action` and show a
  pointer. A double click, which selects the token's text, activates only on
  its first click. Use `activateAt?` when the action needs the activated
  token's DOM element (for example to anchor a child popup). -/
  activate? : Token → Option (RuntimeM Unit) := fun _ => none
  /-- Like `activate?`, passing the activated token's outer DOM element (both
  on pointer click and on keyboard Enter/Space). Takes precedence over
  `activate?` when both return `some` for a token. -/
  activateAt? : Token → Option (Browser.Element → RuntimeM Unit) := fun _ => none

private def TokenHooks.actionFor (hooks : TokenHooks) (token : Token) :
    Option (Browser.Element → RuntimeM Unit) :=
  (hooks.activateAt? token).orElse fun _ =>
    (hooks.activate? token).map fun action _ => action

/-- Highlighted code, with hovers unless made by `Highlighter.plain`. Create
it once in a component factory, like `Renderer.Styles`, so its component keeps
one identity across renders. -/
structure Highlighter where
  private ofParts ::
  private parts : Option (TokenRenderer × FunctionComponent (Props.WithData (Array Token)))

/-- Highlighted code without hovers: `code` and `codeExport` wrap `render` and
`renderExport` in `code.hl.lean`. Being a plain value, it keeps no native names,
so each call converts them as `render` does. -/
def Highlighter.plain : Highlighter := .ofParts none

private structure PopoverProps where
  index : Nat
  token : Token
  keyboard : Bool
  anchor : Keyboard.ElementRef
  popup : Keyboard.ElementRef
  popupPressed : Ref (Js Bool)
  dismiss : RuntimeM Unit

/-- Mark the actual occurrence, even for a repeated export token. The marker
also lets a containing panel defer Escape when the popup lives elsewhere. -/
private def usePortalAnchor (anchor : Keyboard.ElementRef) (enabled : Bool) : ReactM Unit := do
  let setup ← Js.Function.ofLean0 <| Browser.DomM.toRuntime do
    let done ← Js.UndefinedOr.undefined (α := Js.Function0 Unit)
    unless enabled do return done
    let some token := Js.Nullable.toOption (← Ref.get anchor) | return done
    let marker ← js#"data-verso-hover-anchor"
    token.setAttribute marker (← js#"true")
    let cleanup ← Js.Function.ofLean0Void <| Browser.DomM.toRuntime (token.removeAttribute marker)
    return Js.UndefinedOr.ofJs cleanup
  Hooks.useBrowserLayoutEffect setup (Js.UndefinedOr.ofJs (← js#[Js.erase (← JsValue.ofBool enabled)]))

/-- Each token gets a keyed component so a host's `hover` may use hooks.
The default renders a scoped anchor rule and a popup inside the code.
A portal uses the actual token ref for positioning and highlighting. -/
private def createPopover (hooks : TokenHooks) (portalTarget? : Option Browser.Element) :
    RuntimeM (FunctionComponent (Props.WithData PopoverProps)) := do
  -- Events inside the hover are not the code's: no new hover, no click action.
  let stop ← Js.Function.ofLeanVoid fun (event : SyntheticEvent) =>
    Browser.DomM.toRuntime (ReactM.run (SyntheticEvent.stopPropagation event))
  FunctionComponent.ofLean fun props => do
    let ⟨index, token, keyboard, anchor, popup, popupPressed, dismiss⟩ ← LeanRef.fromJSL (← Props.WithData.data props)
    let content? ← hooks.hover token
    -- Only a rendered tooltip may claim Escape from a surrounding host.
    Hooks.useDismiss anchor popup content?.isSome dismiss (consumeEscape := portalTarget?.isSome)
      (pressState := some popupPressed)
    Keyboard.useDescription anchor popup (keyboard && content?.isSome)
    -- The destination is fixed for the lifetime of this component factory.
    if let some target := portalTarget? then
      usePortalAnchor anchor content?.isSome
      Hooks.useFloating anchor popup content?.isSome dismiss (pointerOpened := !keyboard)
      let some content := content? | return ← Node.text (← js#"")
      let mode ← if keyboard then js#"keyboard" else js#"pointer"
      let hover ← jsx%{<div ref={popup} role="tooltip" data-verso-hover-popover="true"
        data-verso-hover-portal={mode} onMouseOver={stop} onClick={stop} onDoubleClick={stop}>
        {content}</div>}
      return ← React.createPortal hover target
    let some content := content? | return ← Node.text (← js#"")
    let rule := s!"@scope to ([data-verso-hover-popover], code.hl) \{ [data-verso-token-index=\"{index}\"] \{ anchor-name: --verso-hover; " ++
      s!"padding-block: 0.25em; border-radius: 2px; background: {Renderer.Style.hoverHighlight}; " ++
      s!"animation: vir-verso-hover-mark 0s {Renderer.Style.hoverDelay} both; } }"
    let style ← jsx%{<style key="anchor">{ProofWidgets.Html.text rule}</style>}
    let hover ← jsx%{<span key="hover" ref={popup} role="tooltip" data-verso-hover-popover="true"
      onMouseOver={stop} onClick={stop} onDoubleClick={stop}>{content}</span>}
    Node.fragment (← Js.Object.empty) (← js#[style, hover])

/-- Handlers only retain this slot. Publish the React setter at commit and
release it on cleanup, including StrictMode and Activity effect replays.
Server renders and uncommitted trees never own a setter. -/
private abbrev Dispatch := RuntimeRef (Option (StateSetter Js.String))

/-- Highlighted code with hovers. Each code element is a component around its
rendered tokens, which tracks the token under the pointer. Moving onto a token
with a hover shows it; moving onto other code, or out of the element, hides it.
The token tree arrives as children, so a hover changes only this element's own
nodes. Anchor positioning, where the browser has it, puts the hover at its
token. Pass `createBoundary(React).Boundary` as `boundary?` to isolate a
custom hover and show the built-in hover if rendering fails. An optional
`portalTarget?` outside the clipping container receives floating hovers.
The host owns the destination and its inherited theme. -/
def Highlighter.create (hooks : TokenHooks := {})
    (boundary? : Option (FunctionComponent Props) := none)
    (portalTarget? : Option Browser.Element := none) : ReactM Highlighter := do
  let indexKey ← js#"data-verso-token-index"
  let renderer ← TokenRenderer.create (some {
    index := Js.Object.Key.ofJs indexKey
    action := ← Js.Object.Key.fromString "data-verso-token-action"
    actionable := fun token => (hooks.actionFor token).isSome
    renderContent? := hooks.renderContent? })
  let tokenSelector ← js#"[data-verso-token-index]"
  let focusVisible ← js#"[tabindex]:focus-visible"
  let tabStop ← js#"[tabindex]"
  let activate ← Keyboard.createActivation
  let empty ← js#""
  let popover ← createPopover hooks portalTarget?
  let protected? ← boundary?.mapM fun boundary => do
    return (boundary, ← createPopover {} portalTarget?)
  let interactive ← FunctionComponent.ofLean fun (props : Props.WithData (Array Token × Keyboard.ElementRef)) => do
    let (tokens, code) ← LeanRef.fromJSL (← Props.WithData.data props)
    let anchor ← Hooks.useRef (← Js.Nullable.null (α := Browser.Element))
    let popup ← Hooks.useRef (← Js.Nullable.null (α := Browser.Element))
    -- Share the popup press with the parent blur handler across keyed popovers.
    let popupPressed ← Hooks.useRef (← JsValue.ofBool false)
    -- Prefix index:hash with k for keyboard focus. After an edit, an index
    -- whose token changed, even with the same text, no longer counts as open.
    js#let (active, setActive) ← Hooks.useState (α := Js.String) empty
    let slot ← Hooks.useRef (← Js.UndefinedOr.undefined (α := JSL Dispatch))
    let dispatch ← match ← Js.UndefinedOr.toOption (← Ref.get slot) with
      | some value => LeanRef.fromJSL value
      | none => do
        let dispatch : Dispatch ← RuntimeRef.new none
        Ref.set slot (Js.UndefinedOr.ofJs (← LeanRef.toJSL dispatch))
        pure dispatch
    let lifetime ← Js.Function.ofLean0 do
      dispatch.set (some setActive)
      -- Activity can restore open state after cleanup released the anchor.
      -- A stale portal must not re-register as the top Escape layer.
      if portalTarget?.isSome && !(← Js.strictEqual active empty) then
        Js.Function.callVoid setActive (SetStateAction.ofValue empty)
      let cleanup ← Js.Function.ofLean0Void do
        dispatch.set none
        Ref.set anchor (← Js.Nullable.null)
      pure (Js.UndefinedOr.ofJs cleanup)
    Hooks.useEffect lifetime (Js.UndefinedOr.ofJs (← Js.Array.empty))
    -- Publish the trigger before focusin reaches VIR's document listener.
    -- Never retain a DOM node before the effect that clears it on unmount.
    let setOpen (value : Js.String) (origin : Option Browser.Element) : RuntimeM Unit := do
      if let some setter ← dispatch.get then
        match origin with
        | some element => Ref.set anchor (Js.Nullable.ofJs element)
        | none => Ref.set anchor (← Js.Nullable.null)
        Js.Function.callVoid setter (SetStateAction.ofValue value)
    let dismiss := setOpen empty none
    let tokenElementAt (event : SyntheticEvent) (pointer := false) :
        Browser.DomM (Option (Nat × Browser.Element)) := do
      let some raw ← (← ReactM.run (SyntheticEvent.target event)).asElement | return none
      -- Only pointer hits can originate on decorative markup. Leave keys
      -- in nested controls alone and reject tokens owned by a nested sample.
      let target ← if pointer then raw.closest tokenSelector else pure (Js.Nullable.ofJs raw)
      let some element := Js.Nullable.toOption target | return none
      let some parent := Js.Nullable.toOption (← element.getParentElement) | return none
      unless ← Js.strictEqual parent (← ReactM.run (SyntheticEvent.currentTarget event)) do return none
      let some index := Js.Nullable.toOption (← element.getAttribute indexKey) | return none
      return (← JsValue.toString index).toNat?.map (·, element)
    let inspect (index : Nat) (token : Token) (element : Browser.Element) : RuntimeM Unit := do
      setOpen (← (s!"k{index}:{hash token}").toJs) (some element)
    let focus ← Js.Function.ofLeanVoid fun (event : SyntheticEvent) => Browser.DomM.toRuntime do
      let some (index, element) ← tokenElementAt event | return
      let some token := tokens[index]? | return
      if ← element.matchesSelector focusVisible then
        inspect index token element
    let keyDown ← Js.Function.ofLeanVoid fun (event : SyntheticEvent) => Browser.DomM.toRuntime do
      let some (index, element) ← tokenElementAt event | return
      let some token := tokens[index]? | return
      unless ← element.matchesSelector tabStop do return
      let action? := (hooks.actionFor token).map fun action => do
        if portalTarget?.isSome then dismiss
        action element
      activate event action? (inspect index token element)
    let activeText ← JsValue.toString active
    -- Input mode changes presentation, never the identity of a mounted
    -- host component or its error boundary.
    let identity := (activeText.dropPrefix "k").toString
    let open? := match identity.splitOn ":" with
      | [indexText, hashText] => indexText.toNat? >>= fun index => tokens[index]? >>= fun token =>
        if toString (hash token) == hashText then some (index, token) else none
      | _ => none
    let inspected := activeText.startsWith "k"
    let keyboard := open?.isSome && inspected
    let blur ← Js.Function.ofLeanVoid fun (event : SyntheticEvent) => do
      -- An edit may have closed the popup. Forget its old identity on blur
      -- so that undo cannot reopen it after focus has moved elsewhere.
      if inspected && (open?.isNone || (← Browser.DomM.toRuntime (Keyboard.lostFocus event popupPressed))) then
        dismiss
    let over ← Js.Function.ofLeanVoid fun (event : SyntheticEvent) => Browser.DomM.toRuntime do
      let hit ← tokenElementAt event (pointer := true)
      if keyboard then
        if hit.isNone || hit.map Prod.fst == open?.map Prod.fst then return
        if ← Keyboard.hasFocus popup then return
      -- VIR owns pointer travel across the gap to a floating surface.
      if portalTarget?.isSome && hit.isNone && (Js.Nullable.toOption (← Ref.get popup)).isSome then return
      let some (index, element) := hit | return ← dismiss
      let some token := tokens[index]? | return ← dismiss
      setOpen (← (s!"{index}:{hash token}").toJs) (some element)
    let leave ← Js.Function.ofLeanVoid fun (_ : SyntheticEvent) => do
      if portalTarget?.isSome && (Js.Nullable.toOption (← Ref.get popup)).isSome then return
      unless keyboard && (← Browser.DomM.toRuntime (Keyboard.hasFocus code)) do dismiss
    let click ← Js.Function.ofLeanVoid fun (event : SyntheticEvent) => Browser.DomM.toRuntime do
      -- The second click of a double click selects text: it is not an action.
      let native ← ReactM.run (SyntheticEvent.nativeEvent event)
      if let some mouse ← Browser.MouseEvent.fromEvent native then
        if (← mouse.toUIEvent.getDetail) > 1 then return
      let some (index, element) ← tokenElementAt event (pointer := true) | return
      let some token := tokens[index]? | return
      -- A host action can open its own UI. Retire the preview first.
      let action? := hooks.actionFor token
      if portalTarget?.isSome && (!keyboard || action?.isSome) then dismiss
      if let some action := action? then action element
    let immediate ← if keyboard then pure (Js.UndefinedOr.ofJs renderer.yes)
      else Js.UndefinedOr.undefined
    let hover : Js.Nullable Node ← match open? with
      | none => Js.Nullable.null
      | some (index, token) =>
        let key ← identity.toJs
        let data ← Props.WithData.make (← LeanRef.toJSL
          ({ index, token, keyboard, anchor, popup, popupPressed, dismiss } : PopoverProps))
        renderer.key.set (Props.WithData.asProps data) key
        let child ← Node.functionComponent popover data (← Js.Array.empty)
        match protected? with
        | none => pure (Js.Nullable.ofJs child)
        | some (boundary, fallback) =>
          -- Only an open hover mounts a boundary. The fallback is a separate
          -- component so its content is built only after a render failure.
          let plain ← Node.functionComponent fallback data (← Js.Array.empty)
          let props ← js%{ "key" := key, "resetKey" := key,
            "name" := js#"Token hover", "inline" := (← JsValue.ofBool true),
            "errorFallback" := plain }
          pure (Js.Nullable.ofJs (← Node.functionComponent boundary props (← js#[child])))
    jsx%{<code className="hl lean" data-verso-hovers="true"
      data-verso-keyboard={immediate}
      ref={code} onFocus={focus} onBlur={blur} onKeyDown={keyDown}
      onMouseOver={over} onMouseLeave={leave} onClick={click}>
      {Props.WithData.children props}{hover}</code>}
  let component ← FunctionComponent.ofLean fun (props : Props.WithData (Array Token)) => do
    let code ← Keyboard.useNavigation
    let tokens ← LeanRef.fromJSL (← Props.WithData.data props)
    let data ← Props.WithData.make (← LeanRef.toJSL (tokens, code))
    Node.functionComponent interactive data (← js#[← Props.WithData.children props])
  return .ofParts (some (renderer, component))

private def Highlighter.wrap (component : FunctionComponent (Props.WithData (Array Token)))
    (key : Option String) (tokens : Array Token) (node : Node) : ReactM Node := do
  let props ← Props.WithData.make (← LeanRef.toJSL tokens)
  if let some key := key then
    Js.Object.set (Props.WithData.asProps props) (← js#"key") (← key.toJs)
  Node.functionComponent component props (← js#[node])

private def plainCode (key : Option String) (node : Node) : ReactM Node := do
  let props ← js%{ "className" := js#"hl lean" }
  if let some key := key then Js.Object.set props (← js#"key") (← key.toJs)
  jsx%{<code @props={props}>{node}</code>}

/-- `value` as `<code class="hl lean">`, with hovers; wrap it in `pre` for a
block. `key` keys the element among its siblings. -/
def Highlighter.code (highlighter : Highlighter) (value : Highlighted)
    (key : Option String := none) : ReactM Node := do
  match highlighter.parts with
  | none => plainCode key (← render value)
  | some (renderer, component) =>
    let (node, tokens) ← (renderAt renderer (.root "root") value).run #[]
    Highlighter.wrap component key tokens node

/-- `renderExport` as `<code class="hl lean">`, with hovers. -/
def Highlighter.codeExport (highlighter : Highlighter) (tokens : Array Token)
    (code : Array Export.Highlighted) (root : Nat) (key : Option String := none) :
    ReactM (Option Node) := do
  match highlighter.parts with
  | none =>
    let some node ← renderExport tokens code root | return none
    return some (← plainCode key node)
  | some (renderer, component) =>
    let (some node, occurrences) ← (renderExportAt renderer tokens code root "root").run #[] | return none
    return some (← Highlighter.wrap component key occurrences node)

/-- Mark fresh props as a compiler message of this severity: the sheet frames
it with the severity's colour and keeps its line breaks. -/
def markSeverity (props : Props) (severity : Highlighted.Span.Kind) : ReactM Unit := do
  Js.Object.set props (← js#"data-verso-message-severity") (← severity.toString.toJs)

/-- Shared compiler-message presentation. The caller supplies fresh outer props
with its source identity and a factory-created label style. Summarized messages
use native details state; ordinary messages remain expanded. -/
def renderMessage (labelStyle props : Props)
    (message : Highlighted.Message) (summarize : Bool)
    (expandTraces : List Lean.Name := []) : ReactM Node := do
  markSeverity props message.severity
  let severity := message.severity.toString
  let content ← jsx%{<pre><code className="hl lean">
    {ProofWidgets.Html.text (message.toString expandTraces)}</code></pre>}
  if summarize then
    return ← jsx%{<details @props={props}><summary style={labelStyle}>
      {ProofWidgets.Html.text severity}</summary>{content}</details>}
  else
    return ← jsx%{<div @props={props}><div style={labelStyle}>
      {ProofWidgets.Html.text severity}</div>{content}</div>}

end VersoCast.Highlighting
