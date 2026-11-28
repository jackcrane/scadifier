# Vendored Tree-sitter sources

Both are compiled statically into the app. Nothing is fetched at build time.

| Component | Source | Pinned at |
| --- | --- | --- |
| Tree-sitter runtime (`lib/`) | https://github.com/tree-sitter/tree-sitter | `v0.26.9` (`7f534862c3ec939c3a6ee147f7600ef5c1bf900f`) |
| OpenSCAD grammar | https://github.com/openscad/tree-sitter-openscad | `27329e1905a346131d6beb6e2a32fed8cd7e2816` |

Both are MIT licensed; see the `LICENSE` file beside each.

## Local grammar patches

Found by comparing the grammar with OpenSCAD 2026.11.27. See
`openscad-grammar.patch`; each is worth contributing upstream.

- Bitwise operators `|`, `&`, `<<`, `>>` and unary `~`, with the compiler's
  precedence (`||` < `&&` < `==` < `<` < `|` < `&` < shifts < `+` < `*`).
- Hexadecimal integers such as `0x1F`.
- Identifiers that start with a digit, such as `8bit_polyfont` (deprecated in
  OpenSCAD but accepted, and used by MCAD). Names whose first letter after the
  digits is `e`, `E`, `x` or `X` are still not recognized.

The upstream highlight query is copied to
`Scadifier/Resources/Queries/openscad-highlights.scm` unmodified. Additions live
in `HighlightQuery.swift`.

## Updating

1. Copy `grammar.js` from the new upstream commit and apply
   `git apply openscad-grammar.patch`.
2. Add the corpus case from the patch, then run `tree-sitter generate` and
   `tree-sitter test` (CLI 0.26.9).
3. Copy `src/parser.c`, `src/grammar.json`, `src/node-types.json` and `src/tree_sitter/`.
4. Run `make test`.
