;;; blood-ts-mode.el --- Major mode for the Blood language using tree-sitter  -*- lexical-binding: t; -*-

;; Copyright (c) 2026 Eugine Kosenko

;; Author: Eugine Kosenko
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: languages, tree-sitter
;; License: MIT

;;; Commentary:

;; Major mode for the Blood programming language (https://github.com/anomalyco/blood)
;; built on the tree-sitter grammar anomalyco/tree-sitter-blood.  It gives
;; highlighting, indentation, imenu and `blood lsp' through Eglot.
;;
;; The published grammar sources are generated for tree-sitter ABI 15.  Emacs
;; linked with an older libtree-sitter needs the parser generated for its own
;; ABI, so run `M-x blood-ts-mode-install-grammar', which does that with the
;; `tree-sitter' command line tool.

;;; Code:

(require 'treesit)
(require 'rx)

(declare-function treesit-parser-create "treesit.c")
(declare-function treesit-node-type "treesit.c")
(declare-function treesit-node-text "treesit.c")
(declare-function treesit-node-child-by-field-name "treesit.c")
(declare-function treesit-library-abi-version "treesit.c")

(defgroup blood-ts-mode nil
  "Major mode for Blood using tree-sitter."
  :group 'languages
  :prefix "blood-ts-mode-")

(defcustom blood-ts-mode-indent-offset 4
  "Number of spaces for each indentation step in `blood-ts-mode'."
  :type 'integer
  :safe #'integerp)

(defcustom blood-ts-mode-grammar-url "https://github.com/anomalyco/tree-sitter-blood"
  "Repository with the tree-sitter grammar of Blood."
  :type 'string)

(defvar blood-ts-mode--keywords
  '("namespace" "struct" "enum" "const" "test" "prop" "trait" "impl" "type"
    "service" "shareable" "extern" "default" "layer" "bundle" "linear" "dyn"
    "requires" "ensures" "needs" "fails" "where" "let" "mut" "move" "view"
    "is" "in" "from" "catch" "provide" "defer" "errdefer" "fn"
    "if" "else" "match" "loop" "while" "for" "continue" "return" "break"
    "try" "assert" "fail" "scope" "fork" "all" "race" "race_ok" "with_timeout")
  "Keywords of Blood, as anonymous nodes of the grammar.")

(defvar blood-ts-mode--operators
  '("+" "-" "*" "/" "%" "&" "|" "^" "!" "~" ".." "..=" "..." "->" "=>" "=="
    "!=" "<=" ">=" "<<" ">>" "&&" "||" "??" "+=" "-=" "*=" "/=" "%=" "&="
    "|=" "^=" "<<=" ">>=" "=" "<" ">" "?")
  "Operators of Blood.")

(defvar blood-ts-mode--font-lock-settings
  (treesit-font-lock-rules
   :language 'blood
   :feature 'comment
   '((line_comment) @font-lock-comment-face
     (shebang) @font-lock-comment-face
     (doc_comment) @font-lock-doc-face)

   :language 'blood
   :feature 'string
   '([(string) (raw_string) (block_string) (bytes_string) (c_string) (char)]
     @font-lock-string-face
     [(escape_sequence) (string_dollar)] @font-lock-escape-face
     (interpolation_name) @font-lock-variable-use-face)

   :language 'blood
   :feature 'keyword
   `([,@blood-ts-mode--keywords] @font-lock-keyword-face
     (visibility) @font-lock-keyword-face
     (quote_open) @font-lock-keyword-face)

   :language 'blood
   :feature 'constant
   '((boolean) @font-lock-constant-face
     (variant name: [(identifier) (raw_identifier)] @font-lock-constant-face)
     (implicit_variant) @font-lock-constant-face)

   :language 'blood
   :feature 'number
   '((number) @font-lock-number-face)

   :language 'blood
   :feature 'attribute
   '((attribute) @font-lock-preprocessor-face
     (pin) @font-lock-preprocessor-face)

   :language 'blood
   :feature 'type
   '((type_path) @font-lock-type-face
     (type_parameter name: [(identifier) (raw_identifier)] @font-lock-type-face)
     (scalar_type) @font-lock-type-face
     (self_type) @font-lock-type-face
     (struct_item name: (identifier) @font-lock-type-face)
     (enum_item name: (identifier) @font-lock-type-face)
     (trait_item name: (identifier) @font-lock-type-face)
     (type_item name: (identifier) @font-lock-type-face)
     (manifest_item ["Package" "Workspace"] @font-lock-type-face))

   :language 'blood
   :feature 'definition
   '((fn_item name: [(identifier) (raw_identifier)] @font-lock-function-name-face)
     (parameter name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (closure_parameter name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (block_params name: [(identifier) (raw_identifier)] @font-lock-variable-name-face))

   :language 'blood
   :feature 'function
   '((call_expr
      function: (primary (path (path_segment (identifier) @font-lock-function-call-face))))
     (call_expr
      function: (member_expr property: (identifier) @font-lock-function-call-face))
     (generic_call_expr
      function: (primary (path (path_segment (identifier) @font-lock-function-call-face))))
     (generic_call_expr
      function: (member_expr property: (identifier) @font-lock-function-call-face))
     (construct_expr
      (path (path_segment (identifier) @font-lock-type-face))))

   :language 'blood
   :feature 'property
   '((member_expr property: [(identifier) (raw_identifier)] @font-lock-property-use-face)
     (field name: [(identifier) (raw_identifier)] @font-lock-property-name-face)
     (field_initializer name: [(identifier) (raw_identifier)] @font-lock-property-name-face))

   :language 'blood
   :feature 'variable
   '((self) @font-lock-builtin-face
     (raw_identifier) @font-lock-variable-use-face)

   :language 'blood
   :feature 'operator
   `([,@blood-ts-mode--operators] @font-lock-operator-face)

   :language 'blood
   :feature 'bracket
   '(["(" ")" "[" "]" "{" "}"] @font-lock-bracket-face)

   :language 'blood
   :feature 'delimiter
   '(["," ";" ":" "::" "."] @font-lock-delimiter-face))
  "Font-lock settings of `blood-ts-mode'.")

(defvar blood-ts-mode--indent-rules
  `((blood
     ((parent-is "source_file") column-0 0)
     ((node-is "}") parent-bol 0)
     ((node-is ")") parent-bol 0)
     ((node-is "]") parent-bol 0)
     ((parent-is "block") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "parameters") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "type_parameters") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "type_arguments") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "list_expr") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "match_expr") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "struct_item") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "enum_item") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "variant") parent-bol blood-ts-mode-indent-offset)
     ((parent-is "match_arm") parent-bol blood-ts-mode-indent-offset)
     (no-node parent-bol 0)))
  "Indentation rules of `blood-ts-mode'.")

(defun blood-ts-mode--defun-name (node)
  "Name of the definition NODE, or nil."
  (pcase (treesit-node-type node)
    ((or "fn_item" "struct_item" "enum_item" "trait_item" "type_item"
         "const_item" "service_item" "layer_item" "bundle_item")
     (treesit-node-text (treesit-node-child-by-field-name node "name") t))
    ("test_item" (treesit-node-text (treesit-node-child-by-field-name node "name") t))))

;;;###autoload
(defun blood-ts-mode-install-grammar ()
  "Build the Blood tree-sitter grammar for the ABI of this Emacs.
Needs git, the `tree-sitter' command line tool and a C compiler.  The library
goes to the user's `tree-sitter' directory of `user-emacs-directory'."
  (interactive)
  (unless (executable-find "tree-sitter")
    (user-error "The `tree-sitter' command line tool is not installed"))
  (let* ((abi (treesit-library-abi-version))
         (work (make-temp-file "blood-grammar" t))
         (out (expand-file-name "tree-sitter" user-emacs-directory))
         (dir (expand-file-name "grammar" work))
         (cc (or (executable-find "cc") (executable-find "gcc")
                 (user-error "No C compiler found"))))
    (make-directory out t)
    (dolist (cmd `(("git" "clone" "--depth" "1" ,blood-ts-mode-grammar-url ,dir)
                   ("tree-sitter" "generate" "--abi" ,(number-to-string abi))))
      (let ((default-directory (if (equal (car cmd) "git") work dir)))
        (unless (zerop (apply #'call-process (car cmd) nil "*blood-grammar*" t (cdr cmd)))
          (pop-to-buffer "*blood-grammar*")
          (error "Command failed: %s" (car cmd)))))
    (let ((default-directory dir))
      (unless (zerop (call-process cc nil "*blood-grammar*" t
                                   "-fPIC" "-shared" "-O2" "-Isrc"
                                   "src/parser.c" "src/scanner.c"
                                   "-o" (expand-file-name
                                         (concat "libtree-sitter-blood" module-file-suffix) out)))
        (pop-to-buffer "*blood-grammar*")
        (error "Compilation failed")))
    (message "Blood grammar (ABI %d) installed in %s" abi out)))

;;;###autoload
(define-derived-mode blood-ts-mode prog-mode "Blood"
  "Major mode for editing Blood, powered by tree-sitter."
  (unless (treesit-ready-p 'blood)
    (error "Tree-sitter grammar for Blood is unavailable; run `blood-ts-mode-install-grammar'"))
  (treesit-parser-create 'blood)
  (setq-local comment-start "// ")
  (setq-local comment-end "")
  (setq-local comment-start-skip (rx "//" (* "/") (* (syntax whitespace))))
  (setq-local indent-tabs-mode nil)
  (setq-local treesit-font-lock-settings blood-ts-mode--font-lock-settings)
  (setq-local treesit-font-lock-feature-list
              '((comment definition)
                (keyword string type constant number)
                (attribute function property variable)
                (operator bracket delimiter)))
  (setq-local treesit-simple-indent-rules blood-ts-mode--indent-rules)
  (setq-local treesit-defun-type-regexp
              (rx (or "fn_item" "struct_item" "enum_item" "trait_item" "type_item"
                      "service_item" "layer_item" "bundle_item" "test_item")))
  (setq-local treesit-defun-name-function #'blood-ts-mode--defun-name)
  (setq-local treesit-simple-imenu-settings
              '(("Function" "\\`fn_item\\'" nil nil)
                ("Struct" "\\`struct_item\\'" nil nil)
                ("Enum" "\\`enum_item\\'" nil nil)
                ("Trait" "\\`trait_item\\'" nil nil)
                ("Test" "\\`test_item\\'" nil nil)))
  (treesit-major-mode-setup))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.blood\\'" . blood-ts-mode))

(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs '(blood-ts-mode . ("blood" "lsp"))))

(provide 'blood-ts-mode)

;;; blood-ts-mode.el ends here
