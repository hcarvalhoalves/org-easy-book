;;; web.el --- The online book: src/*.org to dist/, with the files they use  -*- lexical-binding: t -*-
;; Run with: make web

(require 'ox-publish)
(require 'ox-html)
(require 'seq)

(defvar book-dir (file-name-directory (or load-file-name buffer-file-name)))

(defun book-local-path-p (ref)
  "Non-nil if REF is a path in this folder, not a URL, fragment or query."
  (not (or (string-empty-p ref)
           (string-match-p "\\`\\([a-zA-Z][a-zA-Z0-9+.-]*:\\|//\\|/\\|#\\|\\?\\)" ref))))

(defun book-publish (plist filename pub-dir)
  "Publish FILENAME as HTML, then every local file the HTML points to.
Only what a page uses is published, so stale files in the folder stay out."
  (let ((output (org-html-publish-to-html plist filename pub-dir))
        (base (file-name-as-directory (expand-file-name (plist-get plist :base-directory))))
        paths)
    (with-temp-buffer
      (insert-file-contents output)
      (while (re-search-forward "\\(?:src\\|href\\)=[\"']\\([^\"']+\\)[\"']" nil t)
        (let ((ref (match-string 1)))
          (when (book-local-path-p ref)
            (push (expand-file-name (replace-regexp-in-string "[?#].*\\'" "" ref)
                                    (file-name-directory filename))
                  paths)))))
    ;; A stylesheet's url()s (the fonts), and the license files beside them,
    ;; which the font licenses ask to travel with every copy
    (dolist (css (seq-filter (lambda (p) (string-suffix-p ".css" p)) paths))
      (when (file-regular-p css)
        (with-temp-buffer
          (insert-file-contents css)
          (while (re-search-forward "url(\\s-*[\"']?\\([^\"')]+\\)[\"']?\\s-*)" nil t)
            (let ((ref (match-string 1)))
              (when (book-local-path-p ref)
                (let ((file (expand-file-name ref (file-name-directory css))))
                  (push file paths)
                  (dolist (license (directory-files (file-name-directory file) t "license" t))
                    (push license paths)))))))))
    (dolist (file (delete-dups paths))
      (let ((rel (file-relative-name file base)))
        (cond ((string-prefix-p ".." rel) (message "Skipping (outside the book): %s" file))
              ;; Links between pages point to their HTML, published on its own
              ((and (not (file-regular-p file)) (string-suffix-p ".html" file)))
              ((not (file-regular-p file)) (message "Skipping (not found): %s" file))
              (t (org-publish-attachment
                  plist file
                  (expand-file-name (or (file-name-directory rel) "")
                                    (plist-get plist :publishing-directory)))))))))

;; Python is not loaded: the figures come from the results saved in the
;; .org files, and no code block runs during the export
(setq org-publish-project-alist
      `(("book"
         :base-directory ,(expand-file-name "src" book-dir)
         :base-extension "org"
         :publishing-directory ,(expand-file-name "dist" book-dir)
         :publishing-function book-publish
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
         :html-metadata-timestamp-format "%Y-%m-%d")))
