;;; emacs.el --- Emacs side of the link-search conformance gate  -*- lexical-binding: t -*-
;;;
;;; (conformance-link-search-run IN OUT): IN is a JSON object
;;; {"docs": [{"text", "org", "searches": [{"s", "avoid"}]}]}.  For each
;;; document OUT gets JSON lines:
;;;
;;;   ["T", DOC, OFFSET, BEGIN]      org-element-context on the second ">"
;;;                                  of each ">>": the target's start, -1
;;;                                  for no target, "!! MESSAGE" when it
;;;                                  signals
;;;   ["E", DOC, ROW, BLOCK, FMT, NAME]
;;;                                  org-element-at-point at the end of
;;;                                  each non-blank row: 1 for a src or
;;;                                  example block, its :label-fmt, :name;
;;;                                  BLOCK "!!" and NAME the message when
;;;                                  it signals
;;;   ["S", DOC, I, CFG, KIND, ROW, COL, EXTRA, PROMPTED]
;;;                                  `org-link-search' of search I under
;;;                                  CFG: "q" (query-to-create, answered
;;;                                  no), "y" (answered yes, run only when
;;;                                  "q" prompted), "t" and "nil".
;;;
;;; Offsets, rows and columns are 0-based characters.  KIND is the
;;; returned type, "occur", "created" (a heading was made), "nil" or
;;; "!!" (EXTRA the message); EXTRA is the regexp for "occur" and the
;;; buffer text for "created".

(require 'org)
(require 'json)

;; org-element warns once per text-mode buffer it parses.
(setq warning-minimum-level :emergency)

(defvar conformance-link-search--occur nil)

(defun conformance-link-search--mode (org)
  (if org (org-mode) (text-mode)))

(defun conformance-link-search--facts (doc org out)
  (let ((text (buffer-substring-no-properties (point-min) (point-max))))
    (dotimes (i (length text))
      (when (and (> i 0) (eq (aref text i) ?>) (eq (aref text (1- i)) ?>))
        (goto-char (1+ i))
        (let ((begin (condition-case err
                         (let ((c (org-element-context)))
                           (if (eq (org-element-type c) 'target)
                               (1- (org-element-begin c))
                             -1))
                       (error (concat "!! " (error-message-string err))))))
          (push (vector "T" doc i begin) out))))
    (goto-char (point-min))
    (let ((row 0))
      (while (not (eobp))
        (unless (looking-at-p "[ \t]*$")
          (end-of-line)
          (let ((fact (condition-case err
                          (let ((el (org-element-at-point)))
                            (vector "E" doc row
                                    (if (memq (org-element-type el)
                                              '(src-block example-block))
                                        1 0)
                                    (or (org-element-property :label-fmt el) :null)
                                    (or (org-element-property :name el) :null)))
                        (error (vector "E" doc row "!!" :null
                                       (error-message-string err))))))
            (push fact out)))
        (forward-line 1)
        (setq row (1+ row))))
    out))

(defun conformance-link-search--one (text org s avoid cfg answer)
  "Run one search in a fresh buffer; return (KIND ROW COL EXTRA PROMPTED)."
  (with-temp-buffer
    (insert text)
    (conformance-link-search--mode org)
    (goto-char (point-min))
    (let* ((prompted nil)
           (conformance-link-search--occur nil)
           (org-link-search-must-match-exact-headline
            (pcase cfg ("t" t) ("nil" nil) (_ 'query-to-create)))
           (r (cl-letf (((symbol-function 'yes-or-no-p)
                         (lambda (&rest _) (setq prompted t) answer))
                        ((symbol-function 'org-occur)
                         (lambda (re &rest _) (setq conformance-link-search--occur re) nil))
                        ((symbol-function 'org-do-occur)
                         (lambda (re &rest _) (setq conformance-link-search--occur re) nil)))
                (condition-case err
                    (let ((inhibit-message t))
                      ;; As org-element's link parser hands a path over.
                      (list 'ok (org-link-search
                                 (replace-regexp-in-string "[ \t]*\n[ \t]*" " " s)
                                 (and avoid (1+ avoid)))))
                  (error (list 'err (error-message-string err))))))
           (row (1- (line-number-at-pos)))
           (col (- (point) (line-beginning-position))))
      (cond
       ((eq (car r) 'err)
        (list "!!" row col (cadr r) (if prompted 1 0)))
       (conformance-link-search--occur
        (list "occur" row col conformance-link-search--occur (if prompted 1 0)))
       ((and prompted answer)
        (list "created" row col
              (buffer-substring-no-properties (point-min) (point-max)) 1))
       ((cadr r)
        (list (symbol-name (cadr r)) row col :null (if prompted 1 0)))
       (t (list "nil" row col :null (if prompted 1 0)))))))

(defun conformance-link-search-run (in out)
  (let* ((input (with-temp-buffer
                  (let ((coding-system-for-read 'utf-8-unix))
                    (insert-file-contents in))
                  (json-parse-buffer :object-type 'alist :array-type 'list
                                     :null-object nil :false-object nil)))
         (docs (alist-get 'docs input))
         (lines nil)
         (doc 0))
    (dolist (d docs)
      (let* ((text (alist-get 'text d))
             (org (alist-get 'org d))
             (facts nil))
        (with-temp-buffer
          (insert text)
          (conformance-link-search--mode org)
          (setq facts (conformance-link-search--facts doc org nil)))
        (dolist (f (nreverse facts)) (push f lines))
        (let ((i 0))
          (dolist (q (alist-get 'searches d))
            (let ((s (alist-get 's q))
                  (avoid (alist-get 'avoid q)))
              (dolist (cfg '("q" "t" "nil"))
                (let ((r (conformance-link-search--one text org s avoid cfg nil)))
                  (push (vconcat (vector "S" doc i cfg) r) lines)
                  (when (and (equal cfg "q") (eql (nth 4 r) 1))
                    (push (vconcat (vector "S" doc i "y")
                                   (conformance-link-search--one text org s avoid cfg t))
                          lines)))))
            (setq i (1+ i)))))
      (setq doc (1+ doc)))
    (with-temp-buffer
      (dolist (l (nreverse lines))
        (insert (json-serialize l :null-object :null) "\n"))
      (let ((coding-system-for-write 'utf-8-unix))
        (write-region nil nil out)))))

;;; emacs.el ends here
