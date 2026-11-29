;;; emacs.el --- Emacs side of the shift conformance gate  -*- lexical-binding: t -*-
;;;
;;; (conformance-shift-run IN OUT): IN holds one item per line,
;;; "COL<TAB>N<TAB>COUNTED<TAB>LINE".  Each item puts LINE in an Org
;;; buffer, the cursor on 0-based column COL, and calls
;;; `org-timestamp-change' as `org-timestamp-up' / `-down' do, with a
;;; prefix argument when COUNTED is 1.  OUT gets one line per item:
;;; "NEWLINE<TAB>COL" or "!! MESSAGE".

(require 'org)
(require 'org-clock)

(defun conformance-shift--item (buf col n counted line)
  (with-current-buffer buf
    (erase-buffer)
    (insert line)
    (goto-char (+ 1 col))
    (condition-case err
        (let ((current-prefix-arg (and counted n))
              (inhibit-message t))
          (org-timestamp-change n nil 'updown)
          (format "%s\t%d"
                  (buffer-substring-no-properties (point-min) (point-max))
                  (1- (point))))
      (error (format "!! %s" (error-message-string err))))))

(defun conformance-shift-run (in out)
  (let ((buf (generate-new-buffer "shift"))
        (results nil))
    (with-current-buffer buf (org-mode))
    (with-temp-buffer
      (let ((coding-system-for-read 'utf-8-unix))
        (insert-file-contents in))
      (dolist (l (split-string (buffer-string) "\n" t))
        (let* ((f (split-string l "\t"))
               (col (string-to-number (nth 0 f)))
               (n (string-to-number (nth 1 f)))
               (counted (equal (nth 2 f) "1"))
               (line (mapconcat #'identity (nthcdr 3 f) "\t")))
          (push (conformance-shift--item buf col n counted line) results))))
    (with-temp-file out
      (let ((coding-system-for-write 'utf-8-unix))
        (insert (mapconcat #'identity (nreverse results) "\n") "\n")))))
