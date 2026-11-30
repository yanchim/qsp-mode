;;; qsp-mode.el --- Major mode for QSP source files -*- lexical-binding: t; -*-

;; Copyright (C) 2026 yanchi
;; SPDX-License-Identifier: MIT
;; Version: 0.1.0
;; Keywords: languages
;; Package-Requires: ((emacs "27.1"))

;;; Commentary:

;; Lightweight editing support for .qsrc and .qsps files.  QSP comments
;; begin with ! at the start of a line or after an ampersand; elsewhere !
;; can be an operator.  This mode deliberately does not require Tree-sitter.

;;; Code:

(require 'subr-x)
(require 'xref)

(defgroup qsp nil
  "Editing QSP source files."
  :group 'languages)

(defcustom qsp-indent-offset 4
  "Indentation width for QSP blocks."
  :type 'integer
  :safe #'integerp
  :group 'qsp)

(defvar qsp-mode-syntax-table
  (let ((table (make-syntax-table)))
    (modify-syntax-entry ?_ "w" table)
    (modify-syntax-entry ?' "\"" table)
    (modify-syntax-entry ?\" "\"" table)
    (modify-syntax-entry ?\n ">" table)
    table)
  "Syntax table for `qsp-mode'.")

(defconst qsp--control-words
  '("if" "elseif" "else" "end" "act" "exit" "jump" "goto" "gt"
    "xgt" "gosub" "gs" "dynamic" "dyneval" "let" "set" "local"))

(defconst qsp--command-words
  '("addobj" "delobj" "killobj" "modobj" "addqst" "openqst"
    "opengame" "savegame" "killqst" "msg" "menu" "input" "wait"
    "play" "close" "view" "showacts" "showobjs" "showstat"
    "showinput" "settimer" "refint" "killvar" "killall" "copyarr"
    "pl" "p" "nl" "clear" "clr" "cla" "cls" "cmdclear" "cmdclr"))

(defconst qsp--function-words
  '("func" "iif" "input" "arrsize" "arrpos" "countobj" "getobj"
    "obj" "no" "len" "mid" "instr" "replace" "trim" "lcase"
    "ucase" "str" "val" "isnum" "isplay" "min" "max" "rand"
    "rgb" "curloc" "selobj" "selact" "maintxt" "stattxt" "qspver"))

(defvar qsp-font-lock-keywords
  `(("^#[ \t]*\\(.+\\)$" (0 font-lock-function-name-face))
    ("^---[ \t]*.*$" . font-lock-function-name-face)
    ("^[ \t]*:\\([[:alpha:]_][[:alnum:]_]*\\)" (1 font-lock-constant-face))
    (,(regexp-opt qsp--control-words 'words) . font-lock-keyword-face)
    (,(regexp-opt qsp--command-words 'words) . font-lock-builtin-face)
    (,(regexp-opt qsp--function-words 'words) . font-lock-function-name-face)
    ("[$%][[:alpha:]_][[:alnum:]_.]*" . font-lock-variable-name-face)
    ("\\_<[0-9]+\\_>" . font-lock-constant-face))
  "Font Lock rules for `qsp-mode'.")

(defun qsp-syntax-propertize (start end)
  "Mark QSP comment starters between START and END."
  (let ((position (point-min))
        (quote-char nil)
        (brace-depth 0)
        (comment nil)
        (last-code nil))
    (while (< position end)
      (let ((char (char-after position)))
        (cond
         ((eq char ?\n)
          (setq comment nil last-code nil))
         (comment)
         (quote-char
          (when (eq char quote-char)
            (if (eq (char-after (1+ position)) quote-char)
                (setq position (1+ position))
              (setq quote-char nil last-code char))))
         ((memq char '(?' ?\"))
          (setq quote-char char last-code char))
         ((eq char ?{)
          (setq brace-depth (1+ brace-depth) last-code char))
         ((and (eq char ?}) (> brace-depth 0))
          (setq brace-depth (1- brace-depth) last-code char))
         ((and (eq char ?!) (= brace-depth 0)
               (or (null last-code) (eq last-code ?&)))
          (when (>= position start)
            (put-text-property position (1+ position)
                               'syntax-table (string-to-syntax "<")))
          (setq comment t))
         ((not (memq char '(?\s ?\t)))
          (setq last-code char)))
        (setq position (1+ position))))))

(defun qsp--previous-code-line ()
  "Move to the previous nonempty, noncomment code line."
  (let ((found nil))
    (while (and (not found) (= (forward-line -1) 0))
      (unless (or (looking-at-p "^[ \t]*$")
                  (looking-at-p "^[ \t]*!"))
        (setq found t)))
    found))

(defun qsp-indent-line ()
  "Indent the current line using nearby QSP block delimiters."
  (interactive)
  (let* ((offset (- (point) (line-beginning-position)))
         (current (string-trim-left (buffer-substring-no-properties
                                     (line-beginning-position) (line-end-position))))
         (base (save-excursion
                 (if (qsp--previous-code-line)
                     (let ((previous (string-trim-right
                                      (buffer-substring-no-properties
                                       (line-beginning-position) (line-end-position)))))
                       (+ (current-indentation)
                          (if (or (string-match-p
                                   "^[ \t]*\\(?:if\\|elseif\\|else\\|act\\)\\b.*:[ \t]*$"
                                   previous)
                                  (string-match-p "^[ \t]*else[ \t]*$" previous))
                              qsp-indent-offset 0)))
                   0)))
         (location (string-match-p "\\`\\(?:#\\|---\\)" current))
         (dedent (if (string-match-p
                      "\\`\\(?:end\\|else\\|elseif\\)\\b\\|\\`}" current)
                     qsp-indent-offset 0)))
    (indent-line-to (if location 0 (max 0 (- base dedent))))
    (when (> offset 0)
      (goto-char (+ (line-beginning-position) (max offset (current-indentation)))))))

(defconst qsp--literal "\\(?:'\\(?:''\\|[^'\n]\\)*'\\|\"\\(?:\"\"\\|[^\"\n]\\)*\"\\)")

(defun qsp--literal-value (literal)
  (unless (string-match-p "<<" literal)
    (let ((quote (substring literal 0 1)))
      (replace-regexp-in-string (concat quote quote) quote (substring literal 1 -1) t t))))

(defconst qsp--argument-branch-regexp
  (concat "^[ \t]*\\(?:if\\|elseif\\)[ \t]+\\$args[ \t]*\\[[ \t]*\\([0-9]+\\)[ \t]*\\]"
          "[ \t]*=[ \t]*\\(" qsp--literal "\\)[ \t]*:"))

(defun qsp--quote-string (value)
  (concat "'" (replace-regexp-in-string "'" "''" value t t) "'"))

(defun qsp--enclosing-location ()
  "Return the name declared by the current location."
  (save-excursion
    (unless (and (re-search-backward "^\\(?:#\\|---\\)" nil t)
                 (looking-at "#[ \t]*\\(.+\\)$"))
      (user-error "No enclosing QSP location"))
    (let ((name (string-trim (match-string-no-properties 1))))
      (when (or (string-empty-p name) (string-match-p "<<" name))
        (user-error "The location needs a literal name"))
      name)))

(defun qsp-copy-call ()
  "Copy a GT call for the literal $ARGS branch on the current line.
For a later argument, read each preceding argument as a QSP expression."
  (interactive)
  (save-excursion
    (beginning-of-line)
    (let ((case-fold-search t))
      (unless (looking-at qsp--argument-branch-regexp)
        (user-error "Place point on an if or elseif comparing $ARGS[n] to a literal string")))
    (let* ((index (string-to-number (match-string-no-properties 1)))
           (value (qsp--literal-value (match-string-no-properties 2)))
           (args (list (qsp--quote-string (qsp--enclosing-location)))))
      (unless value (user-error "The argument contains a runtime expression"))
      (dotimes (position index)
        (let ((expr (string-trim (read-string (format "QSP expression for ARGS[%d]: " position)
                                              nil nil "''"))))
          (when (string-empty-p expr) (user-error "Enter a QSP expression"))
          (push expr args)))
      (push (qsp--quote-string value) args)
      (let ((call (concat "gt " (string-join (nreverse args) ", ")))
            (select-enable-clipboard t))
        (kill-new call)
        (message "Copied %s" call)))))

(defun qsp--call-at-point ()
  "Return a static location call under point as (LOCATION . ARGUMENT)."
  (let ((pos (point)) (end (line-end-position)) (case-fold-search t))
    (save-excursion
      (beginning-of-line)
      (catch 'call
        (while (re-search-forward
                (concat "\\(?:^\\|[&:]\\)[ \t]*\\(gt\\|goto\\|xgt\\|xgoto\\|gs\\|gosub\\)\\_>"
                        "[ \t]*(?[ \t]*\\(" qsp--literal "\\)") end t)
          (let* ((start (match-beginning 1))
                 (location (qsp--literal-value (match-string-no-properties 2)))
                 (finish (point))
                 (state (save-excursion (syntax-ppss start)))
                 argument)
            (when (and location (not (nth 3 state)) (not (nth 4 state))
                       (looking-at-p "[ \t]*\\(?:[,&)]\\|$\\)"))
              (when (looking-at (concat "[ \t]*,[ \t]*\\(" qsp--literal "\\)"))
                (setq finish (match-end 1))
                (let ((literal (match-string-no-properties 1)))
                  (when (save-excursion (goto-char finish)
                                        (looking-at-p "[ \t]*\\(?:[,&)]\\|$\\)"))
                    (setq argument (qsp--literal-value literal)))))
              (when (<= start pos finish)
                (throw 'call (cons location argument))))))
        nil))))

(defun qsp--xref-root ()
  (or (locate-dominating-file
       default-directory
       (lambda (dir)
         (or (file-exists-p (expand-file-name ".git" dir))
             (directory-files dir nil "\\.qproj\\'" t))))
      default-directory))

(defun qsp--location-files (root name)
  "Find QSP files under ROOT that may declare NAME, including edited buffers."
  (let* ((default-directory (file-name-as-directory root))
         (extension "\\.\\(?:qsrc\\|qsps\\)\\'")
         (buffers (delq nil (mapcar
                             (lambda (buffer)
                               (let ((file (buffer-file-name buffer)))
                                 (and file (string-match-p extension file)
                                      (file-in-directory-p file root) file)))
                             (buffer-list))))
         (files
          (if (and (not (file-remote-p root)) (executable-find "rg"))
              (with-temp-buffer
                (let* ((quoted (replace-regexp-in-string
                                "[][{}().*+?$^|\\\\]" (lambda (c) (concat "\\" c)) name t t))
                       (status (process-file
                                "rg" nil t nil "--no-config" "-0li" "--iglob" "*.qsrc"
                                "--iglob" "*.qsps" "-e" (concat "^#[ \\t]*" quoted "[ \\t]*\\r?$") ".")))
                  (unless (memq status '(0 1)) (user-error "QSP source search failed: %s" (buffer-string)))
                  (mapcar #'expand-file-name (split-string (buffer-string) "\0" t))))
            (directory-files-recursively root extension))))
    (delete-dups (append buffers files))))

(defun qsp--location-definitions (file name argument)
  (let ((case-fold-search t) results)
    (save-excursion
      (save-restriction
        (widen)
        (goto-char (point-min))
        (while (re-search-forward (concat "^#[ \t]*" (regexp-quote name) "[ \t]*$") nil t)
          (let ((header (line-beginning-position)) branches)
            (forward-line 1)
            (let ((end (save-excursion
                         (if (re-search-forward "^\\(?:#\\|---\\)" nil t)
                             (line-beginning-position) (point-max)))))
              (when argument
                (while (re-search-forward qsp--argument-branch-regexp end t)
                  (when (and (zerop (string-to-number (match-string-no-properties 1)))
                             (equal argument (qsp--literal-value (match-string-no-properties 2))))
                    (push (line-beginning-position) branches))))
              (dolist (pos (or (nreverse branches) (list header)))
                (push (xref-make (if (= pos header) name (format "%s: %s" name argument))
                                 (xref-make-file-location file (line-number-at-pos pos) 0))
                      results))
              (goto-char end))))))
    (nreverse results)))

(defun qsp--xref-backend ()
  (when (qsp--call-at-point) 'qsp))

(cl-defmethod xref-backend-identifier-at-point ((_backend (eql qsp)))
  (when-let* ((call (qsp--call-at-point)))
    (propertize (if (cdr call) (format "%s, %s" (car call) (cdr call)) (car call))
                'qsp-call call)))

(cl-defmethod xref-backend-definitions ((_backend (eql qsp)) identifier)
  (let* ((call (or (get-text-property 0 'qsp-call identifier) (list identifier)))
         (name (car call)) result)
    (dolist (file (qsp--location-files (qsp--xref-root) name))
      (let ((buffer (find-buffer-visiting file)))
        (setq result
              (nconc result
                     (if buffer
                         (with-current-buffer buffer (qsp--location-definitions file name (cdr call)))
                       (with-temp-buffer
                         (insert-file-contents file)
                         (qsp--location-definitions file name (cdr call))))))))
    result))

(defvar qsp-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-w") #'qsp-copy-call)
    map)
  "Keymap for `qsp-mode'.")

;;;###autoload
(define-derived-mode qsp-mode prog-mode "QSP"
  "Major mode for QSP .qsrc and .qsps files."
  :syntax-table qsp-mode-syntax-table
  (add-hook 'xref-backend-functions #'qsp--xref-backend nil t)
  (setq-local font-lock-defaults '(qsp-font-lock-keywords nil t))
  (setq-local syntax-propertize-function #'qsp-syntax-propertize)
  (setq-local indent-line-function #'qsp-indent-line)
  (setq-local comment-start "!! ")
  (setq-local comment-start-skip "\\(?:^\\|&\\)[ \t]*!+[ \t]*")
  (setq-local comment-end "")
  (setq-local imenu-generic-expression
              '(("Location" "^#[ \t]*\\(.+\\)$" 1)
                ("Arguments"
                 "^[ \t]*\\(?:if\\|elseif\\)[ \t]+\\(\\$args\\[[ \t]*[0-9]+[ \t]*\\][ \t]*=[ \t]*\\(['\"]\\).+?\\2\\)[ \t]*:"
                 1)))
  (setq-local imenu-case-fold-search t)
  (setq-local outline-regexp "^#[ \t]*[^ \t]"))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.\\(qsrc\\|qsps\\)\\'" . qsp-mode))

(provide 'qsp-mode)
;;; qsp-mode.el ends here
