/- Copyright (c) 2026 Lean FRO LLC. Released under Apache 2.0 license. -/
module

import VersoCast.Markdown
meta import VersoCast.Markdown

namespace VersoCastTests.Markdown
open Verso.Doc

private def parse := VersoCast.Markdown.parseBlocks (g := Genre.none)

private def agrees (source : String) (expected : Array (Block Genre.none)) : Bool :=
  (parse source).toOption == some expected

#guard agrees "" #[]
#guard agrees "Returns **all** *values* of `xs`." #[
  .para #[.text "Returns ", .bold #[.text "all"], .text " ", .emph #[.text "values"],
    .text " of ", .code "xs", .text "."]]

-- Headings are relative to the enclosing heading, even when levels are skipped.
#guard agrees "Examples\n========\n\n#### Lists\n\n# Next" #[
  .para #[.bold #[.text "Examples"]], .para #[.emph #[.text "Lists"]], .para #[.bold #[.text "Next"]]]
#guard agrees "> 3. a\n> 4. b\n>    - c" #[
  .blockquote #[.ol 3 #[.mk #[.para #[.text "a"]],
    .mk #[.para #[.text "b"], .ul #[.mk #[.para #[.text "c"]]]]]]]

#guard agrees "```lean\n#eval do\n  pure 42\n```\n\n    $x$" #[
  .code "#eval do\n  pure 42\n", .code "$x$\n"]
#guard agrees "~~~lean\n~~~\n\n~~~\na\n\nb\n~~~" #[.code "", .code "a\n\nb\n"]
#guard agrees "` a  b\nc `" #[.para #[.code "a  b c"]]
#guard agrees "$α$ and $$f(x)$$" #[
  .para #[.math .inline "α", .text " and ", .math .display "f(x)"]]
#guard agrees "A &amp; B\\*\nC  \nD" #[
  .para #[.text "A ", .text "&", .text " B", .text "*", .text "\n", .text "C",
    .linebreak "\n", .text "D"]]

-- Forward references produce links without emitting the definition as another block.
#guard agrees "[Lean][site]\n\n[site]: https://lean-lang.org" #[
  .para #[.link #[.text "Lean"] "https://lean-lang.org"]]
#guard agrees "[Lean][]\n\n[lean]: /a?x=1&amp;y=2" #[
  .para #[.link #[.text "Lean"] "/a?x=1&y=2"]]
#guard agrees "[site]: https://lean-lang.org" #[]
#guard agrees "[host](custom:page)" #[.para #[.link #[.text "host"] "custom:page"]]
#guard agrees "[**local**](#sec) <a@b.org>" #[
  .para #[.link #[.bold #[.text "local"]] "#sec", .text " ", .link #[.text "a@b.org"] "mailto:a@b.org"]]

-- Leave the entire original string available for the caller's fallback.
#guard ["<div>html</div>", "text <b>html</b>", "> ![image](file.png)", "a\n\n---\n\nb"].all
  fun text => (parse text).toOption.isNone
end VersoCastTests.Markdown
