# blood-ts-mode

Emacs major mode for the [Blood](https://github.com/anomalyco/blood) programming language, built on
the [tree-sitter grammar](https://github.com/anomalyco/tree-sitter-blood) of Blood.

Features: syntax highlighting (all four font-lock levels), indentation, `imenu` (functions, structs,
enums, traits, tests), `beginning-of-defun`/`end-of-defun`, and the language server through Eglot
(`blood lsp`).

Unofficial: not affiliated with the Blood project.

## Requirements

- Emacs 29.1 or newer built with tree-sitter support.
- The Blood tree-sitter grammar compiled for the tree-sitter ABI of your Emacs.

The grammar repository publishes the parser generated for ABI 15. An Emacs linked with an older
`libtree-sitter` (for example 0.22, ABI 14) cannot load it, and simply patching the version number
breaks parsing. Generate the parser for your own ABI with the `tree-sitter` command line tool
(version 0.22 or newer, `tree-sitter generate --abi N`); the command below does it for you.

## Install

```elisp
(add-to-list 'load-path "/path/to/blood-ts-mode")
(require 'blood-ts-mode)
```

Then build the grammar once (needs `git`, `tree-sitter` and a C compiler):

```
M-x blood-ts-mode-install-grammar
```

The library goes to `~/.emacs.d/tree-sitter/`. `.blood` files then open in `blood-ts-mode`.

## Eglot

`eglot` uses `blood lsp` automatically for `blood-ts-mode`. Per the Blood documentation it reports
errors while you type and answers hover, go to definition, symbols and folding; completion, rename
and find references are not available yet.

## Customization

- `blood-ts-mode-indent-offset` (default 4).
- `blood-ts-mode-grammar-url`: repository with the grammar.

## License

MIT, see `LICENSE`.
