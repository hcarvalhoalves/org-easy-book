;;; org-easy-book.el --- Write a book in Org, publish it as a web page and a PDF  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Henrique Carvalho Alves

;; Author: Henrique Carvalho Alves
;; Version: 0.2.0
;; Package-Requires: ((emacs "28.1") (org "9.6"))
;; Keywords: outlines, tex, hypermedia, wp
;; URL: https://git.riq.net.br/org-easy-book.git
;; SPDX-License-Identifier: MIT

;;; Commentary:

;; A book is a folder with the book in src/book.org.  `org-easy-book-new'
;; writes a new one, with a sample book that shows every feature.  The
;; book is published twice, into dist/:
;;
;;   - a single web page, with the images, styles and fonts it uses
;;   - a printed book, typeset by LuaLaTeX (intermediate files in build/)
;;
;; From Org's export menu (C-c C-e B), with the commands
;; `org-easy-book-web', `org-easy-book-pdf' and `org-easy-book-build', or
;; from a shell: emacs --batch -l org-easy-book -f org-easy-book-build
;;
;; The design of both formats ships with this package (assets/): a book
;; adds to it with local.tex and its own stylesheets, or replaces it with
;; book-preamble.tex and src/book.css.  local.el, if any, is loaded before
;; each export, for the book's own export hooks and settings.
;;
;; The book's parts come from each top-level heading's HTML_CONTAINER_CLASS,
;; which book.css styles too:
;;   front-matter   before the first chapter (Preface): \frontmatter
;;   (none)         a chapter: \mainmatter starts at the first one
;;   back-matter    after the chapters (Afterword, appendices, References):
;;                  \backmatter starts at the first one
;;   ... index      the Index: replaced by LaTeX's \printindex

;;; Code:

(require 'ox-publish)
(require 'ox-html)
(require 'ox-latex)
(require 'seq)

(defgroup org-easy-book nil
  "Books written in Org, published as a web page and a PDF."
  :group 'org-export)

(defcustom org-easy-book-not-acronyms '()
  "Runs of capitals that are notation, not acronyms, and stay capitals in print.
Color names like YR, a plane like XZ.  A book sets it in its local.el."
  :type '(repeat string))

(defconst org-easy-book-dir
  (file-name-directory (or load-file-name buffer-file-name))
  "Where the package is, with its assets/ and skeleton/.")

(defun org-easy-book--asset (name)
  (expand-file-name name (expand-file-name "assets" org-easy-book-dir)))

(defun org-easy-book-root (&optional dir)
  "The book DIR (or `default-directory') is in: the folder with src/book.org."
  (let ((root (locate-dominating-file (or dir default-directory) "src/book.org")))
    (unless root (user-error "Not in a book: no src/book.org here or above"))
    (file-name-as-directory (expand-file-name root))))

(defun org-easy-book--load-local (root)
  "Load the book's local.el, if any: its own export hooks and settings."
  (load (expand-file-name "local.el" root) t))


;;;; Fonts
;;
;; book.org names its fonts with keywords, one per role (SERIF, SANS, MONO),
;; for every output or for one of them (WEB, PDF, PLOT):
;;
;;   #+BOOK_SERIF: Verdana                         a font installed by name
;;   #+BOOK_SERIF_WEB: Charter
;;   #+BOOK_SERIF_PDF: fonts/XCharter-*.otf        font files, from book.org
;;   #+BOOK_SERIF_PDF_FEATURES: CharacterVariant=1 more fontspec features
;;
;; The plots (PLOT) use the PDF's fonts unless they have their own. Each
;; file's weight and style come from its name: MySans-BoldItalic.otf,
;; MySans-700-Italic.otf.

(defconst org-easy-book--roles
  ;; Role, CSS generic family, fontspec command, fontspec features
  '(("SERIF" "serif" "\\setmainfont" "Numbers=OldStyle")
    ("SANS" "sans-serif" "\\setsansfont" "Scale=MatchLowercase")
    ("MONO" "monospace" "\\setmonofont" "Scale=MatchLowercase")))

(defconst org-easy-book--weights
  ;; Compound names first: semibold before bold
  '(("extralight" . 200) ("ultralight" . 200) ("semibold" . 600) ("demibold" . 600)
    ("extrabold" . 800) ("ultrabold" . 800) ("thin" . 100) ("light" . 300)
    ("book" . 400) ("regular" . 400) ("roman" . 400) ("medium" . 500)
    ("bold" . 700) ("heavy" . 800) ("black" . 900)))

(defun org-easy-book--keywords (root)
  "The #+BOOK_ keywords of ROOT's src/book.org, unsaved edits included."
  (let ((file (expand-file-name "src/book.org" root))
        (case-fold-search t)
        keywords)
    (with-temp-buffer
      (let ((buffer (find-buffer-visiting file)))
        (if buffer (insert-buffer-substring buffer) (insert-file-contents file)))
      (goto-char (point-min))
      (while (re-search-forward "^[ \t]*#\\+BOOK_\\([A-Za-z_]+\\):[ \t]*\\(.*?\\)[ \t]*$" nil t)
        (push (cons (upcase (match-string 1)) (match-string-no-properties 2)) keywords)))
    (nreverse keywords)))

;;;###autoload
(defun org-easy-book-font (role output &optional root)
  "The #+BOOK_ font of ROLE (\"SERIF\", \"SANS\", \"MONO\") for OUTPUT.
OUTPUT is \"WEB\", \"PDF\" or \"PLOT\"; plots fall back to the PDF's font,
and every output to the role's own keyword.  Nil if none is set."
  (let ((keywords (org-easy-book--keywords (or root (org-easy-book-root)))))
    (seq-some (lambda (name) (cdr (assoc name keywords)))
              (append (list (format "%s_%s" role output))
                      (when (equal output "PLOT") (list (format "%s_PDF" role)))
                      (list role)))))

;;;###autoload
(defun org-easy-book-python (&optional root)
  "Python run before every code block: pageplot (the package's), with the
book's plot fonts.  book.org's #+PROPERTY line sets it as :prologue."
  (let ((dir (expand-file-name "assets" org-easy-book-dir)))
    (format "import sys
if %S not in sys.path: sys.path.insert(0, %S)
import numpy as np
from pageplot import *
setup_book(serif=%S, sans=%S)"
            dir dir
            (org-easy-book-font "SERIF" "PLOT" root)
            (org-easy-book-font "SANS" "PLOT" root))))

;;;###autoload
(defun org-easy-book-venv (&optional root)
  "Install the book's requirements.txt in its .venv, made if missing.
The code blocks run in it (book.org's file variables).  Opening a book's
.org file runs it when .venv is missing or requirements.txt has changed."
  (interactive)
  (setq root (or root (org-easy-book-root)))
  (message "Installing the code blocks' Python packages in .venv...")
  (org-easy-book--run root "python3" "-m" "venv" ".venv")
  (org-easy-book--run root (expand-file-name ".venv/bin/python" root)
                      "-m" "pip" "install" "-q" "-r" "requirements.txt")
  ;; What was installed, for `org-easy-book--check-venv'
  (copy-file (expand-file-name "requirements.txt" root)
             (expand-file-name ".venv/requirements.txt" root) t)
  (message "Python packages installed in %s.venv" (file-name-as-directory root)))

(defun org-easy-book--file-string (file)
  (and (file-exists-p file)
       (with-temp-buffer (insert-file-contents file) (buffer-string))))

(defvar org-babel-python-command)

;;;###autoload
(defun org-easy-book--check-venv ()
  "Run `org-easy-book-venv' for an org-easy-book file that needs it.
That is an Org file whose blocks run (org-easy-book-python), in the .venv
its file variables point to, when that .venv is missing or was installed
from another requirements.txt."
  (when-let* (((not noninteractive))
              ((derived-mode-p 'org-mode))
              ((local-variable-p 'org-babel-python-command))
              ((string-match "\\`\\(.*/\\)?\\.venv/bin/python\\'" org-babel-python-command))
              (root (expand-file-name (or (match-string 1 org-babel-python-command) "")))
              ((save-excursion
                 (goto-char (point-min))
                 (search-forward ":prologue (org-easy-book-python)" nil t)))
              (reqs (org-easy-book--file-string (expand-file-name "requirements.txt" root)))
              ((not (and (file-executable-p (expand-file-name ".venv/bin/python" root))
                         (equal reqs (org-easy-book--file-string
                                      (expand-file-name ".venv/requirements.txt" root)))))))
    (org-easy-book-venv root)))
;;;###autoload (add-hook 'hack-local-variables-hook #'org-easy-book--check-venv)

(defun org-easy-book--path-p (value)
  "Non-nil if VALUE names font files rather than an installed font."
  (string-match-p "/\\|\\*\\|\\.\\(otf\\|ttf\\|woff2?\\)\\'" value))

(defun org-easy-book--files (value root)
  "The font files VALUE names, relative to src/."
  (or (sort (file-expand-wildcards (expand-file-name value (expand-file-name "src" root))) #'string<)
      (user-error "No font files match %s (relative to src/)" value)))

(defun org-easy-book--face (file)
  "The weight and style of a font FILE, from its name: (700 . \"italic\")."
  (let* ((base (downcase (file-name-base file)))
         (style (if (string-match "[-_]" base) (substring base (match-end 0)) base)))
    (cons (if (string-match "[1-9]00" style)
              (string-to-number (match-string 0 style))
            (or (cdr (seq-find (lambda (w) (string-search (car w) style)) org-easy-book--weights))
                400))
          (cond ((string-search "italic" style) "italic")
                ((string-match-p "slant\\|oblique" style) "oblique")
                (t "normal")))))

(defun org-easy-book--pick (files weight style &optional min-weight)
  "The file of FILES in STYLE with the weight nearest WEIGHT, at least MIN-WEIGHT."
  (let ((candidates (seq-filter (lambda (f)
                                  (let ((face (org-easy-book--face f)))
                                    (and (equal (cdr face) style)
                                         (>= (car face) (or min-weight 0)))))
                                files)))
    (car (sort candidates (lambda (a b)
                            (< (abs (- (car (org-easy-book--face a)) weight))
                               (abs (- (car (org-easy-book--face b)) weight))))))))

(defun org-easy-book--x-height (file)
  "FILE's x-height, a fraction of its em, from its OS/2 table; nil if unknown."
  (when (and file (string-match-p "\\.[ot]tf\\'" file))
    (with-temp-buffer
      (set-buffer-multibyte nil)
      (insert-file-contents-literally file)
      (let* ((u16 (lambda (p) (+ (* 256 (char-after (+ p 1))) (char-after (+ p 2)))))
             (tables (mapcar (lambda (i)
                               (let ((record (+ 12 (* 16 i))))
                                 (cons (buffer-substring (1+ record) (+ record 5))
                                       (+ (* 65536 (funcall u16 (+ record 8)))
                                          (funcall u16 (+ record 10))))))
                             (number-sequence 0 (1- (funcall u16 4)))))
             (head (cdr (assoc "head" tables)))
             (os2 (cdr (assoc "OS/2" tables))))
        (when (and head os2 (>= (funcall u16 os2) 2))
          (/ (float (funcall u16 (+ os2 86))) (funcall u16 (+ head 18))))))))

(defun org-easy-book--css-format (file)
  (pcase (downcase (file-name-extension file))
    ("woff2" "woff2") ("woff" "woff") ("ttf" "truetype") (_ "opentype")))

(defun org-easy-book--fonts-css (root)
  "The web's font stack, from book.org's keywords: @font-face rules and variables."
  (let ((src (expand-file-name "src" root))
        faces variables)
    (pcase-dolist (`(,role ,generic . ,_) org-easy-book--roles)
      (let* ((value (org-easy-book-font role "WEB" root))
             (var (downcase role))
             (family (concat "Book " (capitalize var))))
        (cond ((null value)
               (push (format "  --%s: %s;" var generic) variables))
              ((org-easy-book--path-p value)
               (dolist (file (org-easy-book--files value root))
                 (let ((face (org-easy-book--face file)))
                   (push (format "@font-face { font-family: \"%s\"; src: url(\"%s\") format(\"%s\"); font-weight: %d; font-style: %s; font-display: swap; }"
                                 family (file-relative-name file src) (org-easy-book--css-format file)
                                 (car face) (cdr face))
                         faces)))
               (push (format "  --%s: \"%s\", %s;" var family generic) variables))
              ;; Names, with fallbacks: Charter, Georgia
              (t (push (format "  --%s: %s, %s;" var
                               (mapconcat (lambda (name) (format "\"%s\"" (string-trim name)))
                                          (split-string value ",") ", ")
                               generic)
                       variables)))))
    ;; The text's x-height, which captions and code are sized to match, from
    ;; the first serif font file that has one
    (let ((x-height (seq-some (lambda (output)
                                (let ((value (org-easy-book-font "SERIF" output root)))
                                  (when (and value (org-easy-book--path-p value))
                                    (org-easy-book--x-height
                                     (org-easy-book--pick (org-easy-book--files value root) 400 "normal")))))
                              '("WEB" "PDF"))))
      (when x-height
        (push (format "  --serif-x-height: %s;" x-height) variables)))
    (concat "/* The book's fonts, from the #+BOOK_ keywords of book.org (org-easy-book) */\n"
            (mapconcat #'identity (nreverse faces) "\n")
            (if faces "\n" "")
            ":root {\n" (mapconcat #'identity (nreverse variables) "\n") "\n}\n")))

(defun org-easy-book--tex-font (command value root features &optional cover)
  "A fontspec COMMAND loading VALUE with FEATURES; for the COVER, light and bold."
  (if (not (org-easy-book--path-p value))
      (format "%s{%s}%s\n" command value (if (string-empty-p features) "" (format "[%s]" features)))
    (let* ((files (org-easy-book--files value root))
           (upright (if cover
                        (org-easy-book--pick files 300 "normal")
                      (org-easy-book--pick files 400 "normal")))
           (options
            (delq nil
                  (list (concat "Path=" (file-name-directory upright))
                        (let ((f (org-easy-book--pick files 700 "normal" 600)))
                          (when f (concat "BoldFont=" (file-name-nondirectory f))))
                        (unless cover
                          (let ((f (org-easy-book--pick files 400 "italic")))
                            (when f (concat "ItalicFont=" (file-name-nondirectory f)))))
                        (unless cover
                          (let ((f (org-easy-book--pick files 700 "italic" 600)))
                            (when f (concat "BoldItalicFont=" (file-name-nondirectory f)))))
                        (unless (string-empty-p features) features)))))
      (format "%s{%s}[%s]\n" command (file-name-nondirectory upright)
              (mapconcat #'identity options ", ")))))

(defun org-easy-book--fonts-tex (root)
  "The printed book's font stack, from book.org's keywords."
  (let ((keywords (org-easy-book--keywords root))
        (out "% The book's fonts, from the #+BOOK_ keywords of book.org (org-easy-book)\n"))
    (pcase-dolist (`(,role ,_ ,command ,features) org-easy-book--roles)
      (let ((value (org-easy-book-font role "PDF" root))
            (extra (cdr (assoc (concat role "_PDF_FEATURES") keywords))))
        (when value
          (setq out (concat out (org-easy-book--tex-font
                                 command value root
                                 (mapconcat #'identity (delq nil (list features extra)) ", ")))))))
    ;; The cover's title, in the sans; code listings, in the mono, unscaled;
    ;; the text of PGF figures, in the plots' sans, unscaled: matplotlib
    ;; sized it already
    (let ((sans (org-easy-book-font "SANS" "PDF" root))
          (mono (org-easy-book-font "MONO" "PDF" root))
          (plot (org-easy-book-font "SANS" "PLOT" root)))
      (concat out
              (if plot
                  (org-easy-book--tex-font "\\newfontfamily\\figurefont" plot root "")
                "\\newcommand\\figurefont{\\sffamily}\n")
              (if sans
                  (org-easy-book--tex-font "\\newfontfamily\\coverfont" sans root "" t)
                "\\newcommand\\coverfont{\\sffamily}\n")
              (if mono
                  (org-easy-book--tex-font "\\newfontfamily\\codefont" mono root "HyphenChar=None")
                "\\newcommand\\codefont{\\ttfamily}\n")))))


;;;; New book

;;;###autoload
(defun org-easy-book-new (dir title)
  "Make a new book in DIR, titled TITLE, from the sample book."
  (interactive (list (read-directory-name "New book in: ")
                     (read-string "Title: ")))
  (setq dir (file-name-as-directory (expand-file-name dir)))
  (when (and (file-exists-p dir)
             (directory-files dir nil directory-files-no-dot-files-regexp))
    (user-error "%s is not empty" dir))
  (copy-directory (expand-file-name "skeleton" org-easy-book-dir) dir nil t t)
  (let ((book (expand-file-name "src/book.org" dir))
        (name (string-trim (replace-regexp-in-string "[^a-z0-9]+" "-" (downcase title)) "-" "-")))
    (with-temp-file book
      (insert-file-contents book)
      (dolist (rep `(("Book Title" . ,title)
                     ("book-title" . ,(if (string-empty-p name) "book" name))
                     ("Author Name" . ,(if (string-empty-p user-full-name) "Author Name" user-full-name))))
        (goto-char (point-min))
        (while (search-forward (car rep) nil t)
          (replace-match (cdr rep) t t))))
    (org-easy-book-venv dir)
    (when (called-interactively-p 'any)
      (find-file book))
    dir))


;;;; The web page

(defun org-easy-book--local-path-p (ref)
  "Non-nil if REF is a path in this folder, not a URL, fragment or query."
  (not (or (string-empty-p ref)
           (string-match-p "\\`\\([a-zA-Z][a-zA-Z0-9+.-]*:\\|//\\|/\\|#\\|\\?\\)" ref))))

(defun org-easy-book--source (file base)
  "FILE in src/ (BASE), or else the file of the same name generated in build/
\(fonts.css), or else the package's asset (book.css)."
  (let ((rel (file-relative-name file base)))
    (seq-find #'file-regular-p
              (list file
                    (expand-file-name rel (expand-file-name "../build" base))
                    (org-easy-book--asset rel)))))

(defun org-easy-book--publish (plist filename pub-dir)
  "Publish FILENAME as HTML, then every local file the HTML points to.
Only what a page uses is published, so stale files in the folder stay out."
  (let ((output (org-html-publish-to-html plist filename pub-dir))
        (base (file-name-as-directory (expand-file-name (plist-get plist :base-directory))))
        paths)
    (with-temp-buffer
      (insert-file-contents output)
      (while (re-search-forward "\\(?:src\\|href\\)=[\"']\\([^\"']+\\)[\"']" nil t)
        (let ((ref (match-string 1)))
          (when (org-easy-book--local-path-p ref)
            (push (expand-file-name (replace-regexp-in-string "[?#].*\\'" "" ref)
                                    (file-name-directory filename))
                  paths)))))
    ;; A stylesheet's url()s (the fonts), and the license files beside them,
    ;; which the font licenses ask to travel with every copy
    (dolist (css (seq-filter (lambda (p) (string-suffix-p ".css" p)) paths))
      (let ((source (org-easy-book--source css base)))
        (when source
          (with-temp-buffer
            (insert-file-contents source)
            ;; Not the url()s in comments (examples)
            (while (re-search-forward "/\\*\\(?:.\\|\n\\)*?\\*/" nil t)
              (replace-match ""))
            (goto-char (point-min))
            (while (re-search-forward "url(\\s-*[\"']?\\([^\"')]+\\)[\"']?\\s-*)" nil t)
              (let ((ref (match-string 1)))
                (when (org-easy-book--local-path-p ref)
                  (let ((file (expand-file-name ref (file-name-directory css))))
                    (push file paths)
                    (when (file-directory-p (file-name-directory file))
                      (dolist (license (directory-files (file-name-directory file) t "license" t))
                        (push license paths)))))))))))
    (dolist (file (delete-dups paths))
      (let ((rel (file-relative-name file base))
            (source (org-easy-book--source file base)))
        (cond ((string-prefix-p ".." rel) (message "Skipping (outside the book): %s" file))
              ;; Links between pages point to their HTML, published on its own
              ((and (not source) (string-suffix-p ".html" file)))
              ((not source) (message "Skipping (not found): %s" file))
              (t (org-publish-attachment
                  plist source
                  (expand-file-name (or (file-name-directory rel) "")
                                    (plist-get plist :publishing-directory)))))))))

(defun org-easy-book--web-project (root)
  ;; No code block runs: the figures are the results saved in the .org files
  `("org-easy-book"
    :base-directory ,(expand-file-name "src" root)
    :base-extension "org"
    :publishing-directory ,(expand-file-name "dist" root)
    :publishing-function org-easy-book--publish
    :with-toc nil
    :section-numbers nil
    :html-doctype "html5"
    :html-html5-fancy t
    :html-head "\
<meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">
<link rel=\"icon\" href=\"data:;base64,iVBORw0KGgo=\">
"
    :html-preamble nil
    :html-postamble nil
    :html-metadata-timestamp-format "%Y-%m-%d"))

;;;###autoload
(defun org-easy-book-web (&optional root)
  "Publish the book at ROOT (or the current one) as a web page, in dist/."
  (interactive)
  (setq root (or root (org-easy-book-root)))
  (org-easy-book--load-local root)
  (make-directory (expand-file-name "build" root) t)
  (with-temp-file (expand-file-name "build/fonts.css" root)
    (insert (org-easy-book--fonts-css root)))
  (let ((org-publish-project-alist (list (org-easy-book--web-project root))))
    (org-publish "org-easy-book" t))
  (message "Web page in %sdist/" root))

;;;; Figures
;;
;; A figure block returns its matplotlib figure, which pageplot saves twice
;; (assets/pageplot.py): x.webp, the block's result, which Emacs shows and the
;; web publishes, and x.pgf beside it, LaTeX drawing code whose text is set
;; in \figurefont.  Print uses the PGF (`org-easy-book--link'), read from
;; src/ (\input@path in book-preamble.tex).


;;;; The printed book

(defun org-easy-book--latex-width (html)
  "The print width of an HTML width: % of the figure column, or px of its 828px."
  (cond ((string-match "\\([0-9.]+\\)%" html)
         (format "%.2f\\widewidth" (/ (string-to-number (match-string 1 html)) 100.0)))
        ((string-match "\\([0-9.]+\\)px" html)
         (format "%.2f\\widewidth" (min 1.0 (/ (string-to-number (match-string 1 html)) 828.0))))))

(defun org-easy-book--class (class)
  "Non-nil if the top-level heading at point has CLASS in its HTML_CONTAINER_CLASS."
  (member class (split-string (or (org-entry-get (point) "HTML_CONTAINER_CLASS") ""))))

(defun org-easy-book--prepare (backend)
  "Adapt the copy of the buffer being exported to print."
  (when (org-export-derived-backend-p backend 'org-easy-book)
    (goto-char (point-min))
    ;; Image widths
    (while (re-search-forward "^\\([ \t]*\\)#\\+ATTR_HTML:.*:width \\([0-9.]+\\(?:%\\|px\\)\\).*$" nil t)
      (let* ((indent (match-string 1))
             (w (save-match-data (org-easy-book--latex-width (match-string 2)))))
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
        (cond ((org-easy-book--class "index")
               (let ((start (point)))
                 (org-end-of-subtree t t)
                 (delete-region start (point))
                 (insert "#+LATEX: \\printindex\n\n")
                 (forward-line -1)))
              ((org-easy-book--class "back-matter")
               (unless back
                 (setq back t)
                 (insert "#+LATEX: \\backmatter\\openany\\renewcommand{\\tablesize}{\\footnotesize}\\setlength{\\tabcolsep}{4pt}\n")))
              ((and (not main) (not back) (not (org-easy-book--class "front-matter"))
                    (not (looking-at "\\* Footnotes$")))
               (setq main t)
               (insert "#+LATEX: \\mainmatter\n")))
        (forward-line 1)))))

(defun org-easy-book--index-term (text)
  "The index entry of a bold term, as the web index names it."
  (let ((term (replace-regexp-in-string " *(.*)" "" text)))
    (unless (or (string-empty-p term) (string-match-p "[$\\\\]" term))
      (concat (upcase (substring term 0 1)) (substring term 1)))))

(defun org-easy-book--bold (bold contents _info)
  "Bold terms are definitions: add each to the index."
  (let* ((raw (org-element-interpret-data (org-element-contents bold)))
         (term (org-easy-book--index-term (string-trim raw))))
    (concat (format "\\textbf{%s}" contents)
            (when term (format "\\index{%s}" (replace-regexp-in-string "[!@|]" "\"\\&" term))))))

(defun org-easy-book--wide (output _backend _info)
  "Set figures, tables and code in the wide block, and finish the LaTeX."
  (let ((case-fold-search nil))
    (setq output (replace-regexp-in-string
                  "\\\\begin{\\(figure\\|table\\)}\\(\\[[a-z]*\\]\\)?"
                  "\\&\n\\\\begin{wide}" output t))
    (setq output (replace-regexp-in-string
                  "\\\\end{\\(figure\\|table\\)}"
                  "\\\\end{wide}\n\\\\end{\\1}" output t))
    (setq output (string-replace "\\begin{verbatim}" "\\begin{widecode}\n\\begin{verbatim}" output))
    (setq output (string-replace "\\end{verbatim}" "\\end{verbatim}\n\\end{widecode}" output))
    ;; Chapter openings: their first three words in small caps (\leadin),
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
    output))

(defun org-easy-book--acronyms (text backend _info)
  "Wrap every run of two or more capitals in the prose in \\acro.
\\acro sets it in small caps (book-preamble.tex).  Only plain text reaches
this filter: code, math, link targets and raw LaTeX are never changed.
Roman numerals (Mark II) and `org-easy-book-not-acronyms' stay capitals;
\\texorpdfstring keeps PDF bookmarks plain.  Headings stay capitals: Org
passes their text to this filter with no backend, and it is left alone."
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
                 (member run org-easy-book-not-acronyms))
             m
           (format "\\texorpdfstring{\\acro{%s}}{%s}%s" run run after))))
     text t t))))

(defun org-easy-book--latex-environment (env contents info)
  "The web's MathJax takes aligned and bmatrix as display math: so does LaTeX."
  (let ((out (org-latex-latex-environment env contents info)))
    (if (string-match-p "\\`\\\\begin{\\(aligned\\|bmatrix\\)}" (string-trim out))
        (concat "\\[\n" (string-trim out) "\n\\]\n")
      out)))

;; The B entry is in Org's export menu once the exporter is loaded
;;;###autoload (with-eval-after-load 'ox (require 'org-easy-book))

(defun org-easy-book--menu-web (&rest _) (org-easy-book-web))
(defun org-easy-book--menu-pdf (&rest _) (org-easy-book-pdf))
(defun org-easy-book--menu-all (&rest _) (org-easy-book-build))

(org-export-define-derived-backend 'org-easy-book 'latex
  :menu-entry
  '(?B "Export the book (org-easy-book)"
       ((?w "Web page, in dist/" org-easy-book--menu-web)
        (?p "PDF, in dist/" org-easy-book--menu-pdf)
        (?a "Both" org-easy-book--menu-all)))
  :translate-alist '((bold . org-easy-book--bold)
                     (link . org-easy-book--link)
                     (latex-environment . org-easy-book--latex-environment))
  :filters-alist '((:filter-final-output . org-easy-book--wide)
                   (:filter-plain-text . org-easy-book--acronyms)))

(defun org-easy-book--link (link desc info)
  "A figure block's result, x.webp, prints from x.pgf, saved beside it.
A WebP without its PGF is used as is."
  (let* ((path (org-element-property :path link))
         (pgf (and (equal (org-element-property :type link) "file")
                   (string-suffix-p ".webp" path)
                   (concat (file-name-sans-extension path) ".pgf"))))
    (when (and pgf (file-exists-p (expand-file-name
                                   pgf (file-name-directory (plist-get info :input-file)))))
      (org-element-put-property link :path pgf))
    (org-latex-link link desc info)))

(defun org-easy-book--preamble (root)
  "The book's own book-preamble.tex, or the package's."
  (let ((own (expand-file-name "book-preamble.tex" root)))
    (file-name-sans-extension
     (if (file-exists-p own) own (org-easy-book--asset "book-preamble.tex")))))

(defun org-easy-book--export-tex (root build)
  "Export ROOT's src/book.org to BUILD/<#+EXPORT_FILE_NAME>.tex; return its name."
  (with-current-buffer (find-file-noselect (expand-file-name "src/book.org" root))
    (let* ((org-latex-compiler "lualatex")
           (org-export-with-smart-quotes t)
           (org-latex-tables-booktabs t)
           (org-latex-src-block-backend 'verbatim)
           (org-latex-default-figure-position "htbp")
           (org-latex-image-default-width "\\widewidth")
           (org-latex-inline-image-rules '(("file" . "\\.\\(pdf\\|jpe?g\\|png\\|webp\\|pgf\\)\\'")))
           (org-latex-hyperref-template "\\hypersetup{pdfauthor={%a}, pdftitle={%t}, pdfcreator={%c}}\n")
           (org-latex-classes
            (cons `("org-easy-book"
                    ,(format "\\documentclass[11pt,twoside,openright]{memoir}
[NO-DEFAULT-PACKAGES]
[NO-PACKAGES]
\\input{%s}" (org-easy-book--preamble root))
                    ;; Never starred: memoir leaves the front and back matter
                    ;; unnumbered, and the preamble numbers chapters only, so
                    ;; every heading still reaches the contents
                    ("\\chapter{%s}" . "\\chapter{%s}")
                    ("\\section{%s}" . "\\section{%s}")
                    ("\\subsection{%s}" . "\\subsection{%s}")
                    ("\\subsubsection{%s}" . "\\subsubsection{%s}"))
                  org-latex-classes))
           (org-latex-default-class "org-easy-book")
           (org-export-before-processing-functions
            (cons #'org-easy-book--prepare org-export-before-processing-functions))
           (tex (expand-file-name
                 (file-name-nondirectory (org-export-output-file-name ".tex")) build)))
      (org-export-to-file 'org-easy-book tex)
      tex)))

(defun org-easy-book--run (dir program &rest args)
  "Run PROGRAM with ARGS in DIR; on failure show its output and stop."
  (let ((dir (or dir default-directory)))
    (with-current-buffer (get-buffer-create "*org-easy-book*")
      (erase-buffer)
      (setq default-directory dir)
      (unless (eq 0 (apply #'process-file program nil t nil args))
        (if noninteractive
            (princ (buffer-string) #'external-debugging-output)
          (display-buffer (current-buffer)))
        (error "%s failed (output in *org-easy-book*)" program)))))

;;;###autoload
(defun org-easy-book-pdf (&optional root)
  "Typeset the book at ROOT (or the current one) as a PDF, in dist/."
  (interactive)
  (setq root (or root (org-easy-book-root)))
  (org-easy-book--load-local root)
  (let ((build (expand-file-name "build" root))
        (dist (expand-file-name "dist" root)))
    (make-directory build t)
    (make-directory dist t)
    (with-temp-file (expand-file-name "fonts.tex" build)
      (insert (org-easy-book--fonts-tex root)))
    (let* ((tex (org-easy-book--export-tex root build))
           (pdf (concat (file-name-sans-extension tex) ".pdf")))
      (org-easy-book--run build "latexmk" "-lualatex" "-interaction=nonstopmode"
                          "-halt-on-error" (file-name-nondirectory tex))
      (copy-file pdf (expand-file-name (file-name-nondirectory pdf) dist) t)
      (message "PDF in %s" (expand-file-name (file-name-nondirectory pdf) dist)))))

;;;###autoload
(defun org-easy-book-build (&optional root)
  "Publish the book at ROOT (or the current one) as a web page and a PDF."
  (interactive)
  (setq root (or root (org-easy-book-root)))
  (org-easy-book-web root)
  (org-easy-book-pdf root))

(provide 'org-easy-book)
;;; org-easy-book.el ends here
