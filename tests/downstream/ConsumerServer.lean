module
public import VersoCast.RenderPath
public import VersoCast.Fingerprint
public import VersoCast.Markdown
public import VersoCast.SourceMap
public import VersoCast.Debug.Types
public import VersoCast.Renderer.Style.Sheet
public import VersoCast.Manual.Preview.Changes
public import VersoCast.Manual.Codec
public meta import VersoCast.SourceMap.Concrete
public meta import VersoCast.Manual.Preview.Server

-- Regression gate for downstream packages with `precompileModules := true`:
-- importing pure-native server/data modules must link cleanly into a native
-- shared library without pulling in browser-VIR externs or `Vir.Infoview`.
public section
open VersoCast

def ConsumerServer.sheetNonEmpty : Bool :=
  !Renderer.Style.sheet.isEmpty

def ConsumerServer.markdownSize (source : String) : Except String Nat :=
  Array.size <$> Markdown.parseBlocks (g := Verso.Doc.Genre.none) source

def ConsumerServer.rootPath : String :=
  RenderPath.heading RenderPath.root

def ConsumerServer.encodeEmpty : String :=
  Manual.Codec.encodeDocument (.mk #[] "" none #[] #[])

def ConsumerServer.emptyReport : Debug.Report := {}

def ConsumerServer.emptyMap : SourceMap := {}

public meta section
open Lean.Server VersoCast.Manual.Preview.Server

def ConsumerServer.inspectTitle (page : Page) : RequestM String := do
  requireMatchingVersion page
  pure page.document.titleString
