# SubVerso - Verso's Library for Subprocesses

SubVerso turns Lean source into highlighted commands with hover text and proof
states. [Verso](https://github.com/leanprover/verso) can use that output even
when the source and the document build with different versions of Lean.

This fork of [leanprover/subverso](https://github.com/leanprover/subverso)
adds [declaration lookup](#declaration-sources), searches all source roots
and supports native plugins during extraction. The default branch,
`release/verso-v4.36.0`, builds with Lean 4.36.0.

## Try declaration lookup

From the root of this checkout, extract the module that locates source files
and print the implementation of `findModuleSource?` from its highlighted JSON.

```sh
lake build SubVerso.Module.Decl +SubVerso.Module.Source:highlighted
lake env lean --stdin <<'LEAN'
import SubVerso.Module.Decl
open Lean SubVerso.Module

#eval show IO Unit from do
  let path := ".lake/build/highlighted/SubVerso/Module/Source.json"
  let json ← IO.ofExcept <| Json.parse (← IO.FS.readFile path)
  let mod ← IO.ofExcept <| SubVerso.Module.Module.fromJson? json
  let some src := mod.findDecl? `SubVerso.Module.findModuleSource?
    | throw <| IO.userError "Missing declaration"
  IO.println src.code.toString
LEAN
```

## Using this fork

In a project on Lean 4.36.0, add this dependency to `lakefile.lean`.
Pin a commit in your Lake manifest for reproducible builds.

```
require subverso from git "https://github.com/eric-vergo/subverso"@"release/verso-v4.36.0"
```

**Changes compared with upstream:**

- `Module.findDecl?` looks up a declaration's highlighted source by name in
  extracted module data (see [Declaration Sources](#declaration-sources)).
  `Module.declSourceAt?` returns `none` past the module's last item instead of
  using an unchecked array access. `Module.declIndex` indexes a module's
  defined names once, so that repeated lookups by name with
  `DeclIndex.findDecl?` do not scan the module's items; a lookup that falls
  back to a source position still scans them.
- `subverso-extract-mod` finds a module's source in any root of the search
  path. This matters when multiple roots contain a directory with the same
  name, for example in nested packages on a case-insensitive file system.
- The `highlighted` facet can elaborate modules that run native code from
  the plugins and dynamic libraries in their Lake setup, for example through
  `@[extern]` declarations of a library with `precompileModules`. With Lake
  4.33 and later, the facet runs a copy of `subverso-extract-mod` that is
  linked against Lean's shared library, as `lean` is, and passes it the new
  option `--load-plugins`, which loads the setup's plugins and dynamic
  libraries before the imports.

For Lean 4.35, use `release/verso-v4.35.0`. The version and branch policies
below describe the upstream project. The extraction examples and declaration
lookup describe this fork.

## Upstream README

SubVerso is a support library that allows a
[Verso](https://github.com/leanprover/verso) document to describe Lean
code written in multiple versions of Lean. Verso itself may be tied to
new Lean versions, because it makes use of new compiler features. This
library will maintain broader compatibility with various Lean versions.

## Versions and Compatibility

SubVerso's CI currently validates it on every Lean release since
4.0.0, along with whatever version or snapshot is currently targeted
by Verso itself.

There should be no expectations of compatibility between different
versions of SubVerso, however - the specifics of its data formats is
an implementation detail, not a public API. Please use SubVerso itself
to read and write the data.

## Module System

The code in `main` uses the Lean module system. For compatibility with
older Lean versions, a "demodulized" version of the code is generated
on each commit to `main`. This is force-pushed to the `no-modules`
branch. The "demodulized" version has been rewritten by the script
`demodulize.py`. Additionally, the no-module code generated from commit
`abc123def456` on `main` is tagged with `no-modules/abc123def456` for posterity.

Versions of Lean prior to `4.25.0` or `nightly-2025-10-07` should use
the `no-modules` branch.

Projects which coordinate two Lean versions across the "module gap"
can still check that the SubVerso versions are the same in CI. The
file `.source-commit` in the `no-modules` branch contains the commit
hash of `main` that it was generated from.

## Features

### Code Examples

Presently, SubVerso supports the extraction of highlighting
information from code. There may be a many-to-many relationship
between Lean modules and documents that describe them. In these cases,
marking the code to be shown in the text with anchors in ordinary Lean
modules can be useful.

This feature may also be useful for other applications that require
careful presentation of Lean code.

To use this feature, first add a dependency on `subverso` to your
Lakefile:

```
require subverso from git "git@github.com:leanprover/subverso.git"
```

Examples are named in _anchors_, which are created using
specially-formatted comments. An anchor `A` is delimeted by:
```lean
-- ANCHOR: A
```
and:
```lean
-- ANCHOR_END: A
```

Within a Lean source file, anchor names should be unique. Anchors may
overlap arbitrarily.

Within an anchor, a proof state may be named `X` using the
`PROOF_STATE X` comment, which points at the source position of the
state using a `^`. Here, the proof state `after_intro` is the one
active around the `r`:

```lean
example : ∀n, n * (2 + 2) = n * 4 := by
  -- ANCHOR: proof
  intro n
  -- ^ PROOF_STATE: after_intro
  grind
  -- ANCHOR_END: proof
```

### Module Extraction

SubVerso can be used to extract a representation of a module's code
together with metadata. Run:

```
$ subverso-extract-mod MODNAME OUT.json
```

to extract metadata about module `MODNAME` into `OUT.json` (without
`OUT.json`, the JSON is written to standard output). The resulting JSON
file contains an object with two keys:
 * `items` - an array of objects. Lean modules are sequences of
   commands, and each object represents one of them.
 * `data` - a table of the highlighted code, tokens, messages and proof
   states that the items share.

Each object in `items` has the following keys:
 * `kind` - the syntax kind of the command
 * `defines` - names defined by the command (useful e.g. for automatic hyperlink insertion in rendered HTML)
 * `range` - the command's start and end positions, or `null`
 * `code` - a key into the `data` table for the highlighted code,
   including proof states. It can only be decoded together with that
   table.

Read the whole file with the `FromJson` instance of
`SubVerso.Module.Module` (`Module.fromJson?`), which resolves each
item's `code` into a `Highlighted` value.

The `highlighted` facet for a package, library, or module builds
highlighted sources. It runs `subverso-extract-mod` on each module and
writes the results to `.lake/build/highlighted`.

#### Declaration Sources

`SubVerso.Module.Decl` looks up a declaration's highlighted source by name in
extracted module data. Given a `Module` (for example, read using its
`FromJson` instance), `Module.findDecl? mod name` returns the command that
defines `name`. The result is a `DeclSource` holding the command's highlighted
code (including hovers), its source range and command kind, and the other names
that the command defines:

 * Declarations named in the source are found through the commands'
   `defines`. This includes declarations in namespaces and sections,
   structure fields, constructors, `where` auxiliaries, and every
   declaration of a `mutual` block (each maps to the whole block).
   Private names are compared by their user-facing names.
 * Names that do not occur in the source, such as anonymous instances and
   instances created by `deriving`, are found by position when one is
   provided: `Module.findDecl? mod name (some pos)`, where `pos` is the
   declaration's position in the module, such as the `range.pos` that
   `Lean.findDeclarationRanges?` reports. A command includes its start
   and excludes its end. When two commands touch, the shared position
   belongs to the second. Lean positions count lines from one and Unicode
   characters from zero. Use the decoded positions, as the JSON columns
   start at one.
 * Other auxiliary declarations whose names extend a defined name, such as
   `Point.mk`, `Point.rec` or the equation lemma `f.eq_1`, map to the command
   that defines the nearest enclosing name. The `owner?` field reports the name
   that was matched.

Each call of `Module.findDecl?` scans the module's items. To look up many
declarations in one module, build an index once with `Module.declIndex mod` and
call `DeclIndex.findDecl?` on it, which returns the same results and looks up
names in the index; a lookup that falls back to a source position still scans
the items for the one that contains it.

### Helper Process

SubVerso can also be used as a helper for other tools that need to be
more interactive than module extraction, and yet still cross Lean
version boundaries. Verso uses this feature to attempt to highlight
code samples in Markdown module docstrings when using its "literate
Lean" blog post feature.

To start up the helper, run `subverso-helper`. It communicates with a
protocol reminiscent of JSON-RPC, but this is an implementation
detail - it should be used via the API in `SubVerso.Helper`. It can
presently be used to elaborate and highlight terms in the context of a
module.
 
