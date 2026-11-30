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

(ert-deftest qsp-mode-follows-location-calls-in-other-files ()
  (let* ((dir (make-temp-file "qsp-xref-" t))
         (default-directory dir)
         (file (expand-file-name "different name.qsps" dir)))
    (unwind-protect
        (progn
          (with-temp-file file
            (insert "# other\nif $args[0] = 'enter':\n# Hall\nif $args[1] = 'enter':\n"
                    "elseif $args[0] = 'enter':\n--- Hall ---\n"))
          (with-temp-buffer
            (insert "act 'Go': GT 'hall', 'enter' & gs 'hall', 'missing'\n"
                    "!! gt 'hall', 'enter'\n" "*p \"plain: gt 'hall'\"\n" "gt 'hall' + $suffix\n")
            (qsp-mode)
            (goto-char (point-min))
            (dolist (expected '(5 3))
              (search-forward "'hall'")
              (let* ((id (xref-backend-identifier-at-point 'qsp))
                     (hits (xref-backend-definitions 'qsp id))
                     (loc (xref-item-location (car hits))))
                (should (= 1 (length hits)))
                (should (file-equal-p file (xref-file-location-file loc)))
                (should (= expected (xref-file-location-line loc)))))
            (dotimes (_ 3)
              (search-forward "'hall'")
              (should-not (qsp--xref-backend)))))
      (delete-directory dir t))))

(ert-deftest qsp-mode-copies-event-calls-for-the-player ()
  (with-temp-buffer
    (insert "# First\n--- First ---\n# Baker's Hall\n"
            "if $ARGS[0] = \"it's ready\":\n"
            "elseif $args[2] = 'she''s here': *pl 'yes'\n"
            "if $args[0] = '<<dynamic>>':\n"
            "--- Baker's Hall ---\nif $args[0] = 'outside':\n")
    (qsp-mode)
    (goto-char (point-min))
    (forward-line 3)
    (let ((kill-ring nil) (interprogram-cut-function nil))
      (call-interactively (key-binding (kbd "C-c C-w")))
      (should (equal (car kill-ring) "gt 'Baker''s Hall', 'it''s ready'"))
      (forward-line 1)
      (let ((inputs '("42" "'kitchen'")))
        (cl-letf (((symbol-function 'read-string) (lambda (&rest _) (pop inputs))))
          (qsp-copy-call))
        (should-not inputs))
      (should (equal (car kill-ring) "gt 'Baker''s Hall', 42, 'kitchen', 'she''s here'"))
      (forward-line 1)
      (should-error (qsp-copy-call) :type 'user-error)
      (forward-line 2)
      (should-error (qsp-copy-call) :type 'user-error)
      (should (= (length kill-ring) 2)))))

;;; qsp-mode-test.el ends here
