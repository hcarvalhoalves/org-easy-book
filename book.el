;;; book.el --- Export src/book.org to the printed book, through LaTeX  -*- lexical-binding: t -*-
;;
;; Usage: make pdf (see the Makefile). The web version is exported by
;; web.el; this file adapts the same source to LaTeX: HTML-only markup is
;; translated or dropped, figures, tables and code are set wide, acronyms
;; in small caps, and the bold terms feed a real index.
;;
;; The book's parts come from each top-level heading's HTML_CONTAINER_CLASS,
;; which book.css styles too:
;;   front-matter   before the first chapter (Preface): \frontmatter
;;   (none)         a chapter: \mainmatter starts at the first one
;;   back-matter    after the chapters (Afterword, appendices, References):
;;                  \backmatter starts at the first one
;;   ... index      the Index: replaced by LaTeX's \printindex

(require 'ox-latex)
;; Python is not loaded, as in the web build: the figures come from the
;; results saved in book.org, and no block runs during the export
(setq org-latex-compiler "lualatex"
      org-export-with-smart-quotes t
      org-latex-tables-booktabs t
      org-latex-src-block-backend 'verbatim
      org-latex-default-figure-position "htbp"
      org-latex-image-default-width "\\widewidth"
      ;; WebP plots count as images (the filter below points them to PNGs)
      org-latex-inline-image-rules
      '(("file" . "\\.\\(pdf\\|jpe?g\\|png\\|webp\\)\\'"))
      org-latex-hyperref-template
      "\\hypersetup{pdfauthor={%a}, pdftitle={%t}, pdfcreator={%c}}\n")

(add-to-list 'org-latex-classes
             '("printbook"
               "\\documentclass[11pt,twoside,openright]{memoir}
[NO-DEFAULT-PACKAGES]
[NO-PACKAGES]
\\input{../book-preamble}"
               ;; Never starred: memoir leaves the front and back matter
               ;; unnumbered, and the preamble numbers chapters only, so
               ;; every heading still reaches the contents
               ("\\chapter{%s}" . "\\chapter{%s}")
               ("\\section{%s}" . "\\section{%s}")
               ("\\subsection{%s}" . "\\subsection{%s}")
               ("\\subsubsection{%s}" . "\\subsubsection{%s}")))

;; Widths of the web version: % of the figure column, or px of its 828px
(defun book--latex-width (html)
  (cond ((string-match "\\([0-9.]+\\)%" html)
         (format "%.2f\\widewidth" (/ (string-to-number (match-string 1 html)) 100.0)))
        ((string-match "\\([0-9.]+\\)px" html)
         (format "%.2f\\widewidth" (min 1.0 (/ (string-to-number (match-string 1 html)) 828.0))))))

(defun book--class (class)
  "Non-nil if the top-level heading at point has CLASS in its HTML_CONTAINER_CLASS."
  (member class (split-string (or (org-entry-get (point) "HTML_CONTAINER_CLASS") ""))))

(defun book--prepare (backend)
  "Adapt the copy of the buffer being exported, for LaTeX only."
  (when (org-export-derived-backend-p backend 'latex)
    (goto-char (point-min))
    ;; Image widths
    (while (re-search-forward "^\\([ \t]*\\)#\\+ATTR_HTML:.*:width \\([0-9.]+\\(?:%\\|px\\)\\).*$" nil t)
      (let* ((indent (match-string 1)) (w (save-match-data (book--latex-width (match-string 2)))))
        (end-of-line)
        (insert "\n" indent "#+ATTR_LATEX: :width " w)))
    ;; Contents: chapters and sections
    (goto-char (point-min))
    (while (re-search-forward "^#\\+TOC: headlines 2$" nil t)
      (replace-match "#+LATEX: \\\\tableofcontents*" t))
    ;; Main matter from the first chapter, back matter from the first
    ;; back-matter heading (with smaller tables); the Index becomes LaTeX's
    (let (main back)
      (goto-char (point-min))
      (while (re-search-forward "^\\* " nil t)
        (beginning-of-line)
        (cond ((book--class "index")
               (let ((start (point)))
                 (org-end-of-subtree t t)
                 (delete-region start (point))
                 (insert "#+LATEX: \\printindex\n\n")
                 (forward-line -1)))
              ((book--class "back-matter")
               (unless back
                 (setq back t)
                 (insert "#+LATEX: \\backmatter\\openany\\renewcommand{\\tablesize}{\\footnotesize}\\setlength{\\tabcolsep}{4pt}\n")))
              ((and (not main) (not back) (not (book--class "front-matter"))
                    (not (looking-at "\\* Footnotes$")))
               (setq main t)
               (insert "#+LATEX: \\mainmatter\n")))
        (forward-line 1)))))

(add-hook 'org-export-before-processing-functions #'book--prepare)

(defun book--index-term (text)
  "The index entry of a bold term, as the web index names it."
  (let ((term (replace-regexp-in-string " *(.*)" "" text)))
    (unless (or (string-empty-p term) (string-match-p "[$\\\\]" term))
      (concat (upcase (substring term 0 1)) (substring term 1)))))

(defun book--bold (bold contents _info)
  "Bold terms are definitions: add each to the index."
  (let* ((raw (org-element-interpret-data (org-element-contents bold)))
         (term (book--index-term (string-trim raw))))
    (concat (format "\\textbf{%s}" contents)
            (when term (format "\\index{%s}" (replace-regexp-in-string "[!@|]" "\"\\&" term))))))

(defun book--wide (output backend _info)
  "Set figures, tables and code in the wide block."
  (when (org-export-derived-backend-p backend 'latex)
    (let ((case-fold-search nil))
      (setq output (replace-regexp-in-string
                    "\\\\begin{\\(figure\\|table\\)}\\(\\[[a-z]*\\]\\)?"
                    "\\&\n\\\\begin{wide}" output t))
      (setq output (replace-regexp-in-string
                    "\\\\end{\\(figure\\|table\\)}"
                    "\\\\end{wide}\n\\\\end{\\1}" output t))
      (setq output (string-replace "\\begin{verbatim}" "\\begin{widecode}\n\\begin{verbatim}" output))
      (setq output (string-replace "\\end{verbatim}" "\\end{verbatim}\n\\end{widecode}" output))
      ;; Chapter openings: their first three words in small caps (\\leadin),
      ;; in every chapter before the back matter
      (let* ((back (or (string-match "\\\\backmatter" output) (length output)))
             (word "\\(?:\\\\texorpdfstring{\\\\acro{[A-Z]+}}{[A-Z]+}\\|[`'A-Za-z’-]+\\)"))
        (setq output
              (concat (replace-regexp-in-string
                       (concat "\\(\\\\chapter{[^\n]*}\n\\\\label{[^}\n]*}\n\n?\\)"
                               "\\(" word "\\(?: " word "\\)\\{0,2\\}\\)")
                       "\\1\\\\leadin{\\2}" (substring output 0 back) t)
                      (substring output back))))
      ;; \copyright is LaTeX's © sign: the block becomes copyrightpage
      (setq output (string-replace "{copyright}" "{copyrightpage}" output))
      ;; Addresses set as code break like addresses
      (setq output (replace-regexp-in-string
                    "\\\\texttt{\\(https?:[^}]*\\)}"
                    (lambda (m) (concat "\\url{" (string-replace "\\_" "_" (match-string 1 m)) "}"))
                    output t t))
      ;; Plots are converted from WebP, which LaTeX cannot read
      (replace-regexp-in-string "\\.webp}" ".png}" output t t))))

(defvar book-not-acronyms '()
  "Runs of capitals that are notation, not acronyms, and stay capitals
(color names like YR, a plane like XZ).")

(defun book--acronyms (text backend _info)
  "Wrap every run of two or more capitals in the prose in \\acro, which sets
it in small caps (book-preamble.tex). Only plain text reaches this filter:
code, math, link targets and raw LaTeX are never changed. Roman numerals
(Mark II) and `book-not-acronyms' stay capitals; \\texorpdfstring keeps PDF
bookmarks plain."
  (if (not (org-export-derived-backend-p backend 'latex))
      text
    (let ((case-fold-search nil))
      ;; A run followed by a letter is part of a name (OkLCh), but a plural
      ;; s is not (LEDs)
      (replace-regexp-in-string
       "\\([A-Z][A-Z]+\\)\\(s?\\(?:[^A-Za-z]\\|\\'\\)\\)"
       (lambda (m)
         (let ((run (match-string 1 m)) (after (match-string 2 m)))
           (if (or (string-match-p "\\`[IVX]+\\'" run)
                   (member run book-not-acronyms))
               m
             (format "\\texorpdfstring{\\acro{%s}}{%s}%s" run run after))))
       text t t))))

(defun book--latex-environment (env contents info)
  "The web's MathJax takes aligned and bmatrix as display math: so does LaTeX."
  (let ((out (org-latex-latex-environment env contents info)))
    (if (string-match-p "\\`\\\\begin{\\(aligned\\|bmatrix\\)}" (string-trim out))
        (concat "\\[\n" (string-trim out) "\n\\]\n")
      out)))

(org-export-define-derived-backend 'printbook 'latex
  :translate-alist '((bold . book--bold)
                     (latex-environment . book--latex-environment))
  :filters-alist '((:filter-final-output . book--wide)
                   (:filter-plain-text . book--acronyms)))

(defvar book-root (file-name-directory (or load-file-name buffer-file-name)))

;; A book's own export adjustments (more hooks and filters,
;; `book-not-acronyms'), if any
(load (expand-file-name "local.el" book-root) t)

(defun book-export ()
  (find-file (expand-file-name "src/book.org" book-root))
  ;; build/<#+EXPORT_FILE_NAME>.tex, the name the Makefile reads too
  (let ((org-latex-default-class "printbook"))
    (org-export-to-file 'printbook
        (expand-file-name (file-name-nondirectory (org-export-output-file-name ".tex"))
                          (expand-file-name "build" book-root)))))
