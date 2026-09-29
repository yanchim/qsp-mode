;;; qsp-mode-test.el --- Tests for qsp-mode -*- lexical-binding: t; -*-

(require 'ert)
(require 'imenu)
(require 'qsp-mode)

(ert-deftest qsp-mode-selects-source-files ()
  (with-temp-buffer
    (setq buffer-file-name "/tmp/example.qsrc")
    (set-auto-mode)
    (should (eq major-mode 'qsp-mode)))
  (with-temp-buffer
    (setq buffer-file-name "/tmp/example.qsps")
    (set-auto-mode)
    (should (eq major-mode 'qsp-mode))))

(ert-deftest qsp-mode-distinguishes-comments-from-inequality ()
  (with-temp-buffer
    (insert "if value ! 0: & !! explanation\n!! full line\n")
    (qsp-mode)
    (syntax-propertize (point-max))
    (goto-char (point-min))
    (search-forward "! 0")
    (should-not (nth 4 (syntax-ppss (1- (point)))))
    (search-forward "!! explanation")
    (should (nth 4 (syntax-ppss (1- (point)))))
    (forward-line 1)
    (should (nth 4 (syntax-ppss (+ (line-beginning-position) 3))))))

(ert-deftest qsp-mode-keeps-bang-inside-string ()
  (with-temp-buffer
    (insert "*pl 'A & !! B' & !! real comment\n")
    (qsp-mode)
    (syntax-propertize (point-max))
    (goto-char (point-min))
    (search-forward "!! B")
    (should (nth 3 (syntax-ppss (1- (point)))))
    (should-not (nth 4 (syntax-ppss (1- (point)))))
    (search-forward "!! real")
    (should (nth 4 (syntax-ppss (1- (point)))))))

(ert-deftest qsp-mode-keeps-bang-inside-brace-string ()
  (with-temp-buffer
    (insert "*pl {A & !! B}\n*pl 'still code'\n")
    (qsp-mode)
    (syntax-propertize (point-max))
    (goto-char (point-min))
    (search-forward "!! B")
    (should-not (nth 4 (syntax-ppss (1- (point)))))
    (forward-line 1)
    (should-not (nth 4 (syntax-ppss (point))))))

(ert-deftest qsp-mode-recognizes-compact-location ()
  (with-temp-buffer
    (insert "#Compact\n")
    (qsp-mode)
    (let ((entry (cadr (assoc "Location" (imenu--make-index-alist)))))
      (should (equal (car entry) "Compact"))
      (should (= (marker-position (cdr entry)) 1)))))

(ert-deftest qsp-mode-indexes-argument-dispatches ()
  (with-temp-buffer
    (insert "#metro_incidental\n"
            "if $ARGS[0] = 'events':\n"
            "elseif $args[0] = \"event1\":\n"
            "if $ARGS[0] = 'it''s here':\n"
            "if $ARGS[0] = 'inline': *pl 'text':\n"
            "if $ARGS[1] = 'staytoend':\n"
            "elseif $ARGS[2] = 'good':\n"
            "if $ARGS[12] = 'later':\n"
            "if $ARGS[0] ! 'other':\n"
            "if ARGS[1] = 2:\n"
            "if hour = 10:\n")
    (qsp-mode)
    (let* ((index (imenu--make-index-alist))
           (locations (cdr (assoc "Location" index)))
           (dispatches (cdr (assoc "Arguments" index))))
      (should (equal (mapcar #'car locations) '("metro_incidental")))
      (should (equal (mapcar #'car dispatches)
                     '("$ARGS[0] = 'events'"
                       "$args[0] = \"event1\""
                       "$ARGS[0] = 'it''s here'"
                       "$ARGS[0] = 'inline'"
                       "$ARGS[1] = 'staytoend'"
                       "$ARGS[2] = 'good'"
                       "$ARGS[12] = 'later'")))
      (should (= (line-number-at-pos (cdr (cadr dispatches))) 3)))))

(ert-deftest qsp-mode-indents-multiline-blocks ()
  (with-temp-buffer
    (insert "if value ! 0:\n*pl 'yes'\nelse:\n*pl 'no'\nend\n")
    (qsp-mode)
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string)
                   "if value ! 0:\n    *pl 'yes'\nelse:\n    *pl 'no'\nend\n"))))

(ert-deftest qsp-mode-keeps-single-line-if-flat ()
  (with-temp-buffer
    (insert "if value = 0: *pl 'zero'\n*pl 'next'\n")
    (qsp-mode)
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string) "if value = 0: *pl 'zero'\n*pl 'next'\n"))))

(ert-deftest qsp-mode-keeps-location-at-column-zero ()
  (with-temp-buffer
    (insert "if value:\n*pl 'yes'\n#Next\n*pl 'next'\n")
    (qsp-mode)
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string)
                   "if value:\n    *pl 'yes'\n#Next\n*pl 'next'\n"))))

;;; qsp-mode-test.el ends here
