/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoCast.Renderer.Changes
import VersoCast.Renderer.Identity
import Std.Data.HashSet
public import Vir.ProofWidgets.Jsx
public import VersoCast.RenderPath
public meta import VersoCast.RenderPath

/-! Genre-agnostic document-to-React traversal.
Pure preparation/comparison helpers are re-exported from `Renderer.Changes`;
client hooks and styles come from `Renderer.Config`. -/
public section

namespace VersoCast.Renderer

open Lean.Vir
open Lean.Vir.React
open _root_.Verso
open Verso.Doc
open Internal

variable {g : Doc.Genre}
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private def applyAttributes (props : Props) (attributes : Array Attribute) : ReactM Unit := do
  for field in attributes do
    Js.Construction.field props field.name field.value

private def Internal.IdentityOrigin.jsLabel (strings : JsStrings.Fixed) : IdentityOrigin → Js.String
  | .structural => strings.values.structural
  | .explicit => strings.values.explicit
  | .fingerprint => strings.values.fingerprint
  | .positional => strings.values.positional

private def blockProps
    (styles : Styles)
    (debug : Bool)
    (identity : Identity)
    (kind : String)
    (changed focused : Bool)
    (decorate : Option (Props → ReactM Unit) := none)
    (style? : Option Props := none)
    (keyed : Bool := true) : ReactM Props := do
  let props ← Js.Object.empty
  if let some style := style? then Js.Object.set props styles.strings.keys.style style
  let classes := styles.strings.values
  Js.Object.set props styles.strings.keys.className <| match changed, focused with
    | false, false => classes.blockClass
    | true, false => classes.blockChangedClass
    | false, true => classes.blockFocusedClass
    | true, true => classes.blockChangedFocusedClass
  if let some decorate := decorate then decorate props
  if keyed then Js.Object.set props styles.strings.keys.key (← identity.reactKey.toJs)
  Js.Object.set props styles.strings.keys.dataVersoBlock (← identity.debugPath.toJs)
  Js.Object.set props styles.strings.keys.dataVersoKind (← kind.toJs)
  if debug then
    Js.Object.set props styles.strings.keys.dataVersoRenderId (← identity.friendlyId.toJs)
    Js.Object.set props styles.strings.keys.dataVersoIdentityOrigin (identity.origin.jsLabel styles.strings)
    Js.Object.set props styles.strings.keys.title (← (s!"render path: {identity.debugPath}\nidentity: {identity.friendlyId} ({identity.origin.label})").toJs)
  if changed then Js.Object.set props styles.strings.keys.dataVersoChange styles.strings.values.changed
  if focused then Js.Object.set props styles.strings.keys.dataVersoFocus styles.strings.values.cursor
  pure props

private def listItemProps
    (styles : Styles)
    (debug : Bool)
    (key path kind : String)
    (focused : Bool) : ReactM Props := do
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.key (← key.toJs)
  Js.Object.set props styles.strings.keys.className
    (if focused then styles.strings.values.listItemFocusedClass else styles.strings.values.listItemClass)
  Js.Object.set props styles.strings.keys.dataVersoListItem (← path.toJs)
  Js.Object.set props styles.strings.keys.dataVersoKind (← kind.toJs)
  if debug then Js.Object.set props styles.strings.keys.title (← (s!"source list item: {path}").toJs)
  if focused then Js.Object.set props styles.strings.keys.dataVersoFocus styles.strings.values.cursor
  pure props

/-- Source-preserving math node with a sibling-local React key;
caller attributes override style/class defaults. Key/mode and a component's
source are reserved; caller native values are borrowed and never mutated. -/
def renderMath
    (styles : Styles)
    (key : String)
    (mode : Lean.Doc.MathMode)
    (source : String)
    (attributes : Array Attribute := #[])
    (component? : Option (FunctionComponent Props) := none) : ReactM Node := do
  let modeValue : Js.String := match mode with
    | Lean.Doc.MathMode.inline => styles.strings.values.inline
    | Lean.Doc.MathMode.display => styles.strings.values.display
  let classValue : Js.String := match mode with
    | Lean.Doc.MathMode.inline => styles.strings.values.mathInlineClass
    | Lean.Doc.MathMode.display => styles.strings.values.mathDisplayClass
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.className classValue
  applyAttributes props attributes
  Js.Object.set props styles.strings.keys.key (← key.toJs)
  Js.Object.set props styles.strings.keys.dataVersoMathMode modeValue
  if let some component := component? then
    Js.Object.set props styles.strings.keys.source (← source.toJs)
    return ← Node.functionComponent component props (← js#[])
  return ← jsx%{<code @props={props}>{source.toJs}</code>}

/-- Whether an inline certainly renders something visible. Extension children
count unless they have children that show nothing: an empty one has an adapter
rendering or its own marker. Unknown cases err towards keeping a marker. -/
private partial def showsContent : _root_.Verso.Doc.Inline g → Bool
  | .text value | .code value | .math _ value => value.any fun (c : Char) => !c.isWhitespace
  | .linebreak _ => false
  | .image .. | .footnote .. => true
  | .emph content | .bold content | .link content _ | .concat content => content.any showsContent
  | .other _ content => content.isEmpty || content.any showsContent

private partial def renderInline (styles : Styles) (renderers : Renderers g) (debug : Bool)
    (key : String) : _root_.Verso.Doc.Inline g → ReactM Node
  | .text value => do Node.text (← value.toJs)
  | .linebreak value => do
      if renderers.hardLineBreaks then
        return ← jsx%{<br key={← key.toJs} />}
      Node.text (← value.toJs)
  | .code value => do
      let props ← Js.Object.empty
      Js.Object.set props styles.strings.keys.key (← key.toJs)
      return ← jsx%{<code @props={props}>{value.toJs}</code>}
  | .math mode value => renderMath styles key mode value #[] renderers.mathComponent?
  | .emph content => do
      let children ← renderInlineArray styles renderers debug content
      return ← jsx%{<em key={← key.toJs}>{Js.Array.ofArray children}</em>}
  | .bold content => do
      let children ← renderInlineArray styles renderers debug content
      return ← jsx%{<strong key={← key.toJs}>{Js.Array.ofArray children}</strong>}
  | .link content destination => do
      let renderChildren := fun _ => renderInlineArray styles renderers debug content
      if let some rendered ← renderers.renderLink? key destination renderChildren then
        return rendered
      let children ← renderChildren ()
      return ← jsx%{<a key={← key.toJs} href={← destination.toJs}>{Js.Array.ofArray children}</a>}
  | .footnote name content => do
      let label ← Node.text (← (s!"[{name}]").toJs)
      let label ← jsx%{<sup key="structural:label">{label}</sup>}
      let children ← renderInlineArray styles renderers debug content
      -- Footnotes are inline values: details/summary would make a paragraph
      -- invalid and cause the HTML parser to relocate its children during SSR.
      return ← jsx%{<span key={← key.toJs} className="vir-verso-footnote" role="note">
        {label}<span key="structural:body">{Js.Array.ofArray children}</span>
      </span>}
  | .image alt destination => do
      return ← jsx%{<img key={← key.toJs} src={← destination.toJs}
        alt={← alt.toJs}/>}
  | .concat content => do
      let props ← Js.Object.empty
      Js.Object.set props styles.strings.keys.key (← key.toJs)
      Node.fragment props (← Js.Array.ofArray (← renderInlineArray styles renderers debug content))
  | .other extension content => do
      if let (some host, some mount) := (renderers.host?, renderers.hostInline? extension) then
        if host.canMount mount then
          let children ← if mount.children then renderInlineArray styles renderers debug content else pure #[]
          if let some node ← host.mount key key mount (← Js.Object.empty) (inline := true) children then
            return node
      match ← renderers.renderInline? key extension (fun _ => renderInlineArray styles renderers debug content) with
      | some rendered => pure rendered
      | none =>
          let name := renderers.inlineName extension
          let props ← Js.Object.empty
          Js.Object.set props styles.strings.keys.className styles.strings.values.unsupportedExtensionClass
          Js.Object.set props styles.strings.keys.dataVersoExtension (← name.toJs)
          if content.any showsContent then
            -- Visible children carry the content; the name would interrupt the
            -- sentence. Keep it in the data attribute, and as a debug tooltip.
            Js.Object.set props styles.strings.keys.key (← key.toJs)
            if debug then
              Js.Object.set props styles.strings.keys.title
                (← (s!"unsupported inline extension: {name}").toJs)
            return ← jsx%{<span @props={props}>{Js.Array.ofArray (← renderInlineArray styles renderers debug content)}</span>}
          -- Without visible children, the marker is the only visible trace of the extension.
          Js.Object.set props styles.strings.keys.key (← key.toJs)
          return ← jsx%{<code @props={props}>{(s!"[inline extension: {name}]").toJs}</code>}

where
  renderInlineArray (styles : Styles) (renderers : Renderers g) (debug : Bool)
      (content : Array (_root_.Verso.Doc.Inline g)) : ReactM (Array Node) :=
    content.mapIdxM fun index inline => renderInline styles renderers debug s!"inline:{index}" inline

private def renderInlineList (styles : Styles) (renderers : Renderers g) (debug : Bool)
    (content : Array (_root_.Verso.Doc.Inline g)) : ReactM (Array Node) :=
  renderInline.renderInlineArray styles renderers debug content

private def headingNode
    (styles : Styles)
    (debug : Bool)
    (identity : Identity)
    (level : Nat)
    (content : Array Node)
    (changed focused : Bool)
    (header? : Option HeaderRenderer := none) : ReactM Node := do
  let props ← blockProps styles debug identity "heading" changed focused
  if let some header := header? then return ← header (min level 6) props content
  match level with
  | 1 => jsx%{<h1 @props={props}>{Js.Array.ofArray content}</h1>}
  | 2 => jsx%{<h2 @props={props}>{Js.Array.ofArray content}</h2>}
  | 3 => jsx%{<h3 @props={props}>{Js.Array.ofArray content}</h3>}
  | 4 => jsx%{<h4 @props={props}>{Js.Array.ofArray content}</h4>}
  | 5 => jsx%{<h5 @props={props}>{Js.Array.ofArray content}</h5>}
  | _ => jsx%{<h6 @props={props}>{Js.Array.ofArray content}</h6>}

private partial def renderBlock (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
    (changedIds : Std.HashSet String)
    (focus : Option String)
    (debug : Bool)
    (decorate : Option (Props → ReactM Unit))
    (identity : Identity) : _root_.Verso.Doc.Block g → ReactM Node
  | .para content => do
      let props ← blockProps styles debug identity "paragraph" (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      let children ← renderInlineList styles renderers debug content
      return ← jsx%{<p @props={props}>{Js.Array.ofArray children}</p>}
  | .code source => do
      let text ← Node.text (← source.toJs)
      let codeProps ← Js.Object.empty
      Js.Object.set codeProps styles.strings.keys.dataLanguage styles.strings.values.empty
      let code ← jsx%{<code @props={codeProps}>{text}</code>}
      let props ← blockProps styles debug identity "code" (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      return ← jsx%{<pre @props={props}>{code}</pre>}
  | .ul items => do
      let props ← blockProps styles debug identity "unordered-list" (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      let children ← items.mapIdxM fun index item => renderListItem styles renderers fingerprint changedIds focus debug identity.semanticKey s!"item:{index}" s!"{identity.debugPath}-item-{index}" item
      return ← jsx%{<ul @props={props}>{Js.Array.ofArray children}</ul>}
  | .ol start items => do
      let props ← blockProps styles debug identity "ordered-list" (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      Js.Object.set props styles.strings.keys.start (← (toString start).toJs)
      let children ← items.mapIdxM fun index item => renderListItem styles renderers fingerprint changedIds focus debug identity.semanticKey s!"item:{index}" s!"{identity.debugPath}-item-{index}" item
      return ← jsx%{<ol @props={props}>{Js.Array.ofArray children}</ol>}
  | .dl items => do
      let children ← items.mapIdxM fun index item =>
        renderDescItem styles renderers fingerprint changedIds focus debug identity.semanticKey s!"item:{index}" s!"{identity.debugPath}-item-{index}" item
      let props ← blockProps styles debug identity "description-list" (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      return ← jsx%{<dl @props={props}>{Js.Array.ofArray children.flatten}</dl>}
  | .blockquote content => do
      let props ← blockProps styles debug identity "blockquote" (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      let children ← renderBlockArray styles renderers fingerprint changedIds focus debug identity.semanticKey identity.debugPath content
      return ← jsx%{<blockquote @props={props}>{Js.Array.ofArray children}</blockquote>}
  | .concat content => do
      -- Concatenations are React fragments, not DOM nodes. A source block may
      -- expand to several children; mark those children without adding a wrapper.
      let props ← Js.Object.empty
      Js.Object.set props styles.strings.keys.key (← identity.reactKey.toJs)
      Node.fragment props
        (← Js.Array.ofArray
          (← renderBlockArray styles renderers fingerprint changedIds focus debug identity.semanticKey identity.debugPath content
            (focusChildren := focus == some identity.debugPath) (decorate := decorate)))
  | .other extension content => do
      let changed := changedIds.contains identity.debugPath
      let focused := focus == some identity.debugPath
      let attributes := fun kind style => blockProps styles debug identity kind changed focused decorate (some style)
      let children : BlockChildren := {
        render := fun _ =>
          renderBlockArray styles renderers fingerprint changedIds focus debug identity.semanticKey identity.debugPath content
        renderWith := fun inner =>
          renderBlockArray styles renderers fingerprint changedIds focus debug identity.semanticKey identity.debugPath content
            (focusChildren := focused)
            (decorate := some fun props => do
              inner props
              if let some outer := decorate then outer props)
        splitParagraph? := fun _ => do
          let some first := content[0]? | none
          let .para inlines := first | none
          let identities := blockIdentities renderers identity.semanticKey identity.debugPath content fingerprint
          let leading := identities[0]!
          let summary : Unit → ReactM (Props × Array Node) := fun _ => do
            let props ← blockProps styles debug leading "paragraph"
              (changedIds.contains leading.debugPath) (focus == some leading.debugPath)
            return (props, ← renderInlineList styles renderers debug inlines)
          let body : Unit → ReactM (Array Node) := fun _ => (content.extract 1 content.size).mapIdxM fun index block =>
            renderBlock styles renderers fingerprint changedIds focus debug none identities[index + 1]! block
          some (summary, body)
        listItems? := fun _ => do
          let #[.ul items] := content | none
          let list := (blockIdentities renderers identity.semanticKey identity.debugPath content fingerprint)[0]!
          some (items.mapIdx fun index item => fun _ : Unit => do
            let key := s!"item:{index}"
            let path := RenderPath.child list.debugPath "item" index
            let props ← listItemProps styles debug key path "list-item"
              (focus == some path || focus == some list.debugPath)
            let nodes ← renderBlockArray styles renderers fingerprint changedIds focus debug
              (semanticChild list.semanticKey "item" key) path item.contents
            return (props, nodes)) }
      if let (some host, some mount) := (renderers.host?, renderers.hostBlock? extension) then
        if host.canMount mount then
          let props ← blockProps styles debug identity "host-component" changed focused decorate (keyed := false)
          Js.Object.set props styles.strings.keys.dataVersoExtension (← mount.name.toJs)
          let nodes ← if mount.children then children.render () else pure #[]
          if let some node ← host.mount identity.reactKey identity.semanticKey mount props (children := nodes) then
            return node
      match ← renderers.renderBlock? identity.reactKey attributes extension children with
      | some rendered => pure rendered
      | none =>
          let markerProps ← Js.Object.empty
          let marker ← jsx%{<code @props={markerProps}>{(s!"[block extension: {renderers.blockName extension}]").toJs}</code>}
          let props ← blockProps styles debug identity "unsupported-extension" changed focused decorate
          Js.Object.set props styles.strings.keys.dataVersoExtension (← (renderers.blockName extension).toJs)
          let childNodes ← children.render ()
          return ← jsx%{<div @props={props}>{marker}{Js.Array.ofArray childNodes}</div>}

where
  renderListItem (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
      (changedIds : Std.HashSet String)
      (focus : Option String)
      (debug : Bool)
      (parentSemanticKey key path : String)
      (item : Lean.Doc.ListItem (_root_.Verso.Doc.Block g)) :
      ReactM Node := do
    let .mk content := item
    let props ← listItemProps styles debug key path "list-item" (focus == some path)
    let children ← renderBlockArray styles renderers fingerprint changedIds focus debug
      (semanticChild parentSemanticKey "item" key) path content
    return ← jsx%{<li @props={props}>{Js.Array.ofArray children}</li>}

  renderDescItem (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
      (changedIds : Std.HashSet String)
      (focus : Option String)
      (debug : Bool)
      (parentSemanticKey key path : String)
      (item : Lean.Doc.DescItem
        (_root_.Verso.Doc.Inline g) (_root_.Verso.Doc.Block g)) :
      ReactM (Array Node) := do
    let .mk term description := item
    let termPath := s!"{path}-term"
    let descriptionPath := s!"{path}-description"
    -- The shared item address selects both halves. Each exposed DOM address
    -- also selects its own half, just like ordinary block/list-item addresses.
    let termProps ← listItemProps styles debug s!"{key}:term" termPath "description-term"
      (focus == some path || focus == some termPath)
    let termChildren ← renderInlineList styles renderers debug term
    let termNode ← jsx%{<dt @props={termProps}>{Js.Array.ofArray termChildren}</dt>}
    let descriptionProps ← listItemProps styles debug s!"{key}:description" descriptionPath "description-value"
      (focus == some path || focus == some descriptionPath)
    let descriptionChildren ← renderBlockArray styles renderers fingerprint changedIds focus debug
      (semanticChild parentSemanticKey "description" key) descriptionPath description
    let descriptionNode ← jsx%{<dd @props={descriptionProps}>{Js.Array.ofArray descriptionChildren}</dd>}
    pure #[termNode, descriptionNode]

  renderBlockArray (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
      (changedIds : Std.HashSet String)
      (focus : Option String)
      (debug : Bool)
      (parentSemanticKey debugParent : String)
      (content : Array (_root_.Verso.Doc.Block g))
      (focusChildren : Bool := false)
      (decorate : Option (Props → ReactM Unit) := none) :
      ReactM (Array Node) := do
    let identities := blockIdentities renderers parentSemanticKey debugParent content fingerprint
    content.mapIdxM fun index block =>
      let identity := identities[index]!
      renderBlock styles renderers fingerprint changedIds
        (if focusChildren then some identity.debugPath else focus) debug decorate identity block

-- A preview keeps the unfocused elements in a native object owned by React.
-- Build it once per snapshot and never mutate it after publication. A move
-- rebuilds just the selected block (including transparent fragments) or
-- heading, plus its ancestor sections. Static rendering needs no index.
private inductive Reuse where
  | direct
  | collect (nodes : Js.Object)
  | select (nodes : Js.Object) (path : String)

private def Reuse.subtree (reuse : Reuse) (path : String) (build : Unit → ReactM Node) :
    ReactM Node := do
  match reuse with
  | .direct => build ()
  | .collect nodes =>
    let node ← build ()
    Js.Object.set nodes (← path.toJs) node
    return node
  | .select nodes target =>
    if target == path || target.startsWith (path ++ "-") then return ← build ()
    let key ← path.toJs
    if ← Js.Object.hasOwn nodes key then return JsHandleView.unsafeCast (← Js.Object.get nodes key)
    build ()

private partial def renderPart (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
    (changedIds : Std.HashSet String)
    (focus : Option String)
    (debug : Bool)
    (identity : Identity)
    (level : Nat)
    (part : _root_.Verso.Doc.Part g)
    (reuse : Reuse)
    (header? : Option HeaderRenderer := none) : ReactM Node := do
  if let some metadata := part.metadata then
    let renderDefault := fun header? =>
      renderPart styles renderers fingerprint changedIds focus debug identity level part.withoutMetadata reuse header?
    if let some rendered ← renderers.renderPart? identity.reactKey metadata part.withoutMetadata renderDefault then
      return rendered
  let headingIdentity := headingIdentity identity
  let heading ← reuse.subtree headingIdentity.debugPath fun _ => do
    headingNode styles debug headingIdentity level
      (← renderInlineList styles renderers debug part.title)
      (changedIds.contains headingIdentity.debugPath) (focus == some headingIdentity.debugPath) header?
  let identities := blockIdentities renderers identity.semanticKey identity.debugPath part.content fingerprint
  let content ← part.content.mapIdxM fun index block =>
    let id := identities[index]!
    reuse.subtree id.debugPath fun _ =>
      renderBlock styles renderers fingerprint changedIds focus debug none id block
  let partIdentities := partIdentities renderers identity.semanticKey identity.debugPath part.subParts fingerprint
  let subParts ← part.subParts.mapIdxM fun index child =>
    let id := partIdentities[index]!
    reuse.subtree id.debugPath fun _ =>
      renderPart styles renderers fingerprint changedIds focus debug id (level + 1) child reuse
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.key (← identity.reactKey.toJs)
  Js.Object.set props styles.strings.keys.className styles.strings.values.partClass
  Js.Object.set props styles.strings.keys.dataVersoPart (← identity.debugPath.toJs)
  if debug then
    Js.Object.set props styles.strings.keys.dataVersoRenderId (← identity.friendlyId.toJs)
    Js.Object.set props styles.strings.keys.dataVersoIdentityOrigin (identity.origin.jsLabel styles.strings)
    Js.Object.set props styles.strings.keys.title (← (s!"render path: {identity.debugPath}\nidentity: {identity.friendlyId} ({identity.origin.label})").toJs)
  return ← jsx%{<section @props={props}>{heading}{Js.Array.ofArray content}{Js.Array.ofArray subParts}</section>}

/-- The shared document stylesheet. React 19 hoists it into the document head
and keeps one copy per page; other hosts may keep it in place, where it is not displayed. -/
private def stylesheet (styles : Styles) (options : Options g) : ReactM Node := do
  unless options.includeStylesheet do return Node.ofJs (← Js.Nullable.null (α := Node))
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.href styles.sheetId
  Js.Object.set props styles.strings.keys.precedence styles.sheetId
  -- The HTML parser reads style contents as raw text. Only the fixed library sheet goes here.
  Js.Object.set props (← js#"dangerouslySetInnerHTML") (← js%{ "__html" := styles.sheet })
  Node.createElement (← ElementType.tag styles.strings.values.styleTag) props (← Js.Array.empty)

private def chromeClass (styles : Styles) : Chrome → Js.String
  | .document => styles.strings.values.documentClass
  | .bare => styles.strings.values.bareClass

/-- The root container's props: the chrome class, caller attributes, and in
debug mode the summary of what this render marks. -/
private def rootProps (styles : Styles) (options : Options g) (changedIds : Std.HashSet String) :
    ReactM Props := do
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.className (chromeClass styles options.chrome)
  applyAttributes props options.attributes
  if options.debug then
    Js.Object.set props styles.strings.keys.dataVersoChangedBlockCount (← (toString changedIds.size).toJs)
    Js.Object.set props styles.strings.keys.dataVersoFocusBlock (← (options.focus.getD "").toJs)
  return props

private def renderDocument (styles : Styles) (input : Doc.Part g) (options : Options g)
    (renderers : Renderers g) (reuse : Reuse) : ReactM Node := do
  let fingerprint := options.fingerprint?.getD renderers.fingerprint
  -- One membership test per rendered block: hash the supplied paths once.
  let changedIds : Std.HashSet String := ({} : Std.HashSet String).insertMany options.changedIds
  let rootPart ← renderPart styles renderers fingerprint changedIds options.focus options.debug rootIdentity 1 input reuse
  let props ← rootProps styles options changedIds
  return ← jsx%{<article @props={props}>{stylesheet styles options}{rootPart}</article>}

/-- Construct a native React subtree for any Verso genre. No JSON or equality instances are required. -/
def render (styles : Styles) (input : Doc.Part g) (options : Options g := {})
    (renderers : Renderers g := {}) : ReactM Node :=
  renderDocument styles input options renderers .direct

/-- Memoize an unfocused document inside one React view. The dependencies
must cover all inputs except focus, including the renderers' page context. -/
def Internal.useFocusedDocument (styles : Styles) (input : Doc.Part g) (options : Options g)
    (renderers : Renderers g) (deps : DependencyList) : ReactM Node := do
  let prepare ← Js.Function.ofLean0 do
    let nodes ← Js.Object.empty
    let base ← renderDocument styles input { options with focus := none } renderers (.collect nodes)
    Js.Object.set nodes (← js#"article") base
    return nodes
  let nodes ← Hooks.useMemo prepare deps
  let select ← Js.Function.ofLean0 do
    match options.focus with
    | none => return JsHandleView.unsafeCast (← Js.Object.get nodes (← js#"article"))
    | some path => renderDocument styles input options renderers (.select nodes path)
  let key ← match options.focus with
    | some path => pure (Js.erase (← path.toJs))
    | none => pure (Js.erase (← Js.Nullable.null (α := Js.String)))
  Hooks.useMemo select (← js#[Js.erase nodes, key])

/-- Render blocks without a part around them, such as a docstring or a popup
body: a `div` with `options.chrome`, and the same block identities, change
marks and focus as `render`. Embedded snippets usually want `chrome := .bare`. -/
def renderBlocks (styles : Styles) (blocks : Array (Doc.Block g)) (options : Options g := {})
    (renderers : Renderers g := {}) : ReactM Node := do
  let fingerprint := options.fingerprint?.getD renderers.fingerprint
  let changedIds : Std.HashSet String := ({} : Std.HashSet String).insertMany options.changedIds
  let nodes ← renderBlock.renderBlockArray styles renderers fingerprint changedIds options.focus
    options.debug rootIdentity.semanticKey rootIdentity.debugPath blocks
  let props ← rootProps styles options changedIds
  return ← jsx%{<div @props={props}>{stylesheet styles options}{Js.Array.ofArray nodes}</div>}

/-- Render inlines as phrasing content, valid inside a paragraph, heading or
popup title: a `span.vir-verso-inline` with the caller's attributes. Inline
content has no chrome, block identities or focus. -/
def renderInlines (styles : Styles) (inlines : Array (Doc.Inline g)) (options : Options g := {})
    (renderers : Renderers g := {}) : ReactM Node := do
  let nodes ← renderInlineList styles renderers options.debug inlines
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.className styles.strings.values.inlineClass
  applyAttributes props options.attributes
  return ← jsx%{<span @props={props}>{stylesheet styles options}{Js.Array.ofArray nodes}</span>}

end VersoCast.Renderer
