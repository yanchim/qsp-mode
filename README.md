# qsp-mode

A small GNU Emacs major mode for Quest Soft Player source files (`.qsrc` and `.qsps`). It uses Font Lock and does not require Tree-sitter.

## Features

- Automatic mode selection for `.qsrc` and `.qsps`
- Highlighting for locations, labels, strings, comments, variables, commands, functions, and numbers
- Basic indentation for multiline `if`, `elseif`, `else`, and `act` blocks
- Location and argument dispatch navigation through Imenu; location navigation through Outline
- On a line such as `if $ARGS[0] = 'start':` inside `# mirror`, press `C-c C-w` (`M-x qsp-copy-call`) to copy `gt 'mirror', 'start'` for the player console. For `$ARGS[1]` and above, it prompts for each preceding QSP expression.
- Follow a literal `GT`, `GOTO`, `XGT`, `XGOTO`, `GS`, or `GOSUB` call with `M-.`. Use `M-,` to return.
- `!!` line comments through Emacs comment commands

The mode treats `!` as a comment starter only at the beginning of a line or after `&`. In expressions such as `value ! 0`, it remains an operator. Indentation and highlighting are intentionally approximate; QSP also allows embedded HTML and dynamic code.

## Install

Clone this repository, then add its directory to your Emacs configuration:

```sh
git clone https://github.com/yanchim/qsp-mode.git ~/repos/qsp-mode
```

```elisp
(add-to-list 'load-path (expand-file-name "~/repos/qsp-mode"))
(require 'qsp-mode)
```

Customize `qsp-indent-offset` to change the default four-space indentation.

On `gt 'mirror', 'start'`, jump to the matching `$ARGS[0]` string branch in `# mirror`, or to the location header if no such branch exists. The search uses location declarations across source files under the nearest QSP project or Git root, with the current directory as a fallback. Runtime expressions and calls embedded in strings are outside the scope of this single-line lookup.

## Test

```sh
emacs -Q --batch -L . -l tests/qsp-mode-test.el -f ert-run-tests-batch-and-exit
```

Syntax categories and editor behavior were informed by the Girl Life project's VS Code QSP grammar.
