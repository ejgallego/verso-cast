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

private def applyAttributes (props : Js Props) (attributes : Array Attribute) : ReactM Unit := do
  for field in attributes do
    Js.Construction.field props field.name field.value

private def Internal.IdentityOrigin.jsLabel (strings : JsStrings.Fixed) : IdentityOrigin → Js String
  | .structural => strings.values.structural
  | .explicit => strings.values.explicit
  | .fingerprint => strings.values.fingerprint
  | .positional => strings.values.positional

private def blockProps
    (styles : Styles)
    (debug : Bool)
    (identity : Identity)
    (kind : String)
    (style : Js Props)
    (changed focused : Bool)
    (decorate : Option (Js Props → ReactM Unit) := none) : ReactM (Js Props) := do
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.style style
  let classes := styles.strings.values
  Js.Object.set props styles.strings.keys.className <| match changed, focused with
    | false, false => classes.blockClass
    | true, false => classes.blockChangedClass
    | false, true => classes.blockFocusedClass
    | true, true => classes.blockChangedFocusedClass
  if let some decorate := decorate then decorate props
  Js.Object.set props styles.strings.keys.key (← JsValue.ofString identity.reactKey)
  Js.Object.set props styles.strings.keys.dataVersoBlock (← JsValue.ofString identity.debugPath)
  Js.Object.set props styles.strings.keys.dataVersoKind (← JsValue.ofString kind)
  if debug then
    Js.Object.set props styles.strings.keys.dataVersoRenderId (← JsValue.ofString identity.friendlyId)
    Js.Object.set props styles.strings.keys.dataVersoIdentityOrigin (identity.origin.jsLabel styles.strings)
    Js.Object.set props styles.strings.keys.title (← JsValue.ofString s!"render path: {identity.debugPath}\nidentity: {identity.friendlyId} ({identity.origin.label})")
  if changed then Js.Object.set props styles.strings.keys.dataVersoChange styles.strings.values.changed
  if focused then Js.Object.set props styles.strings.keys.dataVersoFocus styles.strings.values.cursor
  pure props

private def listItemProps
    (styles : Styles)
    (debug : Bool)
    (key path kind : String)
    (style : Js Props)
    (focused : Bool) : ReactM (Js Props) := do
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.style style
  Js.Object.set props styles.strings.keys.key (← JsValue.ofString key)
  Js.Object.set props styles.strings.keys.className
    (if focused then styles.strings.values.listItemFocusedClass else styles.strings.values.listItemClass)
  Js.Object.set props styles.strings.keys.dataVersoListItem (← JsValue.ofString path)
  Js.Object.set props styles.strings.keys.dataVersoKind (← JsValue.ofString kind)
  if debug then Js.Object.set props styles.strings.keys.title (← JsValue.ofString s!"source list item: {path}")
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
    (component? : Option (FunctionComponent Props) := none)
    (preludeId? : Option String := none) : ReactM (Lean.Vir.Js Node) := do
  let modeValue : Js String := match mode with
    | Lean.Doc.MathMode.inline => styles.strings.values.inline
    | Lean.Doc.MathMode.display => styles.strings.values.display
  let classValue : Js String := match mode with
    | Lean.Doc.MathMode.inline => styles.strings.values.mathInlineClass
    | Lean.Doc.MathMode.display => styles.strings.values.mathDisplayClass
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.className classValue
  applyAttributes props attributes
  Js.Object.set props styles.strings.keys.key (← JsValue.ofString key)
  Js.Object.set props styles.strings.keys.dataVersoMathMode modeValue
  if let some preludeId := preludeId? then
    Js.Object.set props styles.strings.keys.dataVersoMathPrelude (← JsValue.ofString preludeId)
  if let some component := component? then
    Js.Object.set props styles.strings.keys.source (← JsValue.ofString source)
    return ← Node.functionComponent component props (← js#[])
  return ← jsx%{<code @props={props}>{Lean.Vir.React.Node.text (← JsValue.ofString source)}</code>}

/-- Whether an inline certainly renders something visible. Extension children
count unless they have children that show nothing: an empty one has an adapter
rendering or its own marker. Unknown cases err towards keeping a marker. -/
private partial def showsContent : _root_.Verso.Doc.Inline g → Bool
  | .text value | .code value | .math _ value => value.any fun (c : Char) => !c.isWhitespace
  | .linebreak _ => false
  | .image .. | .footnote .. => true
  | .emph content | .bold content | .link content _ | .concat content => content.any showsContent
  | .other _ content => content.isEmpty || content.any showsContent

private def scopeId (idPrefix raw : String) : String :=
  if idPrefix.isEmpty then raw else idPrefix ++ raw

private def scopeHref (idPrefix destination : String) : String :=
  if !idPrefix.isEmpty && destination.startsWith "#" then
    "#" ++ idPrefix ++ (destination.drop 1)
  else destination

private partial def renderInline (styles : Styles) (renderers : Renderers g) (debug : Bool)
    (idPrefix : String) (key : String) : _root_.Verso.Doc.Inline g → ReactM (Lean.Vir.Js Node)
  | .text value | .linebreak value => do Node.text (← JsValue.ofString value)
  | .code value => do
      let props ← Js.Object.empty
      Js.Object.set props styles.strings.keys.key (← JsValue.ofString key)
      return ← jsx%{<code @props={props}>{Lean.Vir.React.Node.text (← JsValue.ofString value)}</code>}
  | .math mode value => renderMath styles key mode value #[] renderers.mathComponent?
  | .emph content => do
      let children ← renderInlineArray styles renderers debug idPrefix content
      return ← jsx%{<em key={← JsValue.ofString key}>{Js.Array.ofArray children}</em>}
  | .bold content => do
      let children ← renderInlineArray styles renderers debug idPrefix content
      return ← jsx%{<strong key={← JsValue.ofString key}>{Js.Array.ofArray children}</strong>}
  | .link content destination => do
      let renderChildren := fun _ => renderInlineArray styles renderers debug idPrefix content
      if let some rendered ← renderers.renderLink? key destination renderChildren then
        return rendered
      let children ← renderChildren ()
      let href := scopeHref idPrefix destination
      return ← jsx%{<a key={← JsValue.ofString key} href={← JsValue.ofString href}>{Js.Array.ofArray children}</a>}
  | .footnote name content => do
      let label ← Node.text (← JsValue.ofString s!"[{name}]")
      let label ← jsx%{<sup key="structural:label">{pure label}</sup>}
      let children ← renderInlineArray styles renderers debug idPrefix content
      -- Footnotes are inline values: details/summary would make a paragraph
      -- invalid and cause the HTML parser to relocate its children during SSR.
      let props ← Js.Object.empty
      Js.Object.set props styles.strings.keys.key (← JsValue.ofString key)
      Js.Object.set props styles.strings.keys.className (← js#"vir-verso-footnote")
      Js.Object.set props (← js#"role") (← js#"note")
      if !idPrefix.isEmpty then
        Js.Object.set props styles.strings.keys.id (← JsValue.ofString (scopeId idPrefix s!"fn-{name}"))
      return ← jsx%{<span @props={props}>
        {pure label}<span key="structural:body">{Js.Array.ofArray children}</span>
      </span>}
  | .image alt destination => do
      return ← jsx%{<img key={← JsValue.ofString key} src={← JsValue.ofString destination}
        alt={← JsValue.ofString alt}/>}
  | .concat content => do
      let props ← Js.Object.empty
      Js.Object.set props styles.strings.keys.key (← JsValue.ofString key)
      Node.fragment props (← Js.Array.ofArray (← renderInlineArray styles renderers debug idPrefix content))
  | .other extension content => do
      match ← renderers.renderInline? key extension (fun _ => renderInlineArray styles renderers debug idPrefix content) with
      | some rendered => pure rendered
      | none =>
          let name := renderers.inlineName extension
          let props ← Js.Object.empty
          Js.Object.set props styles.strings.keys.className styles.strings.values.unsupportedExtensionClass
          Js.Object.set props styles.strings.keys.dataVersoExtension (← JsValue.ofString name)
          if content.any showsContent then
            -- Visible children carry the content; the name would interrupt the
            -- sentence. Keep it in the data attribute, and as a debug tooltip.
            Js.Object.set props styles.strings.keys.key (← JsValue.ofString key)
            if debug then
              Js.Object.set props styles.strings.keys.title
                (← JsValue.ofString s!"unsupported inline extension: {name}")
            return ← jsx%{<span @props={props}>{Js.Array.ofArray (← renderInlineArray styles renderers debug idPrefix content)}</span>}
          -- Without visible children, the marker is the only visible trace of the extension.
          Js.Object.set props styles.strings.keys.key (← JsValue.ofString key)
          return ← jsx%{<code @props={props}>{Lean.Vir.React.Node.text (← JsValue.ofString s!"[inline extension: {name}]")}</code>}

where
  renderInlineArray (styles : Styles) (renderers : Renderers g) (debug : Bool) (idPrefix : String)
      (content : Array (_root_.Verso.Doc.Inline g)) : ReactM (Array (Lean.Vir.Js Node)) :=
    content.mapIdxM fun index inline => renderInline styles renderers debug idPrefix s!"inline:{index}" inline

private def renderInlineList (styles : Styles) (renderers : Renderers g) (debug : Bool)
    (idPrefix : String) (content : Array (_root_.Verso.Doc.Inline g)) : ReactM (Array (Lean.Vir.Js Node)) :=
  renderInline.renderInlineArray styles renderers debug idPrefix content

private def headingNode
    (styles : Styles)
    (debug : Bool)
    (identity : Identity)
    (level : Nat)
    (content : Array (Lean.Vir.Js Node))
    (changed focused : Bool)
    (header? : Option HeaderRenderer := none) : ReactM (Lean.Vir.Js Node) := do
  let props ← blockProps styles debug identity "heading" (styles.heading level) changed focused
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
    (idPrefix : String)
    (decorate : Option (Js Props → ReactM Unit))
    (identity : Identity) : _root_.Verso.Doc.Block g → ReactM (Lean.Vir.Js Node)
  | .para content => do
      let props ← blockProps styles debug identity "paragraph" (styles.paragraph) (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      let children ← renderInlineList styles renderers debug idPrefix content
      return ← jsx%{<p @props={props}>{Js.Array.ofArray children}</p>}
  | .code source => do
      let text ← Node.text (← JsValue.ofString source)
      let codeProps ← Js.Object.empty
      Js.Object.set codeProps styles.strings.keys.dataLanguage styles.strings.values.empty
      let code ← jsx%{<code @props={codeProps}>{pure text}</code>}
      let props ← blockProps styles debug identity "code" (styles.codeBlock) (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      return ← jsx%{<pre @props={props}>{pure code}</pre>}
  | .ul items => do
      let props ← blockProps styles debug identity "unordered-list" (styles.list) (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      let children ← items.mapIdxM fun index item => renderListItem styles renderers fingerprint changedIds focus debug idPrefix identity.semanticKey s!"item:{index}" s!"{identity.debugPath}-item-{index}" item
      return ← jsx%{<ul @props={props}>{Js.Array.ofArray children}</ul>}
  | .ol start items => do
      let props ← blockProps styles debug identity "ordered-list" (styles.list) (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      Js.Object.set props styles.strings.keys.start (← JsValue.ofString (toString start))
      let children ← items.mapIdxM fun index item => renderListItem styles renderers fingerprint changedIds focus debug idPrefix identity.semanticKey s!"item:{index}" s!"{identity.debugPath}-item-{index}" item
      return ← jsx%{<ol @props={props}>{Js.Array.ofArray children}</ol>}
  | .dl items => do
      let children ← items.mapIdxM fun index item =>
        renderDescItem styles renderers fingerprint changedIds focus debug idPrefix identity.semanticKey s!"item:{index}" s!"{identity.debugPath}-item-{index}" item
      let props ← blockProps styles debug identity "description-list" (styles.descriptionList) (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      return ← jsx%{<dl @props={props}>{Js.Array.ofArray children.flatten}</dl>}
  | .blockquote content => do
      let props ← blockProps styles debug identity "blockquote" (styles.blockquote) (changedIds.contains identity.debugPath) (focus == some identity.debugPath) decorate
      let children ← renderBlockArray styles renderers fingerprint changedIds focus debug idPrefix identity.semanticKey identity.debugPath content
      return ← jsx%{<blockquote @props={props}>{Js.Array.ofArray children}</blockquote>}
  | .concat content => do
      -- Concatenations are React fragments, not DOM nodes. A source block may
      -- expand to several children; mark those children without adding a wrapper.
      let props ← Js.Object.empty
      Js.Object.set props styles.strings.keys.key (← JsValue.ofString identity.reactKey)
      Node.fragment props
        (← Js.Array.ofArray
          (← renderBlockArray styles renderers fingerprint changedIds focus debug idPrefix identity.semanticKey identity.debugPath content
            (focusChildren := focus == some identity.debugPath) (decorate := decorate)))
  | .other extension content => do
      let changed := changedIds.contains identity.debugPath
      let focused := focus == some identity.debugPath
      let attributes := fun kind style => blockProps styles debug identity kind style changed focused decorate
      let children : BlockChildren := {
        render := fun _ =>
          renderBlockArray styles renderers fingerprint changedIds focus debug idPrefix identity.semanticKey identity.debugPath content
        renderWith := fun inner =>
          renderBlockArray styles renderers fingerprint changedIds focus debug idPrefix identity.semanticKey identity.debugPath content
            (focusChildren := focused)
            (decorate := some fun props => do
              inner props
              if let some outer := decorate then outer props)
        splitParagraph? := fun _ => do
          let some first := content[0]? | none
          let .para inlines := first | none
          let identities := blockIdentities renderers identity.semanticKey identity.debugPath content fingerprint
          let leading := identities[0]!
          let summary : Unit → ReactM (Js Props × Array (Js Node)) := fun _ => do
            let props ← blockProps styles debug leading "paragraph" styles.paragraph
              (changedIds.contains leading.debugPath) (focus == some leading.debugPath)
            return (props, ← renderInlineList styles renderers debug idPrefix inlines)
          let body : Unit → ReactM (Array (Js Node)) := fun _ => (content.extract 1 content.size).mapIdxM fun index block =>
            renderBlock styles renderers fingerprint changedIds focus debug idPrefix none identities[index + 1]! block
          some (summary, body)
        listItems? := fun _ => do
          let #[.ul items] := content | none
          let list := (blockIdentities renderers identity.semanticKey identity.debugPath content fingerprint)[0]!
          some (items.mapIdx fun index item => fun _ : Unit => do
            let key := s!"item:{index}"
            let path := RenderPath.child list.debugPath "item" index
            let props ← listItemProps styles debug key path "list-item" styles.listItem
              (focus == some path || focus == some list.debugPath)
            let nodes ← renderBlockArray styles renderers fingerprint changedIds focus debug idPrefix
              (semanticChild list.semanticKey "item" key) path item.contents
            return (props, nodes)) }
      match ← renderers.renderBlock? identity.reactKey attributes extension children with
      | some rendered => pure rendered
      | none =>
          let markerProps ← Js.Object.empty
          let marker ← jsx%{<code @props={markerProps}>{Lean.Vir.React.Node.text (← JsValue.ofString s!"[block extension: {renderers.blockName extension}]")}</code>}
          let props ← attributes "unsupported-extension" (styles.unsupported)
          Js.Object.set props styles.strings.keys.dataVersoExtension (← JsValue.ofString (renderers.blockName extension))
          let childNodes ← children.render ()
          return ← jsx%{<div @props={props}>{pure marker}{Js.Array.ofArray childNodes}</div>}

where
  renderListItem (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
      (changedIds : Std.HashSet String)
      (focus : Option String)
      (debug : Bool)
      (idPrefix : String)
      (parentSemanticKey key path : String)
      (item : Lean.Doc.ListItem (_root_.Verso.Doc.Block g)) :
      ReactM (Lean.Vir.Js Node) := do
    let .mk content := item
    let props ← listItemProps styles debug key path "list-item" (styles.listItem) (focus == some path)
    let children ← renderBlockArray styles renderers fingerprint changedIds focus debug idPrefix
      (semanticChild parentSemanticKey "item" key) path content
    return ← jsx%{<li @props={props}>{Js.Array.ofArray children}</li>}

  renderDescItem (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
      (changedIds : Std.HashSet String)
      (focus : Option String)
      (debug : Bool)
      (idPrefix : String)
      (parentSemanticKey key path : String)
      (item : Lean.Doc.DescItem
        (_root_.Verso.Doc.Inline g) (_root_.Verso.Doc.Block g)) :
      ReactM (Array (Lean.Vir.Js Node)) := do
    let .mk term description := item
    let termPath := s!"{path}-term"
    let descriptionPath := s!"{path}-description"
    -- The shared item address selects both halves. Each exposed DOM address
    -- also selects its own half, just like ordinary block/list-item addresses.
    let termProps ← listItemProps styles debug s!"{key}:term" termPath "description-term" (styles.descriptionTerm)
      (focus == some path || focus == some termPath)
    let termChildren ← renderInlineList styles renderers debug idPrefix term
    let termNode ← jsx%{<dt @props={termProps}>{Js.Array.ofArray termChildren}</dt>}
    let descriptionProps ← listItemProps styles debug s!"{key}:description" descriptionPath "description-value" (styles.descriptionValue)
      (focus == some path || focus == some descriptionPath)
    let descriptionChildren ← renderBlockArray styles renderers fingerprint changedIds focus debug idPrefix
      (semanticChild parentSemanticKey "description" key) descriptionPath description
    let descriptionNode ← jsx%{<dd @props={descriptionProps}>{Js.Array.ofArray descriptionChildren}</dd>}
    pure #[termNode, descriptionNode]

  renderBlockArray (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
      (changedIds : Std.HashSet String)
      (focus : Option String)
      (debug : Bool)
      (idPrefix : String)
      (parentSemanticKey debugParent : String)
      (content : Array (_root_.Verso.Doc.Block g))
      (focusChildren : Bool := false)
      (decorate : Option (Js Props → ReactM Unit) := none) :
      ReactM (Array (Lean.Vir.Js Node)) := do
    let identities := blockIdentities renderers parentSemanticKey debugParent content fingerprint
    content.mapIdxM fun index block =>
      let identity := identities[index]!
      renderBlock styles renderers fingerprint changedIds
        (if focusChildren then some identity.debugPath else focus) debug idPrefix decorate identity block

private partial def renderPart (styles : Styles) (renderers : Renderers g) (fingerprint : Fingerprint.Value g → Option String)
    (changedIds : Std.HashSet String)
    (focus : Option String)
    (debug : Bool)
    (idPrefix : String)
    (identity : Identity)
    (level : Nat)
    (part : _root_.Verso.Doc.Part g)
    (header? : Option HeaderRenderer := none) : ReactM (Lean.Vir.Js Node) := do
  if let some metadata := part.metadata then
    let renderDefault := fun header? =>
      renderPart styles renderers fingerprint changedIds focus debug idPrefix identity level part.withoutMetadata header?
    if let some rendered ← renderers.renderPart? identity.reactKey metadata part.withoutMetadata renderDefault then
      return rendered
  let headingIdentity := headingIdentity identity
  let heading ← headingNode styles debug headingIdentity level
    (← renderInlineList styles renderers debug idPrefix part.title)
    (changedIds.contains headingIdentity.debugPath) (focus == some headingIdentity.debugPath) header?
  let identities := blockIdentities renderers identity.semanticKey identity.debugPath part.content fingerprint
  let content ← part.content.mapIdxM fun index block =>
    renderBlock styles renderers fingerprint changedIds focus debug idPrefix none identities[index]! block
  let partIdentities := partIdentities renderers identity.semanticKey identity.debugPath part.subParts fingerprint
  let subParts ← part.subParts.mapIdxM fun index child =>
    renderPart styles renderers fingerprint changedIds focus debug idPrefix partIdentities[index]! (level + 1) child
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.key (← JsValue.ofString identity.reactKey)
  Js.Object.set props styles.strings.keys.className styles.strings.values.partClass
  Js.Object.set props styles.strings.keys.dataVersoPart (← JsValue.ofString identity.debugPath)
  if debug then
    Js.Object.set props styles.strings.keys.dataVersoRenderId (← JsValue.ofString identity.friendlyId)
    Js.Object.set props styles.strings.keys.dataVersoIdentityOrigin (identity.origin.jsLabel styles.strings)
    Js.Object.set props styles.strings.keys.title (← JsValue.ofString s!"render path: {identity.debugPath}\nidentity: {identity.friendlyId} ({identity.origin.label})")
  return ← jsx%{<section @props={props}>{pure heading}{Js.Array.ofArray content}{Js.Array.ofArray subParts}</section>}

/-- The shared document stylesheet. React 19 hoists it into the document head
and keeps one copy per page; older hosts keep it in place, where it is not displayed. -/
private def stylesheet (styles : Styles) : ReactM (Lean.Vir.Js Node) := do
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.href styles.sheetId
  Js.Object.set props styles.strings.keys.precedence styles.sheetId
  Node.createElement (← ElementType.tag styles.strings.values.styleTag) props
    (← Js.Array.ofArray #[← Node.text styles.sheet])

private def chromeClass (styles : Styles) : Chrome → Js String
  | .document => styles.strings.values.documentClass
  | .bare => styles.strings.values.bareClass

/-- Construct a native React subtree for any Verso genre. No JSON or equality instances are required. -/
def render (styles : Styles) (input : Doc.Part g) (options : Options g := {})
    (renderers : Renderers g := {}) : ReactM (Lean.Vir.Js Node) := do
  let fingerprint := options.fingerprint?.getD renderers.fingerprint
  -- One membership test per rendered block: hash the supplied paths once.
  let changedIds : Std.HashSet String := ({} : Std.HashSet String).insertMany options.changedIds
  let rootPart ← renderPart styles renderers fingerprint changedIds options.focus options.debug options.idPrefix rootIdentity 1 input
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.className (chromeClass styles options.chrome)
  applyAttributes props options.attributes
  if options.debug then
    Js.Object.set props styles.strings.keys.dataVersoChangedBlockCount (← JsValue.ofString (toString changedIds.size))
    Js.Object.set props styles.strings.keys.dataVersoFocusBlock (← JsValue.ofString (options.focus.getD ""))
  return ← jsx%{<article @props={props}>{stylesheet styles}{pure rootPart}</article>}

/-- Render a standalone array of blocks (e.g. a declaration docstring or popup
body) without a synthetic `Doc.Part` wrapper. Defaults to `.bare` chrome so
embedded snippets inherit their host surface. -/
def renderBlocks (styles : Styles) (blocks : Array (Doc.Block g))
    (options : Options g := { chrome := .bare })
    (renderers : Renderers g := {}) : ReactM (Lean.Vir.Js Node) := do
  let fingerprint := options.fingerprint?.getD renderers.fingerprint
  let changedIds : Std.HashSet String := ({} : Std.HashSet String).insertMany options.changedIds
  let nodes ← renderBlock.renderBlockArray styles renderers fingerprint changedIds options.focus
    options.debug options.idPrefix rootIdentity.semanticKey rootIdentity.debugPath blocks
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.className (chromeClass styles options.chrome)
  applyAttributes props options.attributes
  if options.debug then
    Js.Object.set props styles.strings.keys.dataVersoChangedBlockCount (← JsValue.ofString (toString changedIds.size))
    Js.Object.set props styles.strings.keys.dataVersoFocusBlock (← JsValue.ofString (options.focus.getD ""))
  return ← jsx%{<div @props={props}>{stylesheet styles}{Js.Array.ofArray nodes}</div>}

/-- Render a standalone array of inlines as phrasing content (`<span>`), valid
inside paragraphs, headings, or popup titles. -/
def renderInlines (styles : Styles) (inlines : Array (Doc.Inline g))
    (options : Options g := { chrome := .bare })
    (renderers : Renderers g := {}) : ReactM (Lean.Vir.Js Node) := do
  let nodes ← renderInlineList styles renderers options.debug options.idPrefix inlines
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.className styles.strings.values.inlineClass
  applyAttributes props options.attributes
  return ← jsx%{<span @props={props}>{stylesheet styles}{Js.Array.ofArray nodes}</span>}

end VersoCast.Renderer
