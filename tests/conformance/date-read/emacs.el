;;; emacs.el --- Emacs side of the date-read conformance gate  -*- lexical-binding: t -*-
;;;
;;; (conformance-date-read-run IN OUT): IN holds one item per line,
;;; "NOW<TAB>DEFAULT<TAB>PREFER<TAB>ANSWER" (times "YYYY-MM-DD HH:MM" in
;;; UTC; PREFER "t", "nil" or "time").  Each item reads ANSWER with
;;; `org-read-date' as a prompt would, with now pinned at NOW and DEFAULT
;;; as the default time.  OUT gets one line per item:
;;; "YYYY-MM-DD HH:MM T|-[ end=HH:MM][ forced=LINE]", LINE being the
;;; answer read again with `org-read-date-force-compatible-dates' nil.

(load (expand-file-name "../_clock.el" (file-name-directory load-file-name)))
(conformance-clock-pin)
(setq system-time-locale "C")
(require 'org)

;; Special, so the bindings below reach `org-read-date-analyze'.
(defvar org-time-was-given)
(defvar org-end-time-was-given)

(defun conformance-date-read--read (now default prefer answer)
  (setq conformance-clock--now (conformance-clock--parse now))
  (let* ((org-read-date-prefer-future (pcase prefer ("t" t) ("time" 'time) (_ nil)))
         (org-time-was-given nil)
         (org-end-time-was-given nil)
         (tm (org-read-date nil t answer nil (conformance-clock--parse default))))
    (concat (format-time-string "%Y-%m-%d %H:%M" tm)
            (if org-time-was-given " T" " -")
            (if org-end-time-was-given (concat " end=" org-end-time-was-given) ""))))

(defun conformance-date-read--item (now default prefer answer)
  (let ((line (conformance-date-read--read now default prefer answer)))
    (if (not org-read-date-analyze-forced-year)
        line
      (concat line " forced="
              (let ((org-read-date-force-compatible-dates nil))
                (conformance-date-read--read now default prefer answer))))))

(defun conformance-date-read-run (in out)
  (let ((results nil))
    (with-temp-buffer
      (let ((coding-system-for-read 'utf-8-unix))
        (insert-file-contents in))
      (dolist (l (split-string (buffer-string) "\n" t))
        (let ((f (split-string l "\t")))
          (push (condition-case err
                    (let ((inhibit-message t))
                      (conformance-date-read--item (nth 0 f) (nth 1 f) (nth 2 f) (or (nth 3 f) "")))
                  (error (format "!! %s" (error-message-string err))))
                results))))
    (with-temp-file out
      (let ((coding-system-for-write 'utf-8-unix))
        (insert (mapconcat #'identity (nreverse results) "\n") "\n")))))
